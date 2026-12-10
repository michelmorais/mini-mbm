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

#include <sprite.h>
#include "sprite-editor-access.h"
#include <texture-manager.h>
#include <mesh-manager.h>
#include <util-interface.h>
#include <core_mbm/scene.h>

namespace mbm
{

    namespace
    {
        void applyMeshRenderBounds(RENDERIZABLE &renderizable, const MESH_MBM *mesh)
        {
            VEC3 renderBoundsMin;
            VEC3 renderBoundsMax;
            if (!mesh || !mesh->getRenderBounds(renderBoundsMin, renderBoundsMax))
            {
                renderizable.clearRenderBounds();
                return;
            }

            renderizable.setRenderBounds(renderBoundsMin, renderBoundsMax,
                                         RENDER_BOUNDS_SOURCE::GEOMETRY);
        }
    }

    SPRITE::SPRITE(const SCENE *scene, const bool _is3d, const bool _is2dScreen)
        : RENDERIZABLE(scene->getIdScene(), TYPE_CLASS_SPRITE, _is3d && _is2dScreen == false, _is2dScreen)
    {
        this->mesh = nullptr;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        device->addRenderizable(this);
    }
    
    SPRITE::~SPRITE()
    {
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        device->removeRenderizable(this);
        this->release();
    }
    
    void SPRITE::release()
    {
        this->releaseAnimation();
        this->mesh                  = nullptr;
        this->clearRenderBounds();
        this->setIndexAnimation(0);
        this->resetArticulatedAnimationPlayer();
        this->editorPreviewMesh.reset();
    }

    bool SPRITE_EDITOR_ACCESS::loadPreview(SPRITE &sprite, const char *fileName)
    {
        sprite.release();
        if (!fileName)
            return true;
        auto candidate = MESH_MANAGER::getInstance()->loadUncached(fileName, &sprite);
        if (!candidate)
            return false;
        sprite.editorPreviewMesh = std::move(candidate);
        sprite.mesh = sprite.editorPreviewMesh.get();
        const util::TYPE_MESH expectedType = util::TYPE_MESH_SPRITE;
        if (sprite.populateAnimationsFromMesh(sprite.mesh, &expectedType, "sprite preview") !=
            MeshLoadFinishResult::OK)
        {
            sprite.release();
            return false;
        }
        sprite.setInternalFileName(fileName);
        applyMeshRenderBounds(sprite, sprite.mesh);
        sprite.restartAnimation();
        sprite.startAutoplayAnimation();
        sprite.updateAABB();
        return true;
    }
    
    bool SPRITE::load(const char *fileName)
    {
        if (this->mesh != nullptr)
            return true;
        this->mesh = MESH_MANAGER::getInstance()->load(fileName, this);
        if (this->mesh)
        {
            const util::TYPE_MESH expectedType = util::TYPE_MESH_SPRITE;
            const MeshLoadFinishResult result = this->populateAnimationsFromMesh(this->mesh, &expectedType, "sprite");
            if (result == MeshLoadFinishResult::ANIMATION_FAILED)
            {
                this->release();
                return false;
            }
            else if (result != MeshLoadFinishResult::OK)
                return false;
            this->setInternalFileName(fileName);
            applyMeshRenderBounds(*this, this->mesh);
            this->restartAnimation();
            this->startAutoplayAnimation();
            this->updateAABB();
            return true;
        }
        return false;
    }

    void SPRITE::loadAsync(const char *fileName, std::function<void(bool success)> callback)
    {
        if (this->mesh != nullptr)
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
            const util::TYPE_MESH expectedType = util::TYPE_MESH_SPRITE;
            const MeshLoadFinishResult result = this->populateAnimationsFromMesh(this->mesh, &expectedType, "sprite");
            if (result == MeshLoadFinishResult::ANIMATION_FAILED)
            {
                this->release();
                if (callback)
                    callback(false);
                return;
            }
            else if (result != MeshLoadFinishResult::OK)
            {
                if (callback)
                    callback(false);
                return;
            }
            this->setInternalFileName(fileNameCopy.c_str());
            applyMeshRenderBounds(*this, this->mesh);
            this->restartAnimation();
            this->startAutoplayAnimation();
            this->updateAABB();
            if (callback)
                callback(true);
        });
    }

    const char * SPRITE::getFileName()
    {
        if (this->mesh)
            return this->mesh->getFilenameMesh();
        return nullptr;
    }

    void SPRITE::startAutoplayAnimation()
    {
        if (!this->mesh)
            return;
        const char *name = this->mesh->getAutoplayAnimationName();
        if (!name || !name[0])
            return;
        if (this->mesh->getAutoplayAnimationKind() == util::AUTOPLAY_ANIMATION_FRAME)
        {
            this->setAnimation(name);
            return;
        }
        if (this->mesh->getAutoplayAnimationKind() == util::AUTOPLAY_ANIMATION_ARTICULATED)
            this->playArticulatedAnimation(
                name, this->mesh->getArticulatedAnimationDefaultPriority(name));
    }

    bool SPRITE::playArticulatedAnimation(const char *name, const int priority,
                                          const float blendDuration, const float weight)
    {
        return this->mesh ? this->mesh->playArticulatedAnimation(
            this->getArticulatedAnimationPlayer(), name, priority, blendDuration, weight) : false;
    }

    uint32_t SPRITE::getTotalArticulatedAnimations() const noexcept
    {
        return this->mesh ? this->mesh->getTotalArticulatedAnimations() : 0;
    }

    const char *SPRITE::getArticulatedAnimationName(const uint32_t index) const noexcept
    {
        return this->mesh ? this->mesh->getArticulatedAnimationName(index) : nullptr;
    }

    bool SPRITE::pauseArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->pauseArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool SPRITE::resumeArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->resumeArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool SPRITE::disableArticulatedAnimation(const char *name) noexcept
    {
        return this->mesh ? this->mesh->disableArticulatedAnimation(this->getArticulatedAnimationPlayer(), name) : false;
    }

    bool SPRITE::seekArticulatedAnimation(const char *name, const float time) noexcept
    {
        return this->mesh ? this->mesh->seekArticulatedAnimation(this->getArticulatedAnimationPlayer(), name, time) : false;
    }

    bool SPRITE::getArticulatedAnimationTime(const char *name, float *time) const noexcept
    {
        return this->mesh ? this->mesh->getArticulatedAnimationTime(this->getArticulatedAnimationPlayer(), name, time) : false;
    }

    uint32_t SPRITE::getTotalArticulatedParts() const noexcept
    {
        return this->mesh ? this->mesh->getTotalArticulatedParts() : 0;
    }

    bool SPRITE::getArticulatedPartInfo(const uint32_t index, uint64_t *partId,
                                        uint32_t *frameIndex, uint32_t *subsetIndex,
                                        const char **name, uint64_t *parentPartId) const noexcept
    {
        if (!this->mesh || !partId || !frameIndex || !subsetIndex || !name || !parentPartId)
            return false;
        const util::ARTICULATED_PART_V11 *part = this->mesh->getArticulatedPart(index);
        if (!part)
            return false;
        *partId = part->partId;
        *frameIndex = part->frameIndex;
        *subsetIndex = part->subsetIndex;
        *name = part->name.c_str();
        *parentPartId = part->parentPartId;
        return true;
    }

    bool SPRITE::getArticulatedPartTransform(const char *partName, const bool worldSpace,
                                             uint64_t *partId, MATRIX *matrix, VEC3 *position,
                                             VEC3 *pivotPosition, float rotation[4], VEC3 *angle,
                                             VEC3 *scale) const noexcept
    {
        if (!this->mesh)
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
        return this->mesh->getArticulatedPartTransform(
            this->getArticulatedAnimationPlayer(), partName, modelMatrixPtr,
            partId, matrix, position, pivotPosition, rotation, angle, scale);
    }

    bool SPRITE::getArticulatedPartTransformById(const uint64_t requestedPartId,
                                                 const bool worldSpace, uint64_t *partId,
                                                 MATRIX *matrix, VEC3 *position,
                                                 VEC3 *pivotPosition, float rotation[4],
                                                 VEC3 *angle, VEC3 *scale) const noexcept
    {
        if (!this->mesh)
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
        return this->mesh->getArticulatedPartTransformById(
            this->getArticulatedAnimationPlayer(), requestedPartId, modelMatrixPtr,
            partId, matrix, position, pivotPosition, rotation, angle, scale);
    }
    
    bool SPRITE::isOnFrustum()
    {
        if (this->mesh)
        {
            IS_ON_FRUSTUM verify(this);
            bool ret = verify.isOnFrustum(this->is3DObject(), this->is2dScreenObject());
            if(ret == false)
            {
                ANIMATION *anim = this->getAnimation();
                mbm::DEVICE* device = mbm::DEVICE::getInstance();
                anim->updateAnimation(device->delta, this, this->getOnEndAnimation(), this->getOnEndFx());
                this->mesh->updateArticulatedAnimations(this->getArticulatedAnimationPlayer(), device->delta,
                                                         this, this->getOnEndAnimation());
            }
            return ret;
        }
        return false;
    }
    
    bool SPRITE::render()
    {
        if (!this->mesh)
            return false;
        const uint32_t indexAnimation = this->getIndexAnimation();
        ANIMATION *anim = this->getAnimation(indexAnimation);
        if (anim)
        {
            mbm::DEVICE* device = mbm::DEVICE::getInstance();
            const CAMERA &camera = device->getCamera();
            anim->updateAnimation(device->delta, this, this->getOnEndAnimation(),this->getOnEndFx());
            this->mesh->updateArticulatedAnimations(this->getArticulatedAnimationPlayer(), device->delta,
                                                     this, this->getOnEndAnimation());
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
            const bool rendered = this->mesh->hasActiveArticulatedAnimations(this->getArticulatedAnimationPlayer())
                ? this->mesh->renderArticulatedStatic(this->getArticulatedAnimationPlayer(), frameIndex, &fx.shader,
                                                      *viewMatrix, *perspectiveMatrix, this)
                : this->mesh->render(frameIndex, &fx.shader, this);
            if (!rendered)
                return false;
            return true;
        }
        return false;
    }
    
    bool SPRITE::onRestoreDevice()
    {
        if (this->editorPreviewMesh)
        {
            const std::string path = this->getInternalFileName();
            return SPRITE_EDITOR_ACCESS::loadPreview(*this, path.c_str());
        }
        this->mesh = nullptr;
        const char *internalFileName = this->getInternalFileName();
        if(this->load(internalFileName))
        {
            #if defined DEBUG
            PRINT_INFO_IF_DEBUG("sprite [%s] successfully restored", log_util::basename(internalFileName));
            #endif
            return true;
        }
        else
        {
            #if defined DEBUG
            PRINT_IF_DEBUG("Failed to restore sprite  [%s]", log_util::basename(internalFileName));
            #endif
            return false;
        }
    }
    
    const mbm::PHYSICS_COLLIDERS * SPRITE::getPhysicsColliders() const
    {
        if(this->mesh)
            return &this->mesh->getPhysicsColliders();
        return nullptr;
    }
    
    const MESH_MBM * SPRITE::getMesh() const
    {
        return this->mesh;
    }

    FX*  SPRITE::getFx()const
    {
        auto * anim = getAnimation();
        if (anim)
            return &anim->getFx();
        return nullptr;
    }

    ANIMATION_MANAGER*  SPRITE::getAnimationManager()
    {
        return this;
    }

    FVF_PROVIDE_BY_ENGINE SPRITE::getFvfFromBuffer() const noexcept
    {
        if (mesh)
        {
            BUFFER_MESH* buf = mesh->getBuffer(0);
            if (buf && buf->hasLoadedRenderBuffer())
                return buf->getRenderBuffer()->fvf;
        }
        return FVF_PROVIDE_BY_ENGINE::FVF_NONE;
    }
    
    bool SPRITE::isLoaded() const
    {
        return this->mesh != nullptr;
    }

}
