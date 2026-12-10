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

#ifndef SPRITE_GLES_H
#define SPRITE_GLES_H

#include <core_mbm/core-exports.h>
#include <core_mbm/device.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/animation.h>
#include <core_mbm/physics.h>
#include <functional>
#include <memory>


namespace mbm
{

class SPRITE : public RENDERIZABLE, public ANIMATION_MANAGER
{
  public:
    friend class RENDER_2_TEXTURE;
    API_IMPL SPRITE(const SCENE *scene, const bool _is3d, const bool _is2dScreen);
    API_IMPL virtual ~SPRITE();
    API_IMPL void release();
    API_IMPL bool load(const char *fileName);
    // Background-thread-friendly equivalent of load() - see MESH::loadAsync.
    API_IMPL void loadAsync(const char *fileName, std::function<void(bool success)> callback);
    API_IMPL const char *getFileName();
    API_IMPL bool playArticulatedAnimation(const char *name, const int priority = 0,
                                           const float blendDuration = 0.0f,
                                           const float weight = 1.0f);
    API_IMPL uint32_t getTotalArticulatedAnimations() const noexcept;
    API_IMPL const char *getArticulatedAnimationName(const uint32_t index) const noexcept;
    API_IMPL bool pauseArticulatedAnimation(const char *name) noexcept;
    API_IMPL bool resumeArticulatedAnimation(const char *name) noexcept;
    API_IMPL bool disableArticulatedAnimation(const char *name) noexcept;
    API_IMPL bool seekArticulatedAnimation(const char *name, const float time) noexcept;
    API_IMPL bool getArticulatedAnimationTime(const char *name, float *time) const noexcept;
    API_IMPL uint32_t getTotalArticulatedParts() const noexcept;
    API_IMPL bool getArticulatedPartInfo(uint32_t index, uint64_t *partId,
                                         uint32_t *frameIndex, uint32_t *subsetIndex,
                                         const char **name, uint64_t *parentPartId) const noexcept;
    API_IMPL bool getArticulatedPartTransform(const char *partName, bool worldSpace,
                                              uint64_t *partId, MATRIX *matrix,
                                              VEC3 *position, VEC3 *pivotPosition, float rotation[4],
                                              VEC3 *angle, VEC3 *scale) const noexcept;
    API_IMPL bool getArticulatedPartTransformById(uint64_t requestedPartId, bool worldSpace,
                                                  uint64_t *partId, MATRIX *matrix,
                                                  VEC3 *position, VEC3 *pivotPosition, float rotation[4],
                                                  VEC3 *angle, VEC3 *scale) const noexcept;
	API_IMPL FX*  getFx() const override;
	API_IMPL ANIMATION_MANAGER*  getAnimationManager() override;
	FVF_PROVIDE_BY_ENGINE getFvfFromBuffer() const noexcept override;

  private:
    friend class SPRITE_EDITOR_ACCESS;
    bool                     isOnFrustum() override;
    bool                     render() override;
    bool                     onRestoreDevice() override;
    void                     startAutoplayAnimation();
    const mbm::PHYSICS_COLLIDERS *getPhysicsColliders() const override;
    const MESH_MBM *         getMesh() const override;
    bool                     isLoaded() const override;

    MESH_MBM *mesh;
    std::unique_ptr<MESH_MBM> editorPreviewMesh;
    };
}

#endif
