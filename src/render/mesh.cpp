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

#include "mesh-editor-access.h"
#include <mesh.h>
#include <texture-manager.h>
#include <mesh-manager.h>
#include <util-interface.h>
#include <file-util.h>
#include <core_mbm/scene.h>
#include <skeletal-execution-policy.h>

#include <algorithm>
#include <cstring>
#include <memory>
#include <vector>

#include "private/morph-render-state.h"
#include <cmath>

namespace mbm
{
    namespace
    {
        bool hasActiveMorphPose(const MESH *owner,
                                 const morph::RENDER_STATE *state) noexcept
        {
            if (!owner || !state || !state->targetCount)
                return false;
            // A selected clip remains the active morph pose after pause or natural end so
            // switching to another render path cannot unexpectedly discard its last sample.
            if (state->clipIndex != UINT32_MAX)
                return true;
            for (uint32_t index = 0; index < state->targetCount; ++index)
            {
                if (index < state->manualOverrides.size() && state->manualOverrides[index])
                    return true;
                const float defaultWeight = owner->getMorphTargetDefaultWeight(index);
                if (defaultWeight != 0.0f)
                    return true;
                if (index < state->weights.size() && state->weights[index] != defaultWeight)
                    return true;
            }
            return false;
        }
    }

    struct MESH::SKELETAL_POSE_SHARING_STATE
    {
        MESH *source = nullptr;
        std::vector<MESH *> followers;
    };

    struct MESH::CPU_SKELETAL_RENDER_STATE
    {
        BUFFER_MESH dynamicBuffer;
        std::vector<VEC3> positions;
        std::vector<VEC3> normals;
        std::vector<VEC2> uvs;
        std::vector<std::unique_ptr<BUFFER_MESH>> gpuProfileBuffers;
        SKELETAL_EXECUTION_PATH requestedExecutionPath = skeletal::defaultSkeletalExecutionPath();
        SKELETAL_EXECUTION_PATH resolvedExecutionPath = SKELETAL_EXECUTION_PATH::GPU;
        const char *executionReason = "not-loaded";
        bool initialized = false;
    };

    MESH::MESH(const SCENE *scene, const bool _is3d, const bool _is2dScreen)
        : RENDERIZABLE(scene->getIdScene(), TYPE_CLASS_MESH, _is3d && _is2dScreen == false, _is2dScreen)
    {
        this->setIndexAnimation(0);
        this->mesh                  = nullptr;
        this->skeletalWeightProfileIndex = 0;
        this->skeletalPoseSharingState = new SKELETAL_POSE_SHARING_STATE();
        this->cpuSkeletalRenderState = new CPU_SKELETAL_RENDER_STATE();
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        device->addRenderizable(this);
    }
    
    MESH::~MESH()
    {
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        device->removeRenderizable(this);
        this->release();
        delete this->cpuSkeletalRenderState;
        this->cpuSkeletalRenderState = nullptr;
        delete this->skeletalPoseSharingState;
        this->skeletalPoseSharingState = nullptr;
    }
    
    void MESH::release()
    {
        this->clearRenderBounds();
        this->detachSkeletalPoseSharingSource();
        this->detachSkeletalPoseSharingFollowers();
        this->morphState.reset();
        this->releaseAnimation();
        this->releaseCpuSkeletalRenderState();
        this->setIndexAnimation(0);
        this->skeletalWeightProfileIndex = 0;
        this->mesh                  = nullptr;
        this->resetArticulatedAnimationPlayer();
        this->resetSkeletalAnimationPlayer();
        this->editorPreviewMesh.reset();
    }

    void MESH::releaseCpuSkeletalRenderState() noexcept
    {
        if (!cpuSkeletalRenderState)
            return;
        cpuSkeletalRenderState->dynamicBuffer.release();
        cpuSkeletalRenderState->positions.clear();
        cpuSkeletalRenderState->normals.clear();
        cpuSkeletalRenderState->uvs.clear();
        cpuSkeletalRenderState->gpuProfileBuffers.clear();
        cpuSkeletalRenderState->resolvedExecutionPath =
            cpuSkeletalRenderState->requestedExecutionPath == SKELETAL_EXECUTION_PATH::AUTO
                ? SKELETAL_EXECUTION_PATH::GPU
                : cpuSkeletalRenderState->requestedExecutionPath;
        cpuSkeletalRenderState->executionReason =
            cpuSkeletalRenderState->requestedExecutionPath == SKELETAL_EXECUTION_PATH::AUTO ? "not-loaded" :
            cpuSkeletalRenderState->requestedExecutionPath == SKELETAL_EXECUTION_PATH::CPU ? "explicit-cpu" :
            "explicit-gpu";
        cpuSkeletalRenderState->initialized = false;
    }
    
    bool MESH_EDITOR_ACCESS::loadPreview(MESH &object, const char *fileName)
    {
        object.release();
        if (!fileName)
            return true;
        auto candidate = MESH_MANAGER::getInstance()->loadUncached(fileName, &object);
        if (!candidate)
            return false;
        object.editorPreviewMesh = std::move(candidate);
        object.mesh = object.editorPreviewMesh.get();
        return object.finishLoad(fileName);
    }

    bool MESH_EDITOR_ACCESS::loadPreview(MESH &object, const char *fileName,
                                         const uint32_t frameIndex, const uint32_t subsetIndex)
    {
        object.release();
        if (!fileName)
            return true;
        auto candidate = MESH_MANAGER::getInstance()->loadUncachedPreviewSubset(
            fileName, &object, frameIndex, subsetIndex);
        if (!candidate)
            return false;
        object.editorPreviewMesh = std::move(candidate);
        object.mesh = object.editorPreviewMesh.get();
        return object.finishLoad(fileName);
    }

    bool MESH_EDITOR_ACCESS::setSkeletalAnimationPreview(MESH &object, const char *name,
                                                          const float duration, const bool loop,
                                                          const uint64_t *boneIds,
                                                          const uint8_t *channelMasks,
                                                          const SKELETAL_KEY_INFO *keys,
                                                          const uint32_t keyCount)
    {
        if (!object.mesh)
            return false;

        if (!object.editorPreviewMesh)
        {
            const char *loadedPath = object.mesh->getFilenameMesh();
            if (loadedPath && loadedPath[0])
            {
                const std::string sourcePath = loadedPath;
                const SKELETAL_SHADER_METHOD method = object.getSkeletalSkinningMethod();
                const uint32_t weightProfile = object.getSkeletalWeightProfile();
                const float playbackSpeed = object.getSkeletalAnimationPlaybackSpeed();
                auto candidate = MESH_MANAGER::getInstance()->loadUncached(sourcePath.c_str(), &object);
                if (candidate)
                {
                    object.release();
                    object.setSkeletalSkinningMethod(method);
                    object.editorPreviewMesh = std::move(candidate);
                    object.mesh = object.editorPreviewMesh.get();
                    if (!object.finishLoad(sourcePath.c_str()))
                        return false;
                    if (weightProfile > 0)
                        object.setSkeletalWeightProfile(weightProfile);
                    object.setSkeletalAnimationPlaybackSpeed(playbackSpeed);
                }
            }
        }

        if (!object.mesh->setEditorSkeletalAnimationPreview(name, duration, loop, boneIds,
                channelMasks, keys, keyCount))
            return false;
        object.mesh->resolveSkeletalSkinningMethod(object.getSkeletalAnimationPlayer());
        object.resolveSkeletalExecutionPath();
        return true;
    }

    bool MESH_EDITOR_ACCESS::clearSkeletalAnimationPreview(MESH &object)
    {
        if (!object.mesh)
            return false;
        object.stopSkeletalAnimation();
        object.mesh->clearEditorSkeletalAnimationPreview();
        object.mesh->resolveSkeletalSkinningMethod(object.getSkeletalAnimationPlayer());
        object.resolveSkeletalExecutionPath();
        return true;
    }

    bool MESH_EDITOR_ACCESS::commitSkeletalAnimationPreview(MESH &object)
    {
        if (!object.mesh)
            return false;
        return object.mesh->commitEditorSkeletalAnimationPreview();
    }

    bool MESH::load(const char *fileName)
    {
        if (this->mesh)
            return true;
        MESH_MANAGER *mehManager = MESH_MANAGER::getInstance();
        this->mesh               = mehManager->load(fileName, this);
        if (this->mesh)
            return this->finishLoad(fileName);
        return false;
    }

    bool MESH::finishLoad(const char *fileName)
    {
        this->morphState = std::make_unique<morph::RENDER_STATE>();
        if (!this->mesh->initializeMorph(*morphState))
        {
            ERROR_LOG("morph mesh initialization failed for [%s]: %s", fileName ? fileName : "<unknown>",
                      morphState->status.c_str());
            this->mesh = nullptr;
            return false;
        }
        this->mesh->resolveSkeletalSkinningMethod(this->getSkeletalAnimationPlayer());
        this->resolveSkeletalExecutionPath();
        if (morphState->targetCount && (!this->is3DObject() ||
            (cpuSkeletalRenderState->requestedExecutionPath == SKELETAL_EXECUTION_PATH::GPU &&
             (!morph::supportsGpuSkinningMethod(getResolvedSkeletalSkinningMethod()) ||
              !this->mesh->supportsGpuSkeletalPath(getResolvedSkeletalSkinningMethod())))))
        {
            morphState->status = !this->is3DObject() ? "morph-requires-3d" :
                "morph-gpu-skeletal-unsupported";
            morphState->ready = false;
            this->mesh = nullptr;
            return false;
        }
        const MeshLoadFinishResult result = this->populateAnimationsFromMesh(this->mesh, nullptr, "mesh");
        if (result == MeshLoadFinishResult::ANIMATION_FAILED)
        {
            this->release();
            return false;
        }
        if (result != MeshLoadFinishResult::OK)
            return false;
        this->setInternalFileName(fileName);
        VEC3 renderBoundsMin;
        VEC3 renderBoundsMax;
        if (this->mesh->getRenderBounds(renderBoundsMin, renderBoundsMax))
        {
            const RENDER_BOUNDS_SOURCE source =
                this->mesh->getTotalSkeletalAnimations() > 0 ||
                this->mesh->getTotalSkeletalWeightProfiles() > 0
                ? RENDER_BOUNDS_SOURCE::POSE : RENDER_BOUNDS_SOURCE::GEOMETRY;
            this->setRenderBounds(renderBoundsMin, renderBoundsMax, source);
        }
        else
        {
            this->clearRenderBounds();
            WARN_LOG("mesh [%s] has no render bounds; AABB/size queries may return zero",
                     fileName ? fileName : "<unknown>");
        }
        this->restartAnimation();
        this->startAutoplayAnimation();
        this->updateAABB();
        return true;
    }

    void MESH::loadAsync(const char *fileName, std::function<void(bool success)> callback)
    {
        if (this->mesh)
        {
            if (callback)
                callback(true);
            return;
        }
        const std::string fileNameCopy(fileName);
        MESH_MANAGER::getInstance()->loadAsync(fileName, [this, fileNameCopy, callback](MESH_MBM *mesh, bool ok)
        {
            if (!RENDERIZABLE::isAlive(this))
            {
                if (callback)
                    callback(false);
                return;
            }
            if (!ok || !mesh)
            {
                if (callback)
                    callback(false);
                return;
            }
            this->mesh = mesh;
            const bool finished = this->finishLoad(fileNameCopy.c_str());
            if (callback) callback(finished);
        });
    }

    void MESH::startAutoplayAnimation()
    {
        if (!this->mesh)
            return;
        const char *name = this->mesh->getAutoplayAnimationName();
        if (!name || !name[0])
            return;
        switch (this->mesh->getAutoplayAnimationKind())
        {
            case util::AUTOPLAY_ANIMATION_FRAME:
                this->setAnimation(name);
                break;
            case util::AUTOPLAY_ANIMATION_ARTICULATED:
                this->playArticulatedAnimation(
                    name, this->mesh->getArticulatedAnimationDefaultPriority(name));
                break;
            case util::AUTOPLAY_ANIMATION_SKELETAL:
                this->playSkeletalAnimation(name);
                break;
            default:
                break;
        }
    }

    const char * MESH::getFileName() const
    {
        if (this->mesh)
            return this->mesh->getFilenameMesh();
        return nullptr;
    }

    bool MESH::playArticulatedAnimation(const char *name, const int priority,
                                        const float blendDuration, const float weight)
    {
        return this->mesh ? this->mesh->playArticulatedAnimation(
            this->getArticulatedAnimationPlayer(), name, priority, blendDuration, weight) : false;
    }

    uint32_t MESH::getTotalArticulatedAnimations() const noexcept
    {
        return this->mesh ? this->mesh->getTotalArticulatedAnimations() : 0;
    }

    const char *MESH::getArticulatedAnimationName(const uint32_t index) const noexcept
    {
        return this->mesh ? this->mesh->getArticulatedAnimationName(index) : nullptr;
    }

    bool MESH::getArticulatedAnimationDuration(const char *name, float *duration) const noexcept
    {
        return this->mesh ? this->mesh->getArticulatedAnimationDuration(name, duration) : false;
    }

    bool MESH::pauseArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->pauseArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool MESH::resumeArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->resumeArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool MESH::disableArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->disableArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool MESH::seekArticulatedAnimation(const char *name, const float time) noexcept
    {
        return this->mesh ? this->mesh->seekArticulatedAnimation(this->getArticulatedAnimationPlayer(), name, time) : false;
    }

    bool MESH::getArticulatedAnimationTime(const char *name, float *time) const noexcept
    {
        return this->mesh ? this->mesh->getArticulatedAnimationTime(this->getArticulatedAnimationPlayer(), name, time) : false;
    }

    uint32_t MESH::getTotalArticulatedParts() const noexcept
    {
        return this->mesh ? this->mesh->getTotalArticulatedParts() : 0;
    }

    bool MESH::getArticulatedPartInfo(const uint32_t index, uint64_t *partId,
                                      uint32_t *frameIndex, uint32_t *subsetIndex,
                                      const char **name, uint64_t *parentPartId) const noexcept
    {
        if (!this->mesh || !partId || !frameIndex || !subsetIndex || !name || !parentPartId)
            return false;
        const util::ARTICULATED_PART_V11 *part = this->mesh->getArticulatedPart(index);
        if (!part) return false;
        *partId = part->partId;
        *frameIndex = part->frameIndex;
        *subsetIndex = part->subsetIndex;
        *name = part->name.c_str();
        *parentPartId = part->parentPartId;
        return true;
    }

    bool MESH::getArticulatedPartTransform(const char *partName, const bool worldSpace,
                                           uint64_t *partId, MATRIX *matrix, VEC3 *position,
                                           VEC3 *pivotPosition, float rotation[4], VEC3 *angle,
                                           VEC3 *scale) const noexcept
    {
        if (!this->mesh) return false;
        MATRIX modelMatrix;
        const MATRIX *modelMatrixPtr = nullptr;
        if (worldSpace)
        {
            const VEC3 &objectPosition = getPosition();
            const VEC3 &objectAngle = getAngle();
            const VEC3 &objectScale = getScale();
            MatrixTranslationRotationScale(&modelMatrix, &objectPosition, &objectAngle, &objectScale);
            modelMatrixPtr = &modelMatrix;
        }
        return this->mesh->getArticulatedPartTransform(
            this->getArticulatedAnimationPlayer(), partName, modelMatrixPtr,
            partId, matrix, position, pivotPosition, rotation, angle, scale);
    }

    bool MESH::getArticulatedPartTransformById(const uint64_t requestedPartId,
                                               const bool worldSpace, uint64_t *partId,
                                               MATRIX *matrix, VEC3 *position,
                                               VEC3 *pivotPosition, float rotation[4],
                                               VEC3 *angle, VEC3 *scale) const noexcept
    {
        if (!this->mesh) return false;
        MATRIX modelMatrix;
        const MATRIX *modelMatrixPtr = nullptr;
        if (worldSpace)
        {
            const VEC3 &objectPosition = getPosition();
            const VEC3 &objectAngle = getAngle();
            const VEC3 &objectScale = getScale();
            MatrixTranslationRotationScale(&modelMatrix, &objectPosition, &objectAngle, &objectScale);
            modelMatrixPtr = &modelMatrix;
        }
        return this->mesh->getArticulatedPartTransformById(
            this->getArticulatedAnimationPlayer(), requestedPartId, modelMatrixPtr,
            partId, matrix, position, pivotPosition, rotation, angle, scale);
    }

    uint32_t MESH::getTotalSkeletalAnimations() const noexcept
    {
        return mesh ? mesh->getTotalSkeletalAnimations() : 0;
    }

    const char *MESH::getSkeletalAnimationName(const uint32_t index) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationName(index) : nullptr;
    }

    bool MESH::getSkeletalAnimationDuration(const uint32_t index, float *duration) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationDuration(index, duration) : false;
    }

    bool MESH::setSkeletalSkinningMethod(const SKELETAL_SHADER_METHOD method) noexcept
    {
        if (mesh || (method != SKELETAL_SHADER_METHOD::LBS &&
                     method != SKELETAL_SHADER_METHOD::DQS_RIGID &&
                     method != SKELETAL_SHADER_METHOD::AUTO))
            return false;
        getSkeletalAnimationPlayer().setSkinningMethod(method);
        return true;
    }

    SKELETAL_SHADER_METHOD MESH::getSkeletalSkinningMethod() const noexcept
    {
        return getSkeletalAnimationPlayer().getSkinningMethod();
    }

    SKELETAL_SHADER_METHOD MESH::getResolvedSkeletalSkinningMethod() const noexcept
    {
        return getSkeletalAnimationPlayer().getResolvedSkinningMethod();
    }

    bool MESH::setSkeletalExecutionPath(const SKELETAL_EXECUTION_PATH path) noexcept
    {
        if (mesh || (path != SKELETAL_EXECUTION_PATH::GPU &&
                     path != SKELETAL_EXECUTION_PATH::CPU &&
                     path != SKELETAL_EXECUTION_PATH::AUTO))
            return false;
        if (cpuSkeletalRenderState)
        {
            cpuSkeletalRenderState->initialized = false;
            cpuSkeletalRenderState->requestedExecutionPath = path;
            cpuSkeletalRenderState->resolvedExecutionPath =
                path == SKELETAL_EXECUTION_PATH::AUTO ? SKELETAL_EXECUTION_PATH::GPU : path;
            cpuSkeletalRenderState->executionReason =
                path == SKELETAL_EXECUTION_PATH::AUTO ? "not-loaded" :
                path == SKELETAL_EXECUTION_PATH::CPU ? "explicit-cpu" : "explicit-gpu";
        }
        return true;
    }

    SKELETAL_EXECUTION_PATH MESH::getSkeletalExecutionPath() const noexcept
    {
        return cpuSkeletalRenderState ?
            cpuSkeletalRenderState->requestedExecutionPath : skeletal::defaultSkeletalExecutionPath();
    }

    SKELETAL_EXECUTION_PATH MESH::getResolvedSkeletalExecutionPath() const noexcept
    {
        return cpuSkeletalRenderState ?
            cpuSkeletalRenderState->resolvedExecutionPath : SKELETAL_EXECUTION_PATH::GPU;
    }

    void MESH::resolveSkeletalExecutionPath() noexcept
    {
        if (!cpuSkeletalRenderState)
            return;
        const SKELETAL_EXECUTION_PATH requested = cpuSkeletalRenderState->requestedExecutionPath;
        const SKELETAL_SHADER_METHOD method = getResolvedSkeletalSkinningMethod();
        if (skeletalWeightProfileIndex != 0)
        {
            if (requested == SKELETAL_EXECUTION_PATH::CPU)
            {
                cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::CPU;
                cpuSkeletalRenderState->executionReason = "explicit-cpu";
            }
            else if (requested == SKELETAL_EXECUTION_PATH::GPU ||
                     (mesh && mesh->supportsGpuSkeletalWeightProfile(skeletalWeightProfileIndex, method)))
            {
                cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::GPU;
                cpuSkeletalRenderState->executionReason = requested == SKELETAL_EXECUTION_PATH::GPU
                    ? "explicit-gpu" : "weight-profile-gpu";
            }
            else
            {
                cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::CPU;
                cpuSkeletalRenderState->executionReason = "weight-profile-cpu-reference";
            }
            return;
        }
        if (requested == SKELETAL_EXECUTION_PATH::GPU)
        {
            cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::GPU;
            cpuSkeletalRenderState->executionReason = "explicit-gpu";
            return;
        }
        if (requested == SKELETAL_EXECUTION_PATH::CPU)
        {
            cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::CPU;
            cpuSkeletalRenderState->executionReason = "explicit-cpu";
            return;
        }
        if (morphState && morphState->targetCount)
        {
            cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::CPU;
            const SKELETAL_SHADER_METHOD method = getResolvedSkeletalSkinningMethod();
            if (morph::supportsGpuSkinningMethod(method) && mesh && mesh->supportsGpuSkeletalPath(method))
            {
                cpuSkeletalRenderState->resolvedExecutionPath = SKELETAL_EXECUTION_PATH::GPU;
                cpuSkeletalRenderState->executionReason = "morph-gpu-composite-auto";
            }
            else
                cpuSkeletalRenderState->executionReason = "morph-cpu-reference";
            return;
        }
        const char *cpuReason = nullptr;
        const bool gpuSupported = mesh && mesh->supportsGpuSkeletalPath(method);
        const bool cpuAvailable = mesh && mesh->canUseCpuSkeletalPath(method, &getSkeletalAnimationPlayer(), &cpuReason);
        const skeletal::SKELETAL_EXECUTION_RESOLUTION resolution =
            skeletal::resolveSkeletalExecutionPolicy(requested, mesh != nullptr, gpuSupported, cpuAvailable, cpuReason);
        cpuSkeletalRenderState->resolvedExecutionPath = resolution.resolvedPath;
        cpuSkeletalRenderState->executionReason = resolution.reason;
    }

    void MESH::getSkeletalSkinningReport(const char **status, const char **resolutionReason,
                                         uint32_t *requiredBoneCount,
                                         uint32_t *effectiveBoneCapacity,
                                         const char **executionPath,
                                         const char **executionStatus,
                                         const char **requestedExecutionPath,
                                         const char **resolvedExecutionPath,
                                         const char **executionReason) const noexcept
    {
        const auto pathName = [](const SKELETAL_EXECUTION_PATH path) -> const char *
        {
            return path == SKELETAL_EXECUTION_PATH::AUTO ? "auto" :
                path == SKELETAL_EXECUTION_PATH::CPU ? "cpu" : "gpu";
        };
        if (resolutionReason)
            *resolutionReason = getSkeletalAnimationPlayer().getSkinningResolutionReason();
        if (requestedExecutionPath)
            *requestedExecutionPath = pathName(getSkeletalExecutionPath());
        if (resolvedExecutionPath)
            *resolvedExecutionPath = pathName(getResolvedSkeletalExecutionPath());
        if (executionReason)
            *executionReason = cpuSkeletalRenderState ? cpuSkeletalRenderState->executionReason : "not-loaded";
        if (executionPath)
            *executionPath = pathName(getResolvedSkeletalExecutionPath());
        if (executionStatus)
        {
            if (!mesh)
                *executionStatus = "not-loaded";
            else if (getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::GPU)
                *executionStatus = skeletalWeightProfileIndex != 0
                    ? (mesh->supportsGpuSkeletalWeightProfile(skeletalWeightProfileIndex,
                        getResolvedSkeletalSkinningMethod()) ? "gpu-ready" : "gpu-skeletal-unavailable")
                    : (mesh->supportsGpuSkeletalPath(getResolvedSkeletalSkinningMethod())
                    ? "gpu-ready" : "gpu-skeletal-unavailable");
            else
            {
                const char *reason = nullptr;
                const SKELETAL_SHADER_METHOD method = getResolvedSkeletalSkinningMethod();
                if (mesh->canUseCpuSkeletalPath(method, &getSkeletalAnimationPlayer(), &reason))
                    *executionStatus = method == SKELETAL_SHADER_METHOD::DQS_RIGID
                        ? "cpu-dqs-ready" : "cpu-lbs-ready";
                else
                    *executionStatus = reason ? reason : "cpu-skeletal-unavailable";
            }
        }
        if (mesh)
            mesh->getSkeletalSkinningReport(getResolvedSkeletalSkinningMethod(), status,
                                             requiredBoneCount, effectiveBoneCapacity);
        else
        {
            if (status) *status = "not-loaded";
            if (requiredBoneCount) *requiredBoneCount = 0;
            if (effectiveBoneCapacity) *effectiveBoneCapacity = 0;
        }
    }

    bool MESH::playSkeletalAnimation(const char *name)
    {
        return mesh ? mesh->playSkeletalAnimation(getSkeletalAnimationPlayer(), name) : false;
    }

    bool MESH::crossFadeSkeletalAnimation(const char *name, const float duration)
    {
        return mesh ? mesh->crossFadeSkeletalAnimation(
            getSkeletalAnimationPlayer(), name, duration) : false;
    }

    bool MESH::pauseSkeletalAnimation() noexcept
    {
        return mesh ? mesh->pauseSkeletalAnimation(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::resumeSkeletalAnimation() noexcept
    {
        return mesh ? mesh->resumeSkeletalAnimation(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::stopSkeletalAnimation() noexcept
    {
        return mesh ? mesh->stopSkeletalAnimation(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::seekSkeletalAnimation(const float time)
    {
        return mesh ? mesh->seekSkeletalAnimation(getSkeletalAnimationPlayer(), time) : false;
    }

    bool MESH::getSkeletalAnimationTime(float *time) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationTime(getSkeletalAnimationPlayer(), time) : false;
    }

    bool MESH::setSkeletalAnimationPlaybackSpeed(const float speed) noexcept
    {
        return mesh ? mesh->setSkeletalAnimationPlaybackSpeed(
            getSkeletalAnimationPlayer(), speed) : false;
    }

    float MESH::getSkeletalAnimationPlaybackSpeed() const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationPlaybackSpeed(getSkeletalAnimationPlayer()) : 1.0f;
    }

    bool MESH::playSkeletalAnimationAbsoluteLayer(const char *name, const float weight)
    {
        return mesh ? mesh->playSkeletalAnimationAbsoluteLayer(
            getSkeletalAnimationPlayer(), name, weight) : false;
    }

    bool MESH::playSkeletalAnimationAdditiveLayer(const char *name, const float weight)
    {
        return mesh ? mesh->playSkeletalAnimationAdditiveLayer(
            getSkeletalAnimationPlayer(), name, weight) : false;
    }

    bool MESH::pauseSkeletalAnimationLayer() noexcept
    {
        return mesh ? mesh->pauseSkeletalAnimationLayer(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::resumeSkeletalAnimationLayer() noexcept
    {
        return mesh ? mesh->resumeSkeletalAnimationLayer(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::isSkeletalAnimationLayerPaused() const noexcept
    {
        return mesh ? mesh->isSkeletalAnimationLayerPaused(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::stopSkeletalAnimationAbsoluteLayer() noexcept
    {
        return mesh ? mesh->stopSkeletalAnimationAbsoluteLayer(getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::seekSkeletalAnimationAbsoluteLayer(const float time)
    {
        return mesh ? mesh->seekSkeletalAnimationAbsoluteLayer(
            getSkeletalAnimationPlayer(), time) : false;
    }

    bool MESH::setSkeletalAnimationAbsoluteLayerWeight(const float weight)
    {
        return mesh ? mesh->setSkeletalAnimationAbsoluteLayerWeight(
            getSkeletalAnimationPlayer(), weight) : false;
    }

    bool MESH::fadeSkeletalAnimationAbsoluteLayer(const float targetWeight, const float duration)
    {
        return mesh ? mesh->fadeSkeletalAnimationAbsoluteLayer(
            getSkeletalAnimationPlayer(), targetWeight, duration) : false;
    }

    bool MESH::getSkeletalAnimationAbsoluteLayerWeight(float *weight) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationAbsoluteLayerWeight(
            getSkeletalAnimationPlayer(), weight) : false;
    }

    bool MESH::getSkeletalAnimationAbsoluteLayerTime(float *time) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationAbsoluteLayerTime(
            getSkeletalAnimationPlayer(), time) : false;
    }

    bool MESH::setSkeletalAnimationLayerBoneWeight(const uint64_t boneId, const float weight)
    {
        return mesh ? mesh->setSkeletalAnimationLayerBoneWeight(
            getSkeletalAnimationPlayer(), boneId, weight) : false;
    }

    bool MESH::setSkeletalAnimationLayerBoneWeights(const uint64_t *boneIds,
                                                     const float *weights,
                                                     const uint32_t count)
    {
        return mesh ? mesh->setSkeletalAnimationLayerBoneWeights(
            getSkeletalAnimationPlayer(), boneIds, weights, count) : false;
    }

    bool MESH::getSkeletalAnimationLayerBoneWeight(const uint64_t boneId,
                                                    float *weight) const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationLayerBoneWeight(
            getSkeletalAnimationPlayer(), boneId, weight) : false;
    }

    bool MESH::clearSkeletalAnimationLayerMask()
    {
        return mesh ? mesh->clearSkeletalAnimationLayerMask(getSkeletalAnimationPlayer()) : false;
    }

    uint32_t MESH::getSkeletalAnimationPoseBoneCount() const noexcept
    {
        return mesh ? mesh->getSkeletalAnimationPoseBoneCount(getSkeletalAnimationPlayer()) : 0;
    }

    bool MESH::getSkeletalAnimationPoseBone(const uint32_t boneIndex, uint64_t *boneId,
                                             int32_t *parentIndex,
                                             MATRIX *globalMatrix) const noexcept
    {
        if (!mesh || !boneId || !parentIndex || !globalMatrix)
            return false;
        SKELETAL_RUNTIME_POSE_BONE_INFO out;
        if (!mesh->getSkeletalAnimationPoseBone(getSkeletalAnimationPlayer(), boneIndex, out))
            return false;
        *boneId = out.boneId;
        *parentIndex = out.parentIndex;
        *globalMatrix = out.globalMatrix;
        return true;
    }

    bool MESH::getSkeletalBoneTransform(const char *boneName, const bool worldSpace,
                                        uint64_t *boneId, MATRIX *matrix, VEC3 *position,
                                        float rotation[4], VEC3 *angle, VEC3 *scale) const noexcept
    {
        if (!mesh)
            return false;
        MATRIX modelMatrix;
        const MATRIX *modelMatrixPtr = nullptr;
        if (worldSpace)
        {
            const VEC3 &objectPosition = getPosition();
            const VEC3 &objectAngle = getAngle();
            const VEC3 &objectScale = getScale();
            MatrixTranslationRotationScale(&modelMatrix, &objectPosition, &objectAngle, &objectScale);
            modelMatrixPtr = &modelMatrix;
        }
        return mesh->getSkeletalBoneTransform(getSkeletalAnimationPlayer(), boneName,
                                              modelMatrixPtr, boneId, matrix, position,
                                              rotation, angle, scale);
    }

    uint32_t MESH::getSkeletalSocketCount() const noexcept
    {
        return mesh ? mesh->getSkeletalSocketCount() : 0;
    }

    bool MESH::getSkeletalSocketInfo(const uint32_t index, uint64_t *socketId, uint64_t *boneId,
                                     const char **name, const char **boneName) const noexcept
    {
        if (!mesh || !socketId || !boneId || !name || !boneName)
            return false;
        SKELETAL_SOCKET_INFO out;
        if (!mesh->getSkeletalSocketInfo(index, out))
            return false;
        *socketId = out.socketId;
        *boneId = out.boneId;
        *name = out.name;
        *boneName = out.boneName;
        return true;
    }

    bool MESH::getSkeletalSocketTransform(const char *socketName, const bool worldSpace,
                                          uint64_t *socketId, uint64_t *boneId, MATRIX *matrix,
                                          VEC3 *position, float rotation[4], VEC3 *angle,
                                          VEC3 *scale) const noexcept
    {
        if (!mesh)
            return false;
        MATRIX modelMatrix;
        const MATRIX *modelMatrixPtr = nullptr;
        if (worldSpace)
        {
            const VEC3 &objectPosition = getPosition();
            const VEC3 &objectAngle = getAngle();
            const VEC3 &objectScale = getScale();
            MatrixTranslationRotationScale(&modelMatrix, &objectPosition, &objectAngle,
                                           &objectScale);
            modelMatrixPtr = &modelMatrix;
        }
        return mesh->getSkeletalSocketTransform(getSkeletalAnimationPlayer(), socketName,
                                                modelMatrixPtr, socketId, boneId, matrix,
                                                position, rotation, angle, scale);
    }

    bool MESH::getSkeletalRootMotionDelta(const char *boneName, const bool worldSpace,
                                           uint64_t *boneId, VEC3 *translation) const noexcept
    {
        if (!mesh)
            return false;
        MATRIX modelMatrix;
        const MATRIX *modelMatrixPtr = nullptr;
        if (worldSpace)
        {
            const VEC3 &objectPosition = getPosition();
            const VEC3 &objectAngle = getAngle();
            const VEC3 &objectScale = getScale();
            MatrixTranslationRotationScale(&modelMatrix, &objectPosition, &objectAngle,
                                           &objectScale);
            modelMatrixPtr = &modelMatrix;
        }
        return mesh->getSkeletalRootMotionDelta(getSkeletalAnimationPlayer(), boneName,
                                                modelMatrixPtr, boneId, translation);
    }

    bool MESH::getSkeletalSharingCompatibility(const MESH &other,
                                                SKELETAL_SHARING_COMPATIBILITY &out) const noexcept
    {
        if (!mesh || !other.mesh)
        {
            out = SKELETAL_SHARING_COMPATIBILITY();
            return false;
        }
        return mesh->getSkeletalSharingCompatibility(*other.mesh, out);
    }

    bool MESH::enableSkeletalPoseSharing(MESH &source) noexcept
    {
        if (&source == this || !mesh || !source.mesh)
            return false;
        // This first slice is deliberately one level deep. A mesh cannot become a follower while
        // other meshes follow it, and a follower cannot be used as another source.
        if (!skeletalPoseSharingState->followers.empty() ||
            source.skeletalPoseSharingState->source)
            return false;
        SKELETAL_SHARING_COMPATIBILITY report;
        if (!mesh->getSkeletalSharingCompatibility(*source.mesh, report) || !report.compatible)
            return false;
        if (getResolvedSkeletalSkinningMethod() != source.getResolvedSkeletalSkinningMethod())
            return false;
        if (skeletalPoseSharingState->source == &source)
            return true;
        detachSkeletalPoseSharingSource();
        skeletalPoseSharingState->source = &source;
        source.skeletalPoseSharingState->followers.push_back(this);
        return true;
    }

    bool MESH::disableSkeletalPoseSharing() noexcept
    {
        detachSkeletalPoseSharingSource();
        return true;
    }

    bool MESH::getSkeletalPoseSharing(const MESH **source, bool *active,
                                      const char **reason) const noexcept
    {
        if (source)
            *source = skeletalPoseSharingState->source;
        const bool sharingActive = canUseSkeletalPoseSharing(reason);
        if (active)
            *active = sharingActive;
        return skeletalPoseSharingState->source != nullptr;
    }

    bool MESH::canUseSkeletalPoseSharing(const char **reason) const noexcept
    {
        MESH *source = skeletalPoseSharingState->source;
        if (!source)
        {
            if (reason) *reason = "disabled";
            return false;
        }
        if (!mesh)
        {
            if (reason) *reason = "not_loaded";
            return false;
        }
        if (!source->mesh)
        {
            if (reason) *reason = "source_not_loaded";
            return false;
        }
        SKELETAL_SHARING_COMPATIBILITY report;
        if (!mesh->getSkeletalSharingCompatibility(*source->mesh, report) ||
            !report.compatible)
        {
            if (reason) *reason = report.reason ? report.reason : "incompatible";
            return false;
        }
        if (getResolvedSkeletalSkinningMethod() !=
            source->getResolvedSkeletalSkinningMethod())
        {
            if (reason) *reason = "skinning_method_mismatch";
            return false;
        }
        if (getResolvedSkeletalExecutionPath() != source->getResolvedSkeletalExecutionPath())
        {
            if (reason) *reason = "execution_path_mismatch";
            return false;
        }
        if (!source->mesh->hasSkeletalRenderPalette(source->getSkeletalAnimationPlayer()))
        {
            if (reason) *reason = "source_pose_inactive";
            return false;
        }
        if (reason) *reason = "active";
        return true;
    }

    void MESH::detachSkeletalPoseSharingSource() noexcept
    {
        MESH *source = skeletalPoseSharingState->source;
        if (!source)
            return;
        auto &followers = source->skeletalPoseSharingState->followers;
        followers.erase(std::remove(followers.begin(), followers.end(), this), followers.end());
        skeletalPoseSharingState->source = nullptr;
    }

    void MESH::detachSkeletalPoseSharingFollowers() noexcept
    {
        for (MESH *follower : skeletalPoseSharingState->followers)
            if (follower && follower->skeletalPoseSharingState->source == this)
                follower->skeletalPoseSharingState->source = nullptr;
        skeletalPoseSharingState->followers.clear();
    }

    bool MESH::enableAutomaticSkeletalRootMotion(const char *boneName,
                                                 const bool applyRotation) noexcept
    {
        return mesh ? mesh->enableAutomaticSkeletalRootMotion(
            getSkeletalAnimationPlayer(), boneName, applyRotation) : false;
    }

    bool MESH::disableAutomaticSkeletalRootMotion() noexcept
    {
        return mesh ? mesh->disableAutomaticSkeletalRootMotion(
            getSkeletalAnimationPlayer()) : false;
    }

    bool MESH::getAutomaticSkeletalRootMotionBone(const char **boneName,
                                                  uint64_t *boneId,
                                                  bool *applyRotation) const noexcept
    {
        return mesh ? mesh->getAutomaticSkeletalRootMotionBone(
            getSkeletalAnimationPlayer(), boneName, boneId, applyRotation) : false;
    }

    bool MESH::setSkeletalAuthoringPalette(const SKELETAL_SHADER_METHOD method,
                                           const float *rows, const uint32_t rowCount,
                                           const uint64_t *orderedBoneIds, const uint32_t boneIdCount,
                                           const float time, char *errorOut,
                                           const int errorOutLen) noexcept
    {
        return mesh && mesh->setSkeletalAuthoringPalette(getSkeletalAnimationPlayer(), method,
                                                         rows, rowCount, orderedBoneIds,
                                                         boneIdCount, time, errorOut, errorOutLen);
    }

    bool MESH::setMorphWeight(uint32_t target, float weight)
    {
        if (!mesh || !morphState || !morphState->ready || target >= morphState->weights.size() || !std::isfinite(weight)) return false;
        const float clamped = std::max(0.0f, std::min(1.0f, weight));
        if (morphState->weights[target] != clamped)
            morphState->dirty = true;
        morphState->weights[target] = clamped;
        morphState->manualOverrides[target] = 1;
        return mesh->refreshMorphWeights(*morphState);
    }

    bool MESH::setMorphWeightByName(const char *name, float weight)
    {
        if (!mesh) return false;
        const uint32_t index = mesh->findMorphTarget(name);
        return index != UINT32_MAX && setMorphWeight(index, weight);
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    bool MESH::setMorphTextureBlend(const char *targetName, const char *targetTexturePath)
    {
        if (!mesh || !morphState || !morphState->ready || !targetName || !targetName[0] ||
            !targetTexturePath || !targetTexturePath[0])
            return false;
        uint32_t targetIndex = UINT32_MAX;
        const uint32_t targetCount = mesh->getTotalMorphTargets();
        for (uint32_t index = 0; index < targetCount; ++index)
        {
            const char *name = mesh->getMorphTargetName(index);
            if (name && std::strcmp(name, targetName) == 0)
            {
                targetIndex = index;
                break;
            }
        }
        if (targetIndex == UINT32_MAX) return false;
        TEXTURE_MANAGER *textureManager = TEXTURE_MANAGER::getInstance();
        TEXTURE *targetTexture = textureManager ? textureManager->load(targetTexturePath, true) : nullptr;
        if (!targetTexture || !targetTexture->isLoaded()) return false;
        morphState->textureBlendTarget = targetTexture;
        morphState->textureBlendTargetIndex = targetIndex;
        if (morphState->initialized && morphState->buffer.pBufferGL)
        {
            const uint32_t maskStage = static_cast<uint32_t>(getTextureRoleBackendSlot(TEXTURE_ROLE_MASK));
            for (uint32_t subset = 0; subset < morphState->buffer.totalSubset; ++subset)
                morphState->buffer.pBufferGL->setTextureByStage(targetTexture, maskStage, subset);
        }
        morphState->morphShaderCompiled = false;
        morphState->morphShaderOwner = nullptr;
        return true;
    }

    bool MESH::clearMorphTextureBlend() noexcept
    {
        if (!morphState || !morphState->textureBlendTarget) return false;
        morphState->textureBlendTarget = nullptr;
        morphState->textureBlendTargetIndex = UINT32_MAX;
        if (morphState->initialized && morphState->buffer.pBufferGL)
        {
            const uint32_t maskStage = static_cast<uint32_t>(getTextureRoleBackendSlot(TEXTURE_ROLE_MASK));
            const BUFFER_MESH *sourceFrame = mesh ? mesh->getBuffer(0) : nullptr;
            const BUFFER_GL *sourceBuffer = sourceFrame ? sourceFrame->getRenderBuffer() : nullptr;
            for (uint32_t subset = 0; subset < morphState->buffer.totalSubset; ++subset)
                morphState->buffer.pBufferGL->setTextureByStage(
                    sourceBuffer ? sourceBuffer->getTextureByStage(maskStage, subset) : nullptr,
                    maskStage, subset);
        }
        morphState->morphShaderCompiled = false;
        morphState->morphShaderOwner = nullptr;
        return true;
    }
#endif

    bool MESH::getMorphWeight(uint32_t target, float *weight) const noexcept
    {
        if (!weight || !morphState || target >= morphState->weights.size()) return false;
        *weight = morphState->weights[target];
        return true;
    }

    bool MESH::getMorphWeightByName(const char *name, float *weight) const noexcept
    {
        if (!mesh) return false;
        const uint32_t index = mesh->findMorphTarget(name);
        return index != UINT32_MAX && getMorphWeight(index, weight);
    }

    bool MESH::clearMorphWeight(uint32_t target)
    {
        if (!mesh || !morphState || target >= morphState->weights.size() ||
            target >= morphState->manualOverrides.size() || !morphState->manualOverrides[target]) return false;
        morphState->manualOverrides[target] = 0;
        return mesh->refreshMorphWeights(*morphState);
    }

    bool MESH::clearMorphWeightByName(const char *name)
    {
        if (!mesh) return false;
        const uint32_t index = mesh->findMorphTarget(name);
        return index != UINT32_MAX && clearMorphWeight(index);
    }

    bool MESH::resetMorphWeights()
    {
        if (!mesh || !morphState || morphState->manualOverrides.empty()) return false;
        bool changed = false;
        for (uint8_t &overrideValue : morphState->manualOverrides)
        {
            changed = changed || overrideValue != 0;
            overrideValue = 0;
        }
        if (!changed) return true;
        return mesh->refreshMorphWeights(*morphState);
    }

    uint32_t MESH::getTotalMorphTargets() const noexcept
    {
        return mesh ? mesh->getTotalMorphTargets() : 0;
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    bool MESH::getMorphTransitionInfo(MESH_MORPH_TRANSITION_INFO &out) const noexcept
    {
        return mesh && mesh->getMorphTransitionInfo(out);
    }
#endif

    const char *MESH::getMorphTargetName(uint32_t index) const noexcept
    {
        return mesh ? mesh->getMorphTargetName(index) : nullptr;
    }

    uint64_t MESH::getMorphTargetId(uint32_t index) const noexcept
    {
        return mesh ? mesh->getMorphTargetId(index) : 0;
    }

    const char *MESH::getMorphTargetConvention(uint32_t index) const noexcept
    {
        return mesh ? mesh->getMorphTargetConvention(index) : nullptr;
    }

    float MESH::getMorphTargetDefaultWeight(uint32_t index) const noexcept
    {
        return mesh ? mesh->getMorphTargetDefaultWeight(index) : 0.0f;
    }

    uint32_t MESH::getTotalMorphClips() const noexcept
    {
        return mesh ? mesh->getTotalMorphClips() : 0;
    }

    const char *MESH::getMorphClipName(uint32_t index) const noexcept
    {
        return mesh ? mesh->getMorphClipName(index) : nullptr;
    }

    bool MESH::getMorphClipDuration(uint32_t index, float *duration) const noexcept
    {
        return mesh && mesh->getMorphClipDuration(index, duration);
    }

    bool MESH::playMorphAnimation(const char *name)
    {
        if (!mesh || !morphState || !morphState->ready) return false;
        const uint32_t index = mesh->findMorphClip(name);
        if (index == UINT32_MAX) return false;
        morphState->clipIndex = index;
        morphState->clipTime = 0.0f;
        morphState->clipPlaying = true;
        morphState->clipPaused = false;
        return mesh->refreshMorphWeights(*morphState);
    }

    bool MESH::pauseMorphAnimation() noexcept
    {
        if (!morphState || morphState->clipIndex == UINT32_MAX || !morphState->clipPlaying) return false;
        morphState->clipPaused = true;
        return true;
    }

    bool MESH::resumeMorphAnimation() noexcept
    {
        if (!morphState || morphState->clipIndex == UINT32_MAX || !morphState->clipPlaying) return false;
        morphState->clipPaused = false;
        return true;
    }

    bool MESH::stopMorphAnimation()
    {
        if (!mesh || !morphState || morphState->clipIndex == UINT32_MAX) return false;
        morphState->clipIndex = UINT32_MAX;
        morphState->clipTime = 0.0f;
        morphState->clipPlaying = false;
        morphState->clipPaused = false;
        return mesh->refreshMorphWeights(*morphState);
    }

    bool MESH::seekMorphAnimation(float time)
    {
        if (!mesh || !morphState || morphState->clipIndex == UINT32_MAX || !std::isfinite(time)) return false;
        float duration = 0.0f;
        if (!mesh->getMorphClipDuration(morphState->clipIndex, &duration)) return false;
        morphState->clipTime = std::max(0.0f, std::min(duration, time));
        return mesh->refreshMorphWeights(*morphState);
    }

    bool MESH::getMorphAnimationTime(float *time) const noexcept
    {
        if (!time || !morphState || morphState->clipIndex == UINT32_MAX) return false;
        *time = morphState->clipTime;
        return true;
    }

    bool MESH::setMorphAnimationPlaybackSpeed(float speed) noexcept
    {
        if (!morphState || !std::isfinite(speed) || speed < 0.0f) return false;
        morphState->clipSpeed = speed;
        return true;
    }

    float MESH::getMorphAnimationPlaybackSpeed() const noexcept
    {
        return morphState ? morphState->clipSpeed : 1.0f;
    }

    void MESH::getMorphAnimationReport(MORPH_ANIMATION_REPORT &out) const noexcept
    {
        out = {};
        if (!morphState) return;
        out.targetCount = morphState->targetCount;
        out.clipCount = morphState->clipCount;
        out.deformationCount = morphState->evaluations;
        out.uploadCount = morphState->uploads;
        out.ready = morphState->ready && morphState->status == "ready";
        out.playing = morphState->clipPlaying;
        out.paused = morphState->clipPaused;
        out.clipIndex = morphState->clipIndex;
        out.clipTime = morphState->clipTime;
        out.playbackSpeed = morphState->clipSpeed;
        if (mesh && morphState->clipIndex < mesh->getTotalMorphClips())
        {
            out.clipDuration = mesh->getMorphClipDurationValue(morphState->clipIndex);
            out.clipName = mesh->getMorphClipName(morphState->clipIndex);
        }
        out.executionPath = !morphState->targetCount ? "none" :
            (morphState->ready ?
                (getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::GPU
                    ? "gpu-skeletal-composite" : "cpu") : "unsupported");
        out.morphExecutionPath = !morphState->targetCount ? "none" : morphState->morphExecutionPath;
        out.morphStatus = !morphState->targetCount ? "no-morph-data" : morphState->morphStatus;
        out.status = morphState->status.c_str();
    }

    bool MESH::prepareMorph(bool advancePose)
    {
        const bool shared = canUseSkeletalPoseSharing(nullptr);
        SKELETAL_ANIMATION_PLAYER &player = getSkeletalAnimationPlayer();
        if (advancePose && !shared && mesh->hasActiveSkeletalAnimation(player) &&
            !mesh->updateSkeletalAnimation(player, DEVICE::getInstance()->delta, this, getOnEndAnimation()))
        { morphState->status = "morph-skeletal-update-failed"; return false; }
        if (advancePose && !mesh->advanceMorph(*morphState, DEVICE::getInstance()->delta))
        { morphState->status = "morph-clip-advance-failed"; return false; }
        const SKELETAL_ANIMATION_PLAYER *source = shared ?
            &skeletalPoseSharingState->source->getSkeletalAnimationPlayer() : &player;
        const uint64_t revision = morphState->evaluations;
        const bool useGpuSkinning = getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::GPU;
        if (!mesh->prepareMorph(*morphState, source, useGpuSkinning)) return false;
        if (revision != morphState->evaluations) updateAABB();
        return true;
    }

    bool MESH::render()
    {
        if (!mesh)
            return false;
        const uint32_t indexAnimation = this->getIndexAnimation();
        ANIMATION *anim = this->getAnimation(indexAnimation);
        if (!anim)
            return false;

        ARTICULATED_ANIMATION_PLAYER &articulatedPlayer = this->getArticulatedAnimationPlayer();
        SKELETAL_ANIMATION_PLAYER &skeletalPlayer = this->getSkeletalAnimationPlayer();
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        const CAMERA &camera = device->getCamera();
        anim->updateAnimation(device->delta,this,this->getOnEndAnimation(),this->getOnEndFx());
        this->mesh->updateArticulatedAnimations(articulatedPlayer, device->delta,
                                                 this, this->getOnEndAnimation());
        const bool hasMorphPose = hasActiveMorphPose(this, morphState.get());
        if (hasMorphPose)
        {
            const bool prepared = prepareMorph(!morphState->poseAdvancedForRender);
            morphState->poseAdvancedForRender = false;
            if (!prepared) return false;
        }
        const bool hasSharedSkeletal = this->canUseSkeletalPoseSharing(nullptr);
        const bool hasSkeletal = hasSharedSkeletal ||
            this->mesh->hasActiveSkeletalAnimation(skeletalPlayer);
        if (!hasMorphPose && !hasSharedSkeletal && hasSkeletal && !this->mesh->updateSkeletalAnimation(
                skeletalPlayer, device->delta, this, this->getOnEndAnimation()))
            return false;
        const VEC3 &position = this->getPosition();
        const VEC3 &angle = this->getAngle();
        const VEC3 &scale = this->getScale();
        const MATRIX *viewMatrix = nullptr;
        const MATRIX *perspectiveMatrix = nullptr;
        if (this->is3DObject())
        {
            MatrixTranslationRotationScale(&SHADER::modelView, &position, &angle, &scale);
            SHADER::updateMvpAndLightMatrices(camera.matrixView, camera.matrixPerspective);
            viewMatrix = &camera.matrixView;
            perspectiveMatrix = &camera.matrixPerspective;
        }
        else if (this->is2dScreenObject())
        {
            VEC3 positionScreen(position.x * camera.scaleScreen2d.x,
                                position.y * camera.scaleScreen2d.y, position.z);
            device->transformeScreen2dToWorld2d_scaled(position.x, position.y, positionScreen);
            MatrixTranslationRotationScale(&SHADER::modelView, &positionScreen, &angle, &scale);
            SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
            viewMatrix = &camera.matrixView2d;
            perspectiveMatrix = &camera.matrixPerspective2d;
        }
        else
        {
            MatrixTranslationRotationScale(&SHADER::modelView, &position, &angle, &scale);
            SHADER::updateMvpAndLightMatrices(camera.matrixView2d, camera.matrixPerspective2d);
            viewMatrix = &camera.matrixView2d;
            perspectiveMatrix = &camera.matrixPerspective2d;
        }
        FX &fx = anim->getFx();
        this->setBlendState(anim->getBlendState());
        fx.shader.update();
        fx.setBlendOp();
        BUFFER_MESH *frameBuffer = this->mesh->getBuffer(static_cast<unsigned int>(anim->getIndexCurrentFrame()));
        fx.bindTextureAnimationEffect(frameBuffer ? frameBuffer->getRenderBuffer() : nullptr);
        const uint32_t frameIndex = static_cast<unsigned int>(anim->getIndexCurrentFrame());
        bool rendered = false;
        if (hasMorphPose)
        {
            if (fx.fxVS->getCurrentShader() || fx.fxPS->getCurrentShader())
            {
                morphState->status = "morph-custom-shader-unsupported";
                return false;
            }
            rendered = this->mesh->renderMorph(*morphState, &fx.shader, this);
        }
        else if (hasSkeletal)
        {
            const SKELETAL_ANIMATION_PLAYER *renderSkeletalPlayer = nullptr;
            if (hasSharedSkeletal)
                renderSkeletalPlayer = &skeletalPoseSharingState->source->getSkeletalAnimationPlayer();
            else
                renderSkeletalPlayer = &skeletalPlayer;
            if (skeletalWeightProfileIndex != 0 &&
                getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::GPU)
                rendered = this->renderGpuSkeletalProfile(*renderSkeletalPlayer, frameIndex, &fx.shader);
            else if (getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::CPU)
                rendered = this->renderCpuSkeletal(*renderSkeletalPlayer, frameIndex, &fx.shader);
            else
                rendered = this->mesh->renderSkeletal(*renderSkeletalPlayer, frameIndex, &fx.shader, this);
        }
        else if (this->mesh->hasActiveArticulatedAnimations(articulatedPlayer))
        {
            rendered = this->mesh->renderArticulatedStatic(articulatedPlayer, frameIndex,
                                                           &fx.shader, *viewMatrix, *perspectiveMatrix, this);
        }
        else
        {
            rendered = this->mesh->render(frameIndex, &fx.shader, this);
        }
        if (!rendered)
            return false;
        return true;
    }

    uint32_t MESH::getTotalSkeletalWeightProfiles() const noexcept
    {
        return mesh ? mesh->getTotalSkeletalWeightProfiles() : 0u;
    }

    const char *MESH::getSkeletalWeightProfileName(const uint32_t index) const noexcept
    {
        return mesh ? mesh->getSkeletalWeightProfileName(index) : nullptr;
    }

    bool MESH::setSkeletalWeightProfile(const uint32_t index) noexcept
    {
        if (!mesh || index >= mesh->getTotalSkeletalWeightProfiles())
            return false;
        if (index != 0 && morphState && morphState->targetCount)
            return false;
        if (skeletalWeightProfileIndex == index)
            return true;
        skeletalWeightProfileIndex = index;
        if (cpuSkeletalRenderState)
            cpuSkeletalRenderState->initialized = false;
        resolveSkeletalExecutionPath();
        updateAABB();
        return true;
    }

    uint32_t MESH::getSkeletalWeightProfile() const noexcept
    {
        return skeletalWeightProfileIndex;
    }

    bool MESH::renderCpuSkeletal(const SKELETAL_ANIMATION_PLAYER &player,
                                 const uint32_t frameIndex, SHADER *shader)
    {
        if (!mesh || !cpuSkeletalRenderState)
            return false;
        const skeletal::CANONICAL_WEIGHTS *weights = mesh->getSkeletalWeightProfile(
            skeletalWeightProfileIndex);
        return mesh->renderCpuSkeletal(player, frameIndex, cpuSkeletalRenderState->dynamicBuffer,
                                       cpuSkeletalRenderState->positions,
                                       cpuSkeletalRenderState->normals,
                                       cpuSkeletalRenderState->uvs,
                                       cpuSkeletalRenderState->initialized,
                                       weights,
                                       shader, this);
    }

    bool MESH::renderGpuSkeletalProfile(const SKELETAL_ANIMATION_PLAYER &player,
                                        const uint32_t frameIndex, SHADER *shader)
    {
        if (!mesh || !cpuSkeletalRenderState || skeletalWeightProfileIndex == 0)
            return false;
        if (cpuSkeletalRenderState->gpuProfileBuffers.size() <= skeletalWeightProfileIndex)
            cpuSkeletalRenderState->gpuProfileBuffers.resize(skeletalWeightProfileIndex + 1);
        std::unique_ptr<BUFFER_MESH> &profileBuffer =
            cpuSkeletalRenderState->gpuProfileBuffers[skeletalWeightProfileIndex];
        if (!profileBuffer)
            profileBuffer = std::make_unique<BUFFER_MESH>();
        return mesh->renderSkeletalWeightProfile(player, frameIndex, skeletalWeightProfileIndex,
                                                  *profileBuffer, shader, this);
    }
    
    bool MESH::onRestoreDevice()
    {
        if (this->editorPreviewMesh)
        {
            const std::string path = this->getInternalFileName();
            return MESH_EDITOR_ACCESS::loadPreview(*this, path.c_str());
        }
        this->releaseCpuSkeletalRenderState();
        this->morphState.reset();
		this->mesh = nullptr;
        const char *internalFileName = this->getInternalFileName();
        const bool ret = this->load(internalFileName);
        if (ret)
        {
            #if defined DEBUG
            PRINT_INFO_IF_DEBUG( "Mesh [%s] successfully restored",log_util::basename(internalFileName));
            #endif
        }
        #if defined DEBUG
        else
        {
            PRINT_IF_DEBUG( "Failed to restore mesh [%s]",log_util::basename(internalFileName));
        }
        #endif
        return ret;
    }
    
    bool MESH::isOnFrustum()
    {
        if (this->mesh && this->mesh->isLoaded())
        {
            const bool hasMorphPose = hasActiveMorphPose(this, morphState.get());
            if (hasMorphPose)
            {
                if (!prepareMorph(true)) return false;
                morphState->poseAdvancedForRender = true;
            }
            IS_ON_FRUSTUM verify(this);
            bool ret = verify.isOnFrustum(this->is3DObject(), this->is2dScreenObject());
            if(ret == false)
            {
                ANIMATION *anim = this->getAnimation();
                mbm::DEVICE* device = mbm::DEVICE::getInstance();
                anim->updateAnimation(device->delta, this, this->getOnEndAnimation(), this->getOnEndFx());
                this->mesh->updateArticulatedAnimations(this->getArticulatedAnimationPlayer(), device->delta,
                                                         this, this->getOnEndAnimation());
                const bool hasSharedSkeletal = this->canUseSkeletalPoseSharing(nullptr);
                if (!hasMorphPose && !hasSharedSkeletal &&
                    this->mesh->hasActiveSkeletalAnimation(this->getSkeletalAnimationPlayer()))
                    this->mesh->updateSkeletalAnimation(this->getSkeletalAnimationPlayer(),
                                                        device->delta, this,
                                                        this->getOnEndAnimation());
            }
            return ret;
        }
        return false;
    }
    
    //void MESH::onStop()
    //{
    //    this->releaseAnimation();
    //    this->mesh = nullptr;
    //}
    
    const mbm::PHYSICS_COLLIDERS * MESH::getPhysicsColliders() const
    {
        if (this->mesh)
            return &this->mesh->getPhysicsColliders();
        return nullptr;
    }
    
    const MESH_MBM * MESH::getMesh() const
    {
        return this->mesh;
    }

    FX*  MESH::getFx()const
    {
        auto * anim = getAnimation();
        if (anim)
            return &anim->getFx();
        return nullptr;
    }

    ANIMATION_MANAGER*  MESH::getAnimationManager()
    {
        return this;
    }

    FVF_PROVIDE_BY_ENGINE MESH::getFvfFromBuffer() const noexcept
    {
        if (mesh)
        {
            BUFFER_MESH* buf = mesh->getBuffer(0);
            if (buf && buf->hasLoadedRenderBuffer())
                return buf->getRenderBuffer()->fvf;
        }
        return FVF_PROVIDE_BY_ENGINE::FVF_NONE;
    }
    
    bool MESH::isLoaded() const
    {
        return this->mesh != nullptr;
    }

}
