/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2025      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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


#if defined (USE_OPENGL_ES)

#include <core_mbm/render-features.h>
#include <shader.h>
#include <device.h>
#include <light.h>
#include <texture-manager.h>
#include <specific-opengl_es.h>
#include "specific-opengl_es-buffer.h"
#include "specific-opengl_es-shader.h"
#include <util-interface.h>
#include <shader-var-cfg.h>
#include <draw-compatibility.h>
#include <skeletal-gles-shader-source.h>
#include <header-mesh.h>
#include <particle-control.h>
#include <algorithm>
#include "private/normal-map-gles.h"
#include "private/normal-map-upload.h"
#include "private/normal-map-preparation.h"

namespace mbm
{
    static uint32_t loadShaderProgram(BASE_SHADER* pShader, BASE_SHADER* vShader, void* ptrShaderSpecific, const char* vertShaderSrc, const char* fragShaderSrc);
    static uint32_t compileCodeShader(BASE_SHADER* ptrShader, const unsigned int type, const char* shaderSrc);

    // CULL_FRONT_AND_BACK is the cross-backend mesh value for rendering both sides. OpenGL's
    // glCullFace(GL_FRONT_AND_BACK) instead culls every triangle, so temporarily disable the
    // capability and restore the previous state when this draw returns (including early exits).
    struct ScopedMeshNoCulling
    {
        bool restore = false;

        explicit ScopedMeshNoCulling(const uint32_t modeCullFace) noexcept
        {
            if (modeCullFace != util::CULL_FRONT_AND_BACK || glIsEnabled(GL_CULL_FACE) != GL_TRUE)
                return;
            GLDisable(GL_CULL_FACE);
            restore = true;
        }

        ~ScopedMeshNoCulling() noexcept
        {
            if (restore)
            {
                GLEnable(GL_CULL_FACE);
            }
        }
    };

    // Process-lifetime cache of compiled "pure default shader pair" programs (no custom .cfg
    // effect), keyed by the small set of flags that fully determine the generated GLSL source
    // (see SHADER::compileShader). Every placed instance of the same mesh type would otherwise
    // recompile and relink byte-identical source from scratch -- cheap on a native GLSL driver,
    // but tens of ms per compile through ANGLE (the Windows GLES backend), which is what turned
    // placing 400 copies of one mesh into a multi-second stall on Windows only. Entries are never
    // evicted during normal operation (same lifetime philosophy as MESH_MANAGER::Impl::lsMeshes /
    // TEXTURE_MANAGER::Impl::lsTextures) and are only dropped wholesale on GL context loss/restore
    // (SHADER::clearDefaultProgramCache, called from CORE_MANAGER::onLostDevice), since every
    // previously compiled program id is invalid -- and may silently be reused for a *different*
    // program -- once the context is recreated.
    struct DefaultProgramCacheEntry
    {
        GLuint programObject;
        GLint  positionHandle, texCoordHandle, normalHandle;
#if USE_NORMAL_MAPPING_3D
        GLint tangentHandle;
#endif
        GLint  boneIndicesHandle, boneWeightsHandle;
        GLint  mvpMatrixHandle, mvMatrixHandle;
        GLint  bonePaletteHandle;
        uint32_t skeletalLbsPaletteSize;
        SKELETAL_SHADER_METHOD skeletalMethod;
        GLint  samplerHandle0, samplerHandle1, samplerHandle2, samplerHandle3, samplerHandle4, samplerHandle5;
    };

    static uint64_t makeDefaultProgramCacheKey(const FVF_PROVIDE_BY_ENGINE fvf,
                                                const bool useReservedLightScaffolding,
                                                const bool canUsePointLight2D,
                                                const uint32_t skeletalLbsPaletteSize,
                                                const SKELETAL_SHADER_METHOD skeletalMethod, const bool normalMapping)
    {
        return (static_cast<uint64_t>(normalMapping) << 63u) | (static_cast<uint64_t>(skeletalMethod) << 56u) |
               (static_cast<uint64_t>(skeletalLbsPaletteSize) << 8u) |
               (static_cast<uint64_t>(fvf) << 2u) |
               (useReservedLightScaffolding ? 2u : 0u) |
               (canUsePointLight2D ? 1u : 0u);
    }

    static std::unordered_map<uint64_t, DefaultProgramCacheEntry> &getDefaultProgramCache()
    {
        static std::unordered_map<uint64_t, DefaultProgramCacheEntry> cache;
        return cache;
    }

    void SHADER::clearDefaultProgramCache() noexcept
    {
        getDefaultProgramCache().clear();
    }

    static const MATRIX &getViewMatrixForLightTarget(const LIGHT_TARGET target)
    {
        const CAMERA &camera = DEVICE::getInstance()->getCamera();
        return target == LIGHT_TARGET_2DW ? camera.matrixView2d : camera.matrixView;
    }

    static VEC3 getLightDirectionView(const LIGHT_STATE &lightState, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTarget(target);
        VEC3 directionView(
            (lightState.directionalDirection.x * view._11) +
            (lightState.directionalDirection.y * view._21) +
            (lightState.directionalDirection.z * view._31),
            (lightState.directionalDirection.x * view._12) +
            (lightState.directionalDirection.y * view._22) +
            (lightState.directionalDirection.z * view._32),
            (lightState.directionalDirection.x * view._13) +
            (lightState.directionalDirection.y * view._23) +
            (lightState.directionalDirection.z * view._33));
        Vec3Normalize(&directionView, &directionView);
        return directionView;
    }

    static VEC3 getLightPositionView(const LIGHT_STATE &lightState, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTarget(target);
        return VEC3(
            (lightState.pointPosition.x * view._11) +
            (lightState.pointPosition.y * view._21) +
            (lightState.pointPosition.z * view._31) + view._41,
            (lightState.pointPosition.x * view._12) +
            (lightState.pointPosition.y * view._22) +
            (lightState.pointPosition.z * view._32) + view._42,
            (lightState.pointPosition.x * view._13) +
            (lightState.pointPosition.y * view._23) +
            (lightState.pointPosition.z * view._33) + view._43);
    }

    static VEC3 getPointLightPositionView(const VEC3 &pointPosition, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTarget(target);
        return VEC3(
            (pointPosition.x * view._11) +
            (pointPosition.y * view._21) +
            (pointPosition.z * view._31) + view._41,
            (pointPosition.x * view._12) +
            (pointPosition.y * view._22) +
            (pointPosition.z * view._32) + view._42,
            (pointPosition.x * view._13) +
            (pointPosition.y * view._23) +
            (pointPosition.z * view._33) + view._43);
    }

    static bool bufferHasUv(const BUFFER_GL *pBufferId) noexcept
    {
        if (pBufferId == nullptr)
            return false;
        return pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_UV ||
               pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
    }

    static bool bufferHasNormal(const BUFFER_GL *pBufferId) noexcept
    {
        if (pBufferId == nullptr)
            return false;
        return pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR ||
               pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
    }

    static int getReservedLightMode(const LIGHT_STATE &lightState, const LIGHT_TARGET target,
                                    const BUFFER_GL *pBufferId) noexcept
    {
        if (lightState.enabled == false)
            return 0;
        if (target == LIGHT_TARGET_2DW)
            return bufferHasUv(pBufferId) ? 2 : 0;
        return bufferHasNormal(pBufferId) ? 1 : 0;
    }

    static util::MATERIAL getReservedMaterialForCurrentRender()
    {
        util::MATERIAL material;
        if (DEVICE::getInstance()->getMaterialForCurrentRender(material))
            return material;
        material.Diffuse = COLOR(1.0f, 1.0f, 1.0f, 1.0f);
        material.Ambient = COLOR(1.0f, 1.0f, 1.0f, 1.0f);
        material.Specular = COLOR(0.0f, 0.0f, 0.0f, 1.0f);
        material.Emissive = COLOR(0.0f, 0.0f, 0.0f, 1.0f);
        material.Power = 0.0f;
        return material;
    }

    struct ScopedRenderizableContext
    {
        DEVICE *device;

        ScopedRenderizableContext(const RENDERIZABLE *renderizableOwner) noexcept
            : device(DEVICE::getInstance())
        {
            device->setRenderizableForCurrentRender(renderizableOwner);
        }

        ~ScopedRenderizableContext() noexcept
        {
            device->clearRenderizableForCurrentRender();
        }
    };

    static GLint getOptionalArrayUniformLocation(const uint32_t programObject, const char *uniformName)
    {
        char uniformNameIndex0[128];
        snprintf(uniformNameIndex0, sizeof(uniformNameIndex0), "%s[0]", uniformName);
        return GLGetUniformLocationOptional(programObject, uniformNameIndex0);
    }

    static void uploadReservedLightUniformsOpenGlEs(const uint32_t programObject, const BUFFER_GL *pBufferId,
                                                    const uint32_t subsetIndex)
    {
        if (programObject == 0)
            return;
        LIGHT_STATE lightState;
        LIGHT_TARGET lightTarget = LIGHT_TARGET_3D;
        const bool hasRenderLight = DEVICE::getInstance()->getLightStateForCurrentRender(lightState);
        DEVICE::getInstance()->getLightTargetForCurrentRender(lightTarget);
        if (hasRenderLight == false)
            lightState = LIGHT_STATE();
        const util::MATERIAL material = getReservedMaterialForCurrentRender();
        const int lightMode = getReservedLightMode(lightState, lightTarget, pBufferId);
        const int enabled = lightMode != 0 ? 1 : 0;
        const GLint basisHandle = GLGetUniformLocationOptional(programObject,"HasTangentBasis");
        if (basisHandle != -1) { GLUniform1i(basisHandle,0); }
        const int hasNormalMap = (lightMode == 2 && pBufferId && pBufferId->getTextureByStage(2, subsetIndex)) ? 1 : 0;
        const VEC3 directionView = getLightDirectionView(lightState, lightTarget);
        VEC3 positionView = getLightPositionView(lightState, lightTarget);
        COLOR lightColor = lightTarget == LIGHT_TARGET_2DW ? lightState.pointColor : lightState.directionalColor;
        float lightRadius = lightState.pointRadius;
        float lightPositionViewArray[DEFAULT_SUPPORTED_MAX_LIGHTS * 3] = {};
        float lightRadiusArray[DEFAULT_SUPPORTED_MAX_LIGHTS] = {};
        float lightColorArray[DEFAULT_SUPPORTED_MAX_LIGHTS * 4] = {};
        uint32_t selectedPointLightCount = 0u;
        // Point-light selection now runs for LightMode 1 (3D, combined with directional) too, not just
        // 2 (2D, point-only) - see docs/light.md. The legacy scalar LightPositionView/LightColor/LightRadius
        // fallback (read only by the canUsePointLight2D==false custom-vertex-shader shader variant) keeps
        // being overridden by the nearest selection for LightMode 2 only, exactly as before.
        if (lightMode == 1 || lightMode == 2)
        {
            LIGHT_POINT_SELECTION pointLightSelections[DEFAULT_SUPPORTED_MAX_LIGHTS];
            selectedPointLightCount = DEVICE::getInstance()->getSelectedPointLightsForCurrentRender(
                pointLightSelections, DEFAULT_SUPPORTED_MAX_LIGHTS);
            for (uint32_t i = 0; i < selectedPointLightCount; ++i)
            {
                const VEC3 selectedPositionView =
                    getPointLightPositionView(pointLightSelections[i].pointLight.position, lightTarget);
                lightPositionViewArray[(i * 3u) + 0u] = selectedPositionView.x;
                lightPositionViewArray[(i * 3u) + 1u] = selectedPositionView.y;
                lightPositionViewArray[(i * 3u) + 2u] = selectedPositionView.z;
                lightRadiusArray[i] = pointLightSelections[i].pointLight.radius;
                lightColorArray[(i * 4u) + 0u] = pointLightSelections[i].pointLight.color.r;
                lightColorArray[(i * 4u) + 1u] = pointLightSelections[i].pointLight.color.g;
                lightColorArray[(i * 4u) + 2u] = pointLightSelections[i].pointLight.color.b;
                lightColorArray[(i * 4u) + 3u] = pointLightSelections[i].pointLight.color.a;
            }
            if (lightMode == 2 && selectedPointLightCount > 0u)
            {
                positionView.x = lightPositionViewArray[0];
                positionView.y = lightPositionViewArray[1];
                positionView.z = lightPositionViewArray[2];
                lightRadius = lightRadiusArray[0];
                lightColor = COLOR(lightColorArray[0], lightColorArray[1], lightColorArray[2], lightColorArray[3]);
            }
        }
        else
        {
            lightPositionViewArray[0] = positionView.x;
            lightPositionViewArray[1] = positionView.y;
            lightPositionViewArray[2] = positionView.z;
            lightRadiusArray[0] = lightRadius;
            lightColorArray[0] = lightColor.r;
            lightColorArray[1] = lightColor.g;
            lightColorArray[2] = lightColor.b;
            lightColorArray[3] = lightColor.a;
        }
        const int lightCount = (lightMode == 1 || lightMode == 2) ? static_cast<int>(selectedPointLightCount) : (enabled != 0 ? 1 : 0);

        GLint handle = GLGetUniformLocationOptional(programObject, "LightEnabled");
        if (handle != -1)
        {
            GLUniform1i(handle, enabled);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightCount");
        if (handle != -1)
        {
            GLUniform1i(handle, lightCount);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightMode");
        if (handle != -1)
        {
            GLUniform1i(handle, lightMode);
        }
        handle = GLGetUniformLocationOptional(programObject, "AmbientColor");
        if (handle != -1)
        {
            GLUniform4f(handle, lightState.ambientColor.r, lightState.ambientColor.g,
                        lightState.ambientColor.b, lightState.ambientColor.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightDirectionView");
        if (handle != -1)
        {
            GLUniform3f(handle, directionView.x, directionView.y, directionView.z);
        }
        handle = GLGetUniformLocationOptional(programObject, "DirectionalColor");
        if (handle != -1)
        {
            GLUniform4f(handle, lightState.directionalColor.r, lightState.directionalColor.g,
                        lightState.directionalColor.b, lightState.directionalColor.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightPositionView");
        if (handle != -1)
        {
            GLUniform3f(handle, positionView.x, positionView.y, positionView.z);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightRadius");
        if (handle != -1)
        {
            GLUniform1f(handle, lightRadius);
        }
        handle = GLGetUniformLocationOptional(programObject, "LightColor");
        if (handle != -1)
        {
            GLUniform4f(handle, lightColor.r, lightColor.g, lightColor.b, lightColor.a);
        }
        handle = getOptionalArrayUniformLocation(programObject, "LightPositionView");
        if (handle != -1)
        {
            glUniform3fv(handle, DEFAULT_SUPPORTED_MAX_LIGHTS, lightPositionViewArray);
        }
        handle = getOptionalArrayUniformLocation(programObject, "LightRadius");
        if (handle != -1)
        {
            glUniform1fv(handle, DEFAULT_SUPPORTED_MAX_LIGHTS, lightRadiusArray);
        }
        handle = getOptionalArrayUniformLocation(programObject, "LightColor");
        if (handle != -1)
        {
            glUniform4fv(handle, DEFAULT_SUPPORTED_MAX_LIGHTS, lightColorArray);
        }
        handle = GLGetUniformLocationOptional(programObject, "HasNormalMap");
        if (handle != -1)
        {
            GLUniform1i(handle, hasNormalMap);
        }
        handle = GLGetUniformLocationOptional(programObject, "MaterialDiffuse");
        if (handle != -1)
        {
            GLUniform4f(handle, material.Diffuse.r, material.Diffuse.g, material.Diffuse.b, material.Diffuse.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "MaterialAmbient");
        if (handle != -1)
        {
            GLUniform4f(handle, material.Ambient.r, material.Ambient.g, material.Ambient.b, material.Ambient.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "MaterialSpecular");
        if (handle != -1)
        {
            GLUniform4f(handle, material.Specular.r, material.Specular.g, material.Specular.b, material.Specular.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "MaterialEmissive");
        if (handle != -1)
        {
            GLUniform4f(handle, material.Emissive.r, material.Emissive.g, material.Emissive.b, material.Emissive.a);
        }
        handle = GLGetUniformLocationOptional(programObject, "MaterialPower");
        if (handle != -1)
        {
            GLUniform1f(handle, material.Power);
        }
    }

    static const TEXTURE *getBoundTextureForRoleOpenGlEs(const BUFFER_GL *pBufferId,
                                                         const uint32_t subsetIndex,
                                                         const TEXTURE_ROLE role)
    {
        if (pBufferId == nullptr)
            return nullptr;
        const uint32_t stageIndex = static_cast<uint32_t>(getTextureRoleBackendSlot(role));
        // Callers always pass subsetIndex=0 for TEXTURE_ROLE_ANIMATION_EFFECT (it's one shared
        // texture per animation, not per-subset - see the per-draw-call bind sites), so no
        // role-specific override is needed here.
        const TEXTURE *texture = pBufferId->getTextureByStage(stageIndex, subsetIndex);
        if (texture)
            return texture;
        return TEXTURE_MANAGER::getInstance()->getFallbackTexture(role);
    }

    static void bindTextureRoleOpenGlEs(const BUFFER_GL *pBufferId,
                                        const uint32_t subsetIndex,
                                        const TEXTURE_ROLE role,
                                        const GLint samplerHandle)
    {
        const int backendSlot = getTextureRoleBackendSlot(role);
        GLActiveTexture(GL_TEXTURE0 + backendSlot);
        const TEXTURE *texture = getBoundTextureForRoleOpenGlEs(pBufferId, subsetIndex, role);
        GLBindTexture(GL_TEXTURE_2D, texture ? texture->getBackendTextureId() : 0);
        if (samplerHandle != -1)
        {
            GLUniform1i(samplerHandle, backendSlot);
        }
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    static bool bindMorphTextureBlendOpenGlEs(const BUFFER_GL *pBufferId,
                                               const uint32_t subsetIndex,
                                               const GLES_PS_VS *shader)
    {
        if (!shader || !shader->morphTextureBlendActive) return true;
        TEXTURE *texture = pBufferId ? pBufferId->getTextureByStage(6, subsetIndex) : nullptr;
        if (!texture) return false;
        GLActiveTexture(GL_TEXTURE7);
        GLBindTexture(GL_TEXTURE_2D, texture->getBackendTextureId());
        return true;
    }
#endif

    static const std::vector<float> &getIdentityLbsPalette(const uint32_t boneCount)
    {
        static std::unordered_map<uint32_t, std::vector<float>> palettes;
        auto found = palettes.find(boneCount);
        if (found != palettes.end())
            return found->second;
        std::vector<float> values(static_cast<size_t>(boneCount) * 12u, 0.0f);
        for (uint32_t bone = 0; bone < boneCount; ++bone)
        {
            values[(bone * 12u) + 0u] = 1.0f;
            values[(bone * 12u) + 5u] = 1.0f;
            values[(bone * 12u) + 10u] = 1.0f;
        }
        return palettes.emplace(boneCount, std::move(values)).first->second;
    }

    static const std::vector<float> &getIdentityDqsPalette(const uint32_t boneCount)
    {
        static std::unordered_map<uint32_t, std::vector<float>> palettes;
        auto found = palettes.find(boneCount);
        if (found != palettes.end())
            return found->second;
        std::vector<float> values(static_cast<size_t>(boneCount) * 8u, 0.0f);
        for (uint32_t bone = 0; bone < boneCount; ++bone)
            values[(bone * 8u) + 3u] = 1.0f;
        return palettes.emplace(boneCount, std::move(values)).first->second;
    }

    static const float *resolveLbsPalette(const GLES_PS_VS *gles, const float *rows,
                                          const uint32_t floatCount)
    {
        const uint32_t floatsPerBone = gles->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID ? 8u : 12u;
        if (rows)
            return floatCount == gles->skeletalLbsPaletteSize * floatsPerBone ? rows : nullptr;
        return gles->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID
            ? getIdentityDqsPalette(gles->skeletalLbsPaletteSize).data()
            : getIdentityLbsPalette(gles->skeletalLbsPaletteSize).data();
    }

    static bool bindAndUploadLbsIndexed(const GLES_PS_VS *gles, const BUFFER_SPECIFIC *buffer,
                                        const float *paletteRows, const uint32_t paletteFloatCount)
    {
        if (gles->skeletalLbsPaletteSize == 0)
            return true;
        if (gles->boneIndicesHandle < 0 || gles->boneWeightsHandle < 0 ||
            gles->bonePaletteHandle < 0 || !buffer->vboBoneIndicesIB || !buffer->vboBoneWeightsIB)
            return false;
        GLBindBuffer(GL_ARRAY_BUFFER, buffer->vboBoneIndicesIB);
        GLEnableVertexAttribArray(gles->boneIndicesHandle);
        GLVertexAttribPointer(gles->boneIndicesHandle, 4, GL_FLOAT, GL_FALSE, 4 * sizeof(float), nullptr);
        GLBindBuffer(GL_ARRAY_BUFFER, buffer->vboBoneWeightsIB);
        GLEnableVertexAttribArray(gles->boneWeightsHandle);
        GLVertexAttribPointer(gles->boneWeightsHandle, 4, GL_FLOAT, GL_FALSE, 4 * sizeof(float), nullptr);
        const float *palette = resolveLbsPalette(gles, paletteRows, paletteFloatCount);
        if (!palette)
            return false;
        const uint32_t vectorsPerBone = gles->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID ? 2u : 3u;
        glUniform4fv(gles->bonePaletteHandle, static_cast<GLsizei>(gles->skeletalLbsPaletteSize * vectorsPerBone),
                     palette);
        return true;
    }

    static bool bindAndUploadLbsSubset(const GLES_PS_VS *gles, const BUFFER_SPECIFIC *buffer,
                                       const uint32_t subset, const float *paletteRows,
                                       const uint32_t paletteFloatCount)
    {
        if (gles->skeletalLbsPaletteSize == 0)
            return true;
        if (gles->boneIndicesHandle < 0 || gles->boneWeightsHandle < 0 ||
            gles->bonePaletteHandle < 0 || subset >= buffer->skinSubsetCount ||
            !buffer->vboBoneIndicesVB || !buffer->vboBoneWeightsVB ||
            !buffer->vboBoneIndicesVB[subset] || !buffer->vboBoneWeightsVB[subset])
            return false;
        GLBindBuffer(GL_ARRAY_BUFFER, buffer->vboBoneIndicesVB[subset]);
        GLEnableVertexAttribArray(gles->boneIndicesHandle);
        GLVertexAttribPointer(gles->boneIndicesHandle, 4, GL_FLOAT, GL_FALSE, 4 * sizeof(float), nullptr);
        GLBindBuffer(GL_ARRAY_BUFFER, buffer->vboBoneWeightsVB[subset]);
        GLEnableVertexAttribArray(gles->boneWeightsHandle);
        GLVertexAttribPointer(gles->boneWeightsHandle, 4, GL_FLOAT, GL_FALSE, 4 * sizeof(float), nullptr);
        const float *palette = resolveLbsPalette(gles, paletteRows, paletteFloatCount);
        if (!palette)
            return false;
        const uint32_t vectorsPerBone = gles->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID ? 2u : 3u;
        glUniform4fv(gles->bonePaletteHandle, static_cast<GLsizei>(gles->skeletalLbsPaletteSize * vectorsPerBone),
                     palette);
        return true;
    }

    static bool bindMorph(const GLES_PS_VS *gles, const BUFFER_SPECIFIC *buffer,
                                const float *weights, const uint32_t weightCount)
    {
        if (!gles->morphActive)
            return true;
        if (!buffer || !buffer->morphTexture || !weights ||
            weightCount != gles->morphTargetCount || gles->morphTextureHandle < 0 ||
            gles->morphWeightsHandle < 0)
            return false;
        GLActiveTexture(GL_TEXTURE6);
        GLBindTexture(GL_TEXTURE_2D, buffer->morphTexture);
        GLUniform1i(gles->morphTextureHandle, 6);
        GLUniform1fv(gles->morphWeightsHandle, static_cast<GLsizei>(weightCount), weights);
        return true;
    }

    static GLenum getOpenGlEsModeDraw(const uint32_t mode_draw)
    {
        switch (mode_draw)
        {
            case util::MODE_DRAW_POINTS:
            {
                return GL_POINTS;
            }
            break;
            case util::MODE_DRAW_LINES:
            {
                return GL_LINES;
            }
            break;
            case util::MODE_DRAW_LINE_LOOP:
            {
                return GL_LINE_LOOP;
            }
            break;
            case util::MODE_DRAW_LINE_STRIP:
            {
                return GL_LINE_STRIP;
            }
            break;
            case util::MODE_DRAW_TRIANGLES:
            {
                return GL_TRIANGLES;
            }
            break;
            case util::MODE_DRAW_TRIANGLE_STRIP:
            {
                return GL_TRIANGLE_STRIP;
            }
            break;
            case util::MODE_DRAW_TRIANGLE_FAN:
            {
                return GL_TRIANGLE_FAN;
            }
            break;
            default:
            {
                ERROR_AT(__LINE__, __FILE__, "Mode draw for OpenGlEs incorrect!, returning GL_TRIANGLES");
            }
            break;
        }
        return GL_TRIANGLES;
    }

    // Disable vertex attrib arrays not used for this draw so ANGLE (and strict drivers) do not see
    // stale enabled state from another program (e.g. ImGui) and raise GL_INVALID_OPERATION.
    static void disableUnusedVertexAttribs(const GLES_PS_VS* gles, bool useNormal, bool useTexCoord)
    {
        GLint maxAttribs = 0;
        glGetIntegerv(GL_MAX_VERTEX_ATTRIBS, &maxAttribs);
        const int pos = gles->positionHandle;
        const int norm = useNormal && gles->normalHandle >= 0 ? gles->normalHandle : -1;
        const int tex = useTexCoord && gles->texCoordHandle >= 0 ? gles->texCoordHandle : -1;
        const int boneIndices = gles->boneIndicesHandle;
        const int boneWeights = gles->boneWeightsHandle;
        const int morphVertexId = gles->morphVertexIdHandle;
        for (GLint a = 0; a < maxAttribs; ++a)
        {
            if (a != pos && a != norm && a != tex && a != boneIndices && a != boneWeights && a != morphVertexId)
                glDisableVertexAttribArray(static_cast<GLuint>(a));
        }
    }

    BUFFER_GL::BUFFER_GL():
        indexStartIB(nullptr),
        indexCountIB(nullptr),
        vertexStartVB(nullptr),
        vertexCountVB(nullptr),
        sizeOfArrayVertex(0),
        fvf(FVF_PROVIDE_BY_ENGINE::FVF_POS_UV),
        mode_draw(GL_TRIANGLES),
        mode_cull_face(GL_BACK),
        mode_front_face_direction(GL_CW),
        totalSubset(0),
        initializedIndexBuffer(false)
    {
        setBackendBuffer(new BUFFER_SPECIFIC());
    }

    BUFFER_GL::~BUFFER_GL()
    {
        release();
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        if(backendBuffer)
        {
            // Deleting a void* pointer directly in C++ is undefined behavior and should be avoided. 
            delete static_cast<BUFFER_SPECIFIC*>(backendBuffer);
        }
        setBackendBuffer(nullptr);
        texturesByStage.clear();
    }

    BUFFER_SPECIFIC::BUFFER_SPECIFIC() noexcept : 
        vboIndexSubsetIB(nullptr),
        vboVertexSubsetVB(nullptr),
        vboNormalSubsetVB(nullptr),
        vboTextureSubsetVB(nullptr),
        vboBoneIndicesIB(0),
        vboBoneWeightsIB(0),
        vboBoneIndicesVB(nullptr),
        vboBoneWeightsVB(nullptr),
        skinSubsetCount(0),
        morphTexture(0),
        vboMorphVertexIdIB(0),
        vboMorphVertexIdVB(nullptr),
        morphSubsetCount(0),
        morphTextureWidth(0),
        morphTextureHeight(0),
        morphRowsPerTarget(0),
        morphTargetCount(0),
        morphHasNormals(false)
    {
        memset(vboVertNorTexIB, 0, sizeof(vboVertNorTexIB));
    }

    BUFFER_SPECIFIC::~BUFFER_SPECIFIC()
    {
        this->release();
    }

    void BUFFER_SPECIFIC::releaseMorph()
    {
        if (morphTexture)
        {
            GLDeleteTextures(1, &morphTexture);
        }
        morphTexture = 0;
        if (vboMorphVertexIdIB)
        {
            GLDeleteBuffers(1, &vboMorphVertexIdIB);
        }
        vboMorphVertexIdIB = 0;
        if (vboMorphVertexIdVB)
        {
            GLDeleteBuffers(static_cast<GLsizei>(morphSubsetCount), vboMorphVertexIdVB);
            delete[] vboMorphVertexIdVB;
        }
        vboMorphVertexIdVB = nullptr;
        morphSubsetCount = 0;
        morphTextureWidth = 0;
        morphTextureHeight = 0;
        morphRowsPerTarget = 0;
        morphTargetCount = 0;
        morphHasNormals = false;
    }

#if USE_NORMAL_MAPPING_3D
    void BUFFER_SPECIFIC::releaseNormalMap()
    {
        for (auto &subset : normalMapSubsets)
            for (auto &batch : subset.batches)
            { GLDeleteBuffers(2, batch.buffers); }
        normalMapSubsets.clear();
    }

#endif
    void BUFFER_SPECIFIC::release()
    {
#if USE_NORMAL_MAPPING_3D
        releaseNormalMap();
#endif
        if (vboVertNorTexIB[0])
        {
            GLDeleteBuffers(3, vboVertNorTexIB);
        }
        memset(vboVertNorTexIB, 0, sizeof(vboVertNorTexIB));
        
        if (vboIndexSubsetIB)
            delete[] vboIndexSubsetIB;
        vboIndexSubsetIB = nullptr;

        if (vboVertexSubsetVB)
            delete[] vboVertexSubsetVB;
        vboVertexSubsetVB = nullptr;

        if (vboNormalSubsetVB)
            delete[] vboNormalSubsetVB;
        vboNormalSubsetVB = nullptr;

        if (vboTextureSubsetVB)
            delete[] vboTextureSubsetVB;
        vboTextureSubsetVB = nullptr;

        if (vboBoneIndicesIB)
        {
            GLDeleteBuffers(1, &vboBoneIndicesIB);
        }
        if (vboBoneWeightsIB)
        {
            GLDeleteBuffers(1, &vboBoneWeightsIB);
        }
        vboBoneIndicesIB = 0;
        vboBoneWeightsIB = 0;
        if (vboBoneIndicesVB)
        {
            GLDeleteBuffers(static_cast<GLsizei>(skinSubsetCount), vboBoneIndicesVB);
            delete[] vboBoneIndicesVB;
        }
        if (vboBoneWeightsVB)
        {
            GLDeleteBuffers(static_cast<GLsizei>(skinSubsetCount), vboBoneWeightsVB);
            delete[] vboBoneWeightsVB;
        }
        vboBoneIndicesVB = nullptr;
        vboBoneWeightsVB = nullptr;
        skinSubsetCount = 0;
        releaseMorph();
    }

    void BUFFER_GL::release()
    {
#if USE_NORMAL_MAPPING_3D
        normal_map::discardSource(this);
#endif
        if (this->vertexStartVB)
            delete[] this->vertexStartVB;
        if (this->vertexCountVB)
            delete[] this->vertexCountVB;
        if (this->indexStartIB)
            delete[] this->indexStartIB;
        if (this->indexCountIB)
            delete[] this->indexCountIB;

        this->vertexStartVB = nullptr;
        this->vertexCountVB = nullptr;
        this->indexStartIB = nullptr;
        this->indexCountIB = nullptr;
        this->sizeOfArrayVertex = 0;
        this->initializedIndexBuffer = false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->release();
        totalSubset   = 0;
    }

    bool BUFFER_GL::loadBuffer(const mbm::VEC3 *vertex, // type vertex buffer
        const mbm::VEC3 *normal,const mbm::VEC2 *uv,const uint32_t sizeOfArrayVertex,
        const uint32_t totalSubsets,const int *vertexStartSubset,const int *vertexCountSubset,const util::INFO_DRAW_MODE * info_draw_mode, const bool isDynamic)
    {
        this->release();
        if (!vertex || !sizeOfArrayVertex || !totalSubsets || !vertexStartSubset || !vertexCountSubset)
            return false;
        const GLenum usage           = isDynamic ? GL_DYNAMIC_DRAW : GL_STATIC_DRAW;
        this->totalSubset            = totalSubsets;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->vboVertexSubsetVB  = new uint32_t[totalSubset];
        backendBuffer->vboNormalSubsetVB  = new uint32_t[totalSubset];
        backendBuffer->vboTextureSubsetVB = new uint32_t[totalSubset];
        this->initializeVertexBufferControl(totalSubsets, sizeOfArrayVertex, vertexStartSubset, vertexCountSubset, info_draw_mode);
        this->fvf = (normal && uv) ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV : (normal ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR : (uv ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV : FVF_PROVIDE_BY_ENGINE::FVF_POS));
        memset(backendBuffer->vboVertexSubsetVB, 0, sizeof(uint32_t) *  static_cast<size_t>(totalSubset));
        memset(backendBuffer->vboNormalSubsetVB, 0, sizeof(uint32_t) *  static_cast<size_t>(totalSubset));
        memset(backendBuffer->vboTextureSubsetVB, 0, sizeof(uint32_t) * static_cast<size_t>(totalSubset));
        GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboVertexSubsetVB);
        if (!backendBuffer->vboVertexSubsetVB[0])
        {
            this->release();
            return false;
        }

        if (normal)
        {
            GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboNormalSubsetVB);
        }

        if (uv)
        {
            GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboTextureSubsetVB);
        }
        for (uint32_t i = 0; i < totalSubset; ++i)
        {
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertexSubsetVB[i]);
            GLBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(sizeof(mbm::VEC3) *  static_cast<size_t>(this->vertexCountVB[i])), &vertex[this->vertexStartVB[i]], usage);
            if (normal)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboNormalSubsetVB[i]);
                GLBufferData(GL_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeof(mbm::VEC3) * static_cast<size_t>(this->vertexCountVB[i])), &normal[this->vertexStartVB[i]],usage);
            }
            if (uv)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboTextureSubsetVB[i]);
                GLBufferData(GL_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeof(mbm::VEC2) * static_cast<size_t>(this->vertexCountVB[i])), &uv[this->vertexStartVB[i]],usage);
            }
        }
        GLBindBuffer(GL_ARRAY_BUFFER, 0);

        return true;
    }

    bool BUFFER_GL::loadBuffer(const VEC3 *vertex, // type index buffer
        const VEC3 *normal,const VEC2 *uv,const uint32_t sizeOfArrayVertex,
        const uint16_t *arrayIndices,const uint32_t totalSubsets,const int *indexStartSubset,
        const int *indexCountSubset,const util::INFO_DRAW_MODE * info_draw_mode)
    {
        release();
        if (!vertex || !sizeOfArrayVertex || !arrayIndices || !totalSubsets || !indexStartSubset || !indexCountSubset)
            return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        GLGenBuffers(3, backendBuffer->vboVertNorTexIB);
        if (backendBuffer->vboVertNorTexIB[0] == 0)
            return false;
        this->totalSubset      = totalSubsets;
        backendBuffer->vboIndexSubsetIB = new uint32_t[totalSubset];
        this->initializeIndexBufferControl(totalSubsets, sizeOfArrayVertex, indexStartSubset, indexCountSubset, info_draw_mode);
        this->fvf = (normal && uv) ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV : (normal ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR : (uv ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV : FVF_PROVIDE_BY_ENGINE::FVF_POS));
        memset(backendBuffer->vboIndexSubsetIB, 0, sizeof(uint32_t) * static_cast<size_t>(totalSubset));
        GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboIndexSubsetIB);
        if (!backendBuffer->vboIndexSubsetIB[0])
        {
            this->release();
            return false;
        }

        GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[0]);
        GLBufferData(GL_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeOfArrayVertex * sizeof(mbm::VEC3)), vertex, GL_STATIC_DRAW);

        if (normal)
        {
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[1]);
            GLBufferData(GL_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeOfArrayVertex * sizeof(mbm::VEC3)), normal, GL_STATIC_DRAW);
        }

        if (uv)
        {
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[2]);
            GLBufferData(GL_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeOfArrayVertex * sizeof(mbm::VEC2)), uv, GL_STATIC_DRAW);
        }

        for (uint32_t i = 0; i < this->totalSubset; ++i)
        {
            GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[i]);
            GLBufferData(GL_ELEMENT_ARRAY_BUFFER,static_cast<GLsizeiptr>(sizeof(unsigned short) * static_cast<size_t>(this->indexCountIB[i])),&arrayIndices[this->indexStartIB[i]], GL_STATIC_DRAW);
        }

        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        return true;
    }

    bool BUFFER_GL::loadBufferDynamic(const uint16_t *arrayIndices, 
                                      const unsigned int totalSubsets, 
                                      const int *indexStartSubset,
                                      const int *indexCountSubset,
                                      const bool hasNormal,
                                      const bool hasUv,
                                      const util::INFO_DRAW_MODE * info_draw_mode)
    {
        release();
        if (!arrayIndices || !totalSubsets || !indexStartSubset || !indexCountSubset)
            return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        this->totalSubset      = totalSubsets;
        uint32_t vertexCount = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            const int indexStart = indexStartSubset[i];
            const int indexCount = indexCountSubset[i];
            if (indexStart < 0 || indexCount <= 0)
            {
                this->release();
                return false;
            }
            for (int j = 0; j < indexCount; ++j)
            {
                const uint32_t candidate = static_cast<uint32_t>(arrayIndices[indexStart + j]) + 1u;
                if (candidate > vertexCount)
                    vertexCount = candidate;
            }
        }
        if (vertexCount == 0)
            return false;
        GLGenBuffers(3, backendBuffer->vboVertNorTexIB);
        if (backendBuffer->vboVertNorTexIB[0] == 0)
        {
            this->release();
            return false;
        }
        backendBuffer->vboIndexSubsetIB = new uint32_t[totalSubset];
        memset(backendBuffer->vboIndexSubsetIB, 0, sizeof(uint32_t) * totalSubset);
        this->initializeIndexBufferControl(totalSubsets, vertexCount, indexStartSubset, indexCountSubset, info_draw_mode);
        this->fvf = (hasNormal && hasUv) ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV : (hasNormal ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR : (hasUv ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV : FVF_PROVIDE_BY_ENGINE::FVF_POS));
        GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[0]);
        GLBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(vertexCount * sizeof(mbm::VEC3)), nullptr, GL_DYNAMIC_DRAW);
        if (hasNormal)
        {
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[1]);
            GLBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(vertexCount * sizeof(mbm::VEC3)), nullptr, GL_DYNAMIC_DRAW);
        }
        if (hasUv)
        {
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[2]);
            GLBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(vertexCount * sizeof(mbm::VEC2)), nullptr, GL_DYNAMIC_DRAW);
        }
        GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboIndexSubsetIB);
        if (!backendBuffer->vboIndexSubsetIB[0])
        {
            this->release();
            return false;
        }

        for (uint32_t i = 0; i < this->totalSubset; ++i)
        {
            GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[i]);
            GLBufferData(GL_ELEMENT_ARRAY_BUFFER,static_cast<GLsizeiptr>( sizeof(uint16_t) * static_cast<size_t>(this->indexCountIB[i])),&arrayIndices[this->indexStartIB[i]], GL_STATIC_DRAW);
        }

        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        return true;
    }

    bool BUFFER_GL::updateDynamic(const VEC3* vertex,
                                  const VEC3* normal,
                                  const VEC2* uv,
                                  const int* vertexStartSubset,
                                  const int* vertexCountSubset)// update when dynamic
    {
        if (!vertex || !vertexStartSubset || !vertexCountSubset)
            return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        if (!backendBuffer) return false;
#if USE_NORMAL_MAPPING_3D
        normal_map::discardSource(this);
        backendBuffer->releaseNormalMap();
#endif
        if (this->initializedIndexBuffer)
        {
            if (!backendBuffer->vboVertNorTexIB[0])
                return false;
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[0]);
            glBufferSubData(GL_ARRAY_BUFFER, 0,
                            static_cast<GLsizeiptr>(sizeof(mbm::VEC3) * this->sizeOfArrayVertex),
                            vertex);
            if (normal && backendBuffer->vboVertNorTexIB[1] != 0)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[1]);
                glBufferSubData(GL_ARRAY_BUFFER, 0,
                                static_cast<GLsizeiptr>(sizeof(mbm::VEC3) * this->sizeOfArrayVertex),
                                normal);
            }
            if (uv && backendBuffer->vboVertNorTexIB[2] != 0)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[2]);
                glBufferSubData(GL_ARRAY_BUFFER, 0,
                                static_cast<GLsizeiptr>(sizeof(mbm::VEC2) * this->sizeOfArrayVertex),
                                uv);
            }
            GLBindBuffer(GL_ARRAY_BUFFER, 0);
            return true;
        }
        for (uint32_t i = 0; i < this->totalSubset; ++i)
        {
            const uint32_t vertexStart = vertexStartSubset[i];
            const uint32_t vertexCount = vertexCountSubset[i];
            if (vertexCount > this->sizeOfArrayVertex)
            {
                return false;
            }
            if ((vertexStart + vertexCount) > this->sizeOfArrayVertex)
            {
                return false;
            }
            const mbm::VEC3* pVertexStart = &vertex[vertexStart];
            const mbm::VEC3* pNormalStart = normal ? &normal[vertexStart] : nullptr;
            const mbm::VEC2* pUvStart     = uv ? &uv[vertexStart]         : nullptr;
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertexSubsetVB[i]);
            GLBufferData(GL_ARRAY_BUFFER, sizeof(mbm::VEC3) * vertexCount, pVertexStart, GL_DYNAMIC_DRAW);
            if (pNormalStart && backendBuffer->vboNormalSubsetVB[i] != 0)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboNormalSubsetVB[i]);
                GLBufferData(GL_ARRAY_BUFFER, sizeof(mbm::VEC3) * vertexCount, pNormalStart, GL_DYNAMIC_DRAW);
            }
            if (pUvStart && backendBuffer->vboTextureSubsetVB[i] != 0)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboTextureSubsetVB[i]);
                GLBufferData(GL_ARRAY_BUFFER, sizeof(mbm::VEC2) * vertexCount, pUvStart, GL_DYNAMIC_DRAW);
            }
        }
        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        return true;
    }

    bool BUFFER_GL::loadParticleBuffer()// type index buffer only, must be implemented by specific backend engine
    {
        release();
        const uint16_t arrayIndices[6] = { 0, 1, 2, 2, 1, 3 };
        constexpr GLsizeiptr sizeIndexBuffer = sizeof(arrayIndices);
        constexpr int indexStartSubset = 0;
        constexpr int indexCountSubset = sizeof(arrayIndices) / sizeof(uint16_t);
        constexpr uint32_t sizeOfArrayVertex = 0;

        this->totalSubset = 1;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->vboIndexSubsetIB = new uint32_t[this->totalSubset];

        this->initializeIndexBufferControl(this->totalSubset, sizeOfArrayVertex, &indexStartSubset, &indexCountSubset, nullptr);
        memset(backendBuffer->vboIndexSubsetIB, 0, sizeof(uint32_t) * static_cast<size_t>(totalSubset));
        GLGenBuffers(static_cast<GLsizei>(this->totalSubset), backendBuffer->vboIndexSubsetIB);
        if (!backendBuffer->vboIndexSubsetIB[0])
        {
            this->release();
            return false;
        }

        for (uint32_t i = 0; i < this->totalSubset; ++i)
        {
            GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[i]);
            GLBufferData(GL_ELEMENT_ARRAY_BUFFER, sizeIndexBuffer, arrayIndices, GL_STATIC_DRAW);
        }

        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        return true;
    }

    bool BASE_SHADER::addVar(const char *nameVar, const TYPE_VAR_SHADER typeVar, const float *defaultValue,
                       void* ptrShaderSpecific, const bool isPS) // Adiciona uma variavel para o shader indicando o nome da mesma
                                                         // no código e o tipo.
    {
        if (nameVar)
        {
            if (strlen(nameVar) >= 255)
            {
#if defined _DEBUG
                PRINT_IF_DEBUG("max size 255!");
#endif
                return false;
            }
            if (isThereVarIntoLsVars(nameVar))
            {
#if defined _DEBUG
                PRINT_IF_DEBUG("Variable [%s] already exist.", nameVar);
#endif
                return false;
            }
            const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(ptrShaderSpecific);
            auto var       = new VAR_SHADER(std::string(nameVar), typeVar, isPS);
            int32_t *handleVar = static_cast<int32_t*>(var->ptrHandleVar);
            *handleVar = GLGetUniformLocation(gles_shaderSpecific->programObject, nameVar);
            if (*handleVar == -1)
            {
#if defined _DEBUG
                PRINT_IF_DEBUG("wasn't found: '%s' into shader GLES! \"", nameVar);
#endif
                delete var;
                return false;
            }
            switch (typeVar)
            {
                case VAR_FLOAT:
                case VAR_INT: { var->current[0] = defaultValue[0];
                }
                break;
                case VAR_VECTOR2:
                {
                    for (uint32_t i = 0; i < 2; ++i)
                    {
                        var->current[i] = defaultValue[i];
                    }
                }
                break;
                case VAR_COLOR_RGB:
                case VAR_VECTOR:
                {
                    for (uint32_t i = 0; i < 3; ++i)
                    {
                        var->current[i] = defaultValue[i];
                    }
                }
                break;
                case VAR_COLOR_RGBA:
                {
                    for (uint32_t i = 0; i < 4; ++i)
                    {
                        var->current[i] = defaultValue[i];
                    }
                }
                break;
                default:
                {
                    delete var;
                    return false;
                }
            }
            lsVar.push_back(var);
            return true;
        }
        return false;
    }

    void BASE_SHADER::update(void* ptrShaderSpecific) const
    {
        const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(ptrShaderSpecific);
        if (gles_shaderSpecific->programObject == 0)
            return;
        GLUseProgram(gles_shaderSpecific->programObject);
        const std::vector<VAR_SHADER *>::size_type s = lsVar.size();
        for (std::vector<VAR_SHADER *>::size_type i = 0; i < s; ++i)
        {
            VAR_SHADER *var = lsVar[i];
            if (var)
            {
                const int32_t handleVar = *static_cast<int32_t*>(var->ptrHandleVar);
                switch (var->typeVar)
                {
                    // Uniform
                    case VAR_FLOAT: { GLUniform1f(handleVar, var->current[0]);
                    }
                    break;
                    case VAR_INT: { GLUniform1i(handleVar, var->getCurrentInt());
                    }
                    break;
                    case VAR_VECTOR2: { GLUniform2f(handleVar, var->current[0], var->current[1]);
                    }
                    break;
                    case VAR_COLOR_RGB:
                    case VAR_VECTOR: { GLUniform3f(handleVar, var->current[0], var->current[1], var->current[2]);
                    }
                    break;
                    case VAR_COLOR_RGBA:
                    {
                        GLUniform4f(handleVar, var->current[0], var->current[1], var->current[2], var->current[3]);
                    }
                    break;
                    default: {
                    }
                    break;
                }
            }
        }
    }

    GLES_PS_VS::GLES_PS_VS() noexcept
        : positionHandle(-1),
          texCoordHandle(-1),
          normalHandle(-1),
#if USE_NORMAL_MAPPING_3D
          tangentHandle(-1),
#endif
          boneIndicesHandle(-1),
          boneWeightsHandle(-1),
          mvpMatrixHandle(-1),
          mvMatrixHandle(-1),
          bonePaletteHandle(-1),
          skeletalLbsPaletteSize(0),
          skeletalMethod(SKELETAL_SHADER_METHOD::NONE),
          samplerHandle0(-1),
          samplerHandle1(-1),
          samplerHandle2(-1),
          samplerHandle3(-1),
          samplerHandle4(-1),
          samplerHandle5(-1),
          morphTextureBlendSamplerHandle(-1),
          morphTextureBlendWeightHandle(-1),
          morphVertexIdHandle(-1),
          morphTextureHandle(-1),
          morphTextureWidthHandle(-1),
          morphTextureHeightHandle(-1),
          morphRowsPerTargetHandle(-1),
          morphWeightsHandle(-1),
          morphTargetCount(0),
          morphActive(false),
          morphTextureBlendActive(false),
          programObject(0),
          isSharedProgram(false)
    {
	}

    GLES_PS_VS::~GLES_PS_VS()
    {
        release();
    }

    void GLES_PS_VS::release() noexcept
    {
        positionHandle  = -1;
        texCoordHandle  = -1;
        normalHandle    = -1;
#if USE_NORMAL_MAPPING_3D
        tangentHandle   = -1;
#endif
        boneIndicesHandle = -1;
        boneWeightsHandle = -1;
        mvpMatrixHandle = -1;
        mvMatrixHandle  = -1;
        bonePaletteHandle = -1;
        skeletalLbsPaletteSize = 0;
        skeletalMethod = SKELETAL_SHADER_METHOD::NONE;
        samplerHandle0  = -1;
        samplerHandle1  = -1;
        samplerHandle2  = -1;
        samplerHandle3  = -1;
        samplerHandle4  = -1;
        samplerHandle5  = -1;
        morphTextureBlendSamplerHandle = -1;
        morphTextureBlendWeightHandle = -1;
        morphVertexIdHandle = -1;
        morphTextureHandle = -1;
        morphTextureWidthHandle = -1;
        morphTextureHeightHandle = -1;
        morphRowsPerTargetHandle = -1;
        morphWeightsHandle = -1;
        morphTargetCount = 0;
        morphActive = false;
        morphTextureBlendActive = false;
        // A shared program is owned by SHADER's process-lifetime default-program cache (see
        // getDefaultProgramCache()), not by this instance -- deleting it here would leave every
        // other instance (and the cache itself) holding a dangling program id.
        if (programObject && !isSharedProgram)
        {
            GLDeleteProgram(programObject);
        }
        programObject   = 0;
        isSharedProgram = false;
    }

    SHADER::SHADER() :
        pShader(nullptr),
        vShader(nullptr)
    {
        setBackendShaderSpecific(new GLES_PS_VS());
    }

    SHADER::~SHADER()
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        // Deleting a void* pointer directly in C++ is undefined behavior and should be avoided. 
        delete static_cast<GLES_PS_VS*>(backendShaderSpecific);
        setBackendShaderSpecific(nullptr);
    }

    void SHADER::onRestore() // Libera o pShader da memória e pode ser carregado novamente
    {
        resetNormalMappingVariant();
        void *backendShaderSpecific = getBackendShaderSpecific();
        static_cast<GLES_PS_VS*>(backendShaderSpecific)->release();//TODO: check this: maybe only attribute 0 is enough
        this->pShader            = nullptr;
        this->vShader            = nullptr;
    }

    void SHADER::releaseShader()
    {
        resetNormalMappingVariant();
        void *backendShaderSpecific = getBackendShaderSpecific();
        static_cast<GLES_PS_VS*>(backendShaderSpecific)->release();
        this->pShader            = nullptr;
        this->vShader            = nullptr;
    }

    bool SHADER::isLoad() const noexcept
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        return static_cast<const GLES_PS_VS*>(backendShaderSpecific)->programObject != 0;
    }

    bool SHADER::compileBackend(mbm::BASE_SHADER *ptrPshader, mbm::BASE_SHADER *ptrVshader,
                               mbm::FVF_PROVIDE_BY_ENGINE fvf, const uint32_t skeletalLbsPaletteSize,
                               const SKELETAL_SHADER_METHOD skeletalMethod,
                               const uint32_t morphTargetCount,
                               const uint32_t morphTextureWidth,
                               const uint32_t morphTextureHeight,
                               const uint32_t morphRowsPerTarget,
                               const bool morphHasNormals,
                               const bool morphTextureBlend)
    {
        if (fvf == FVF_PROVIDE_BY_ENGINE::FVF_NONE)
            return false;
        this->pShader             = ptrPshader;
        this->vShader            = ptrVshader;
        const bool useMorph = morphTargetCount > 0 && morphTextureWidth > 0 &&
            morphTextureHeight > 0 && morphRowsPerTarget > 0;
        if (useMorph && ptrVshader != nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "morph GLES2 morph does not support a custom vertex shader");
            return false;
        }
        if (skeletalLbsPaletteSize > 0 && ptrVshader != nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "canonical GLES2 skinning does not yet support a custom vertex shader");
            return false;
        }
        const bool hasNormal = (fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR || fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV);
        const bool hasUV = (fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_UV || fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV);
        if (morphTextureBlend && (!hasUV || ptrPshader || ptrVshader))
            return false;
        const bool useReservedLightScaffolding = this->shouldCompileReservedLightDefault() ||
            (ptrVshader == nullptr && ptrPshader && ptrPshader->fileName == "lit textured.ps");
        const bool useMorphNormals = useMorph && morphHasNormals && hasNormal &&
            useReservedLightScaffolding;
        const bool canUsePointLight2D = useReservedLightScaffolding && (this->vShader == nullptr);

        void *backendShaderSpecific = getBackendShaderSpecific();
        GLES_PS_VS *gles_shaderSpecific = static_cast<GLES_PS_VS *>(backendShaderSpecific);
        gles_shaderSpecific->skeletalLbsPaletteSize = skeletalLbsPaletteSize;
        gles_shaderSpecific->skeletalMethod = skeletalLbsPaletteSize > 0
            ? skeletalMethod : SKELETAL_SHADER_METHOD::NONE;
        gles_shaderSpecific->morphTargetCount = useMorph ? morphTargetCount : 0;
        gles_shaderSpecific->morphActive = useMorph;
        gles_shaderSpecific->morphTextureBlendActive = morphTextureBlend;

        // Fast path: an earlier instance already compiled+linked this exact (fvf,
        // useReservedLightScaffolding, canUsePointLight2D) combination -- every placement of the
        // same mesh type after the first hits this branch, skipping GLSL source generation and the
        // real glCompileShader/glCreateProgram/glLinkProgram calls entirely (see comment on
        // getDefaultProgramCache() for why this matters on Windows specifically).
        if (this->usesPureDefaultShaderPair() && !useMorph && !morphTextureBlend)
        {
            const uint64_t key = makeDefaultProgramCacheKey(
                fvf, useReservedLightScaffolding, canUsePointLight2D, skeletalLbsPaletteSize,
                gles_shaderSpecific->skeletalMethod, usesNormalMappingVariant());
            auto &cache = getDefaultProgramCache();
            const auto found = cache.find(key);
            if (found != cache.end())
            {
                const DefaultProgramCacheEntry &entry = found->second;
                gles_shaderSpecific->programObject   = entry.programObject;
                gles_shaderSpecific->positionHandle  = entry.positionHandle;
                gles_shaderSpecific->texCoordHandle  = entry.texCoordHandle;
                gles_shaderSpecific->normalHandle    = entry.normalHandle;
#if USE_NORMAL_MAPPING_3D
                gles_shaderSpecific->tangentHandle = entry.tangentHandle;
#endif
                gles_shaderSpecific->boneIndicesHandle = entry.boneIndicesHandle;
                gles_shaderSpecific->boneWeightsHandle = entry.boneWeightsHandle;
                gles_shaderSpecific->mvpMatrixHandle = entry.mvpMatrixHandle;
                gles_shaderSpecific->mvMatrixHandle  = entry.mvMatrixHandle;
                gles_shaderSpecific->bonePaletteHandle = entry.bonePaletteHandle;
                gles_shaderSpecific->skeletalLbsPaletteSize = entry.skeletalLbsPaletteSize;
                gles_shaderSpecific->skeletalMethod = entry.skeletalMethod;
                gles_shaderSpecific->samplerHandle0  = entry.samplerHandle0;
                gles_shaderSpecific->samplerHandle1  = entry.samplerHandle1;
                gles_shaderSpecific->samplerHandle2  = entry.samplerHandle2;
                gles_shaderSpecific->samplerHandle3  = entry.samplerHandle3;
                gles_shaderSpecific->samplerHandle4  = entry.samplerHandle4;
                gles_shaderSpecific->samplerHandle5  = entry.samplerHandle5;
                gles_shaderSpecific->isSharedProgram = true;
                return true;
            }
        }

        const std::string supportedMaxLights = std::to_string(DEFAULT_SUPPORTED_MAX_LIGHTS);
        const char *textureDiffuseName =
            getTextureRoleShaderName(TEXTURE_ROLE_DIFFUSE, SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);
        const char *textureNormalName =
            getTextureRoleShaderName(TEXTURE_ROLE_NORMAL, SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);

        std::string defaultCodePs;
        if (hasUV)
        {
            defaultCodePs = "precision mediump float;"
                "varying vec2 vTexCoord;"
                "uniform sampler2D ";
            defaultCodePs += textureDiffuseName;
            defaultCodePs += ";";
            if (useReservedLightScaffolding == false)
            {
                if (morphTextureBlend)
                {
                    defaultCodePs += "uniform sampler2D MorphTextureTarget;uniform float MorphTextureBlendWeight;"
                        "void main() { vec4 sourceColor=texture2D(";
                    defaultCodePs += textureDiffuseName;
                    defaultCodePs += ",vTexCoord);vec4 targetColor=texture2D(MorphTextureTarget,vTexCoord);"
                        "gl_FragColor=mix(sourceColor,targetColor,clamp(MorphTextureBlendWeight,0.0,1.0)); }";
                }
                else
                {
                    defaultCodePs += "void main() { gl_FragColor = texture2D(";
                    defaultCodePs += textureDiffuseName;
                    defaultCodePs += ", vTexCoord); }";
                }
            }
            else
            {
                if (morphTextureBlend)
                    defaultCodePs += "uniform sampler2D MorphTextureTarget;uniform float MorphTextureBlendWeight;";
                defaultCodePs += "uniform int LightEnabled;"
                    "uniform vec4 AmbientColor;"
                    "uniform vec3 LightDirectionView;"
                    "uniform vec4 MaterialSpecular;"
                    "uniform vec4 MaterialDiffuse;"
                    "uniform vec4 MaterialAmbient;"
                    "uniform vec4 MaterialEmissive;"
                    "uniform float MaterialPower;";
                if (canUsePointLight2D == false)
                {
                    defaultCodePs += "uniform vec4 LightColor;";
                }
                if (canUsePointLight2D)
                {
                    defaultCodePs += "varying vec3 vPositionView;"
                        "uniform sampler2D ";
                    defaultCodePs += textureNormalName;
                    defaultCodePs += ";"
                        "uniform int LightMode;"
                        "uniform int HasNormalMap;"
                        "uniform vec3 LightPositionView[";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "];"
                        "uniform float LightRadius[";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "];"
                        "uniform vec4 LightColor[";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "];"
                        "uniform int LightCount;";
                    if (hasNormal)
                        defaultCodePs += "uniform vec4 DirectionalColor;";
                }
                if (hasNormal)
                    defaultCodePs += "varying vec3 vNormalView;";
                defaultCodePs += "void main() {"
                    " vec4 texColor = texture2D(";
                defaultCodePs += textureDiffuseName;
                defaultCodePs += ", vTexCoord);";
                if (morphTextureBlend)
                    defaultCodePs += " texColor = mix(texColor,texture2D(MorphTextureTarget,vTexCoord),clamp(MorphTextureBlendWeight,0.0,1.0));";
                defaultCodePs +=
                    " if (LightEnabled == 0) { gl_FragColor = texColor; return; }"
                    " vec3 base = texColor.rgb * MaterialDiffuse.rgb;"
                    " vec3 light = AmbientColor.rgb * MaterialAmbient.rgb;"
                    " vec3 specular = vec3(0.0);";
                if (canUsePointLight2D == false)
                {
                    if (hasNormal)
                    {
                        defaultCodePs += " vec3 normalView = normalize(vNormalView);"
                            " vec3 viewDir = normalize(-vPositionView);"
                            " vec3 lightTravel = normalize(LightDirectionView);"
                            " float diffuse = max(dot(normalView, -lightTravel), 0.0);"
                            " light += LightColor[0].rgb * diffuse;"
                            " if (diffuse > 0.0 && MaterialPower > 0.0) {"
                            "  vec3 lightDir = normalize(-lightTravel);"
                            "  vec3 halfDir = normalize(lightDir + viewDir);"
                            "  float spec = pow(max(dot(normalView, halfDir), 0.0), MaterialPower);"
                            "  specular += LightColor[0].rgb * MaterialSpecular.rgb * spec;"
                            " }";
                    }
                    defaultCodePs += " vec3 litColor = clamp((base * clamp(light, 0.0, 1.0)) + MaterialEmissive.rgb + specular, 0.0, 1.0);"
                        " gl_FragColor = vec4(litColor, texColor.a * MaterialDiffuse.a);"
                        "}";
                }
                else if (hasNormal)
                {
                    // LightMode == 1 (3D): directional (DirectionalColor, independent of the point-light
                    // array below so the two don't clobber each other) combined with any selected point
                    // lights, in one pass. LightMode == 2 (2D) falls through to the pre-existing,
                    // untouched point-only block below via the dangling "else".
                    defaultCodePs += " if (LightMode == 0) { gl_FragColor = texColor; return; }"
                        " if (LightMode == 1) {"
                        "  vec3 normalView = normalize(vNormalView);"
                        "  vec3 viewDir = normalize(-vPositionView);"
                        "  vec3 lightTravel = normalize(LightDirectionView);"
                        "  float diffuse = max(dot(normalView, -lightTravel), 0.0);"
                        "  light += DirectionalColor.rgb * diffuse;"
                        "  if (diffuse > 0.0 && MaterialPower > 0.0) {"
                        "   vec3 lightDir = normalize(-lightTravel);"
                        "   vec3 halfDir = normalize(lightDir + viewDir);"
                        "   float spec = pow(max(dot(normalView, halfDir), 0.0), MaterialPower);"
                        "   specular += DirectionalColor.rgb * MaterialSpecular.rgb * spec;"
                        "  }"
                        "  for (int i = 0; i < ";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "; ++i) {"
                        "   if (i >= LightCount) break;"
                        "   vec3 toLight = LightPositionView[i] - vPositionView;"
                        "   float dist = length(toLight);"
                        "   if (LightRadius[i] > 0.0001) {"
                        "    vec3 pLightDir = toLight / max(dist, 0.0001);"
                        "    float pDiffuse = max(dot(normalView, pLightDir), 0.0);"
                        "    float attenuation = 1.0 - clamp(dist / LightRadius[i], 0.0, 1.0);"
                        "    attenuation *= attenuation;"
                        "    light += LightColor[i].rgb * pDiffuse * attenuation;"
                        "    if (pDiffuse > 0.0 && MaterialPower > 0.0) {"
                        "     vec3 pHalfDir = normalize(pLightDir + viewDir);"
                        "     float pSpec = pow(max(dot(normalView, pHalfDir), 0.0), MaterialPower);"
                        "     specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;"
                        "    }"
                        "   }"
                        "  }"
                        " } else ";
                }
                else
                {
                    defaultCodePs += " if (LightMode == 0) { gl_FragColor = texColor; return; }"
                        " if (LightMode == 2) ";
                }
                if (canUsePointLight2D)
                {
                    defaultCodePs += "{"
                        "  vec3 normalView = vec3(0.0, 0.0, 1.0);"
                        "  if (HasNormalMap != 0) normalView = normalize((texture2D(";
                    defaultCodePs += textureNormalName;
                    defaultCodePs += ", vTexCoord).xyz * 2.0) - 1.0);"
                        "  for (int i = 0; i < ";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "; ++i) {"
                        "   if (i >= LightCount) break;"
                        "   vec3 toLight = LightPositionView[i] - vPositionView;"
                        "   float dist = length(toLight);"
                        "   if (LightRadius[i] > 0.0001) {"
                        "    vec3 lightDir = toLight / max(dist, 0.0001);"
                        "    float diffuse = HasNormalMap != 0 ? max(dot(normalView, lightDir), 0.0) : 1.0;"
                        "    float attenuation = 1.0 - clamp(dist / LightRadius[i], 0.0, 1.0);"
                        "    attenuation *= attenuation;"
                        "    light += LightColor[i].rgb * diffuse * attenuation;"
                        "    if (diffuse > 0.0 && MaterialPower > 0.0) {"
                        "     vec3 viewDir = normalize(-vPositionView);"
                        "     vec3 halfDir = normalize(lightDir + viewDir);"
                        "     float spec = pow(max(dot(normalView, halfDir), 0.0), MaterialPower);"
                        "     specular += LightColor[i].rgb * MaterialSpecular.rgb * spec * attenuation;"
                        "    }"
                        "   }"
                        "  }"
                        " }"
                        " vec3 litColor = clamp((base * clamp(light, 0.0, 1.0)) + MaterialEmissive.rgb + specular, 0.0, 1.0);"
                        " gl_FragColor = vec4(litColor, texColor.a * MaterialDiffuse.a);"
                        "}";
                }
            }
        }
        else
        {
            defaultCodePs = "precision mediump float;";
            if (hasNormal && useReservedLightScaffolding)
            {
                defaultCodePs += "varying vec3 vNormalView;"
                    "uniform int LightEnabled;"
                    "uniform int LightMode;"
                    "uniform vec4 AmbientColor;"
                    "uniform vec3 LightDirectionView;"
                    "uniform vec4 DirectionalColor;"
                    "uniform vec3 LightPositionView[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "uniform float LightRadius[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "uniform vec4 LightColor[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "uniform int LightCount;"
                    "uniform vec4 MaterialSpecular;"
                    "uniform vec4 MaterialDiffuse;"
                    "uniform vec4 MaterialAmbient;"
                    "uniform vec4 MaterialEmissive;"
                    "uniform float MaterialPower;"
                    "varying vec3 vPositionView;"
                    "void main() {"
                    " vec4 baseColor = vec4(1.0, 1.0, 1.0, 1.0);"
                    " if (LightEnabled == 0 || LightMode == 0) { gl_FragColor = baseColor; return; }"
                    " vec3 normalView = normalize(vNormalView);"
                    " vec3 viewDir = normalize(-vPositionView);"
                    " vec3 lightTravel = normalize(LightDirectionView);"
                    " float diffuse = max(dot(normalView, -lightTravel), 0.0);"
                    " vec3 base = MaterialDiffuse.rgb;"
                    " vec3 light = (AmbientColor.rgb * MaterialAmbient.rgb) + (DirectionalColor.rgb * diffuse);"
                    " vec3 specular = vec3(0.0);"
                    " if (diffuse > 0.0 && MaterialPower > 0.0) {"
                    "  vec3 lightDir = normalize(-lightTravel);"
                    "  vec3 halfDir = normalize(lightDir + viewDir);"
                    "  float spec = pow(max(dot(normalView, halfDir), 0.0), MaterialPower);"
                    "  specular = DirectionalColor.rgb * MaterialSpecular.rgb * spec;"
                    " }"
                    " for (int i = 0; i < ";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "; ++i) {"
                    "  if (i >= LightCount) break;"
                    "  vec3 toLight = LightPositionView[i] - vPositionView;"
                    "  float dist = length(toLight);"
                    "  if (LightRadius[i] > 0.0001) {"
                    "   vec3 pLightDir = toLight / max(dist, 0.0001);"
                    "   float pDiffuse = max(dot(normalView, pLightDir), 0.0);"
                    "   float attenuation = 1.0 - clamp(dist / LightRadius[i], 0.0, 1.0);"
                    "   attenuation *= attenuation;"
                    "   light += LightColor[i].rgb * pDiffuse * attenuation;"
                    "   if (pDiffuse > 0.0 && MaterialPower > 0.0) {"
                    "    vec3 pHalfDir = normalize(pLightDir + viewDir);"
                    "    float pSpec = pow(max(dot(normalView, pHalfDir), 0.0), MaterialPower);"
                    "    specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;"
                    "   }"
                    "  }"
                    " }"
                    " vec3 litColor = clamp((base * clamp(light, 0.0, 1.0)) + MaterialEmissive.rgb + specular, 0.0, 1.0);"
                    " gl_FragColor = vec4(litColor, MaterialDiffuse.a);"
                    "}";
            }
            else
            {
                defaultCodePs += "void main() { gl_FragColor = vec4(1.0, 1.0, 1.0, 1.0); }";
            }
        }

#if USE_NORMAL_MAPPING_3D
        if (usesNormalMappingVariant() && hasNormal && hasUV && canUsePointLight2D)
        {
            const std::string from = "normalize(vNormalView)";
            size_t at = 0;
            while ((at = defaultCodePs.find(from, at)) != std::string::npos)
            { defaultCodePs.replace(at, from.size(), "mbmMappedNormal()"); at += 17; }
            defaultCodePs.insert(defaultCodePs.find("void main"), normal_map::fragmentGles());
        }
#endif
        std::string defaultCodeVs = "attribute vec4 aPosition;";
        if (hasNormal) defaultCodeVs += " attribute vec3 aNormal;";
        if (hasUV) defaultCodeVs += " attribute vec2 aTextCoord;";
        if (useMorph)
            skeletal::appendGlesMorphFunctions(defaultCodeVs, morphTargetCount,
                                                     morphTextureWidth, morphTextureHeight,
                                                     morphRowsPerTarget,
                                                     useMorphNormals);
        if (skeletalLbsPaletteSize > 0)
        {
            defaultCodeVs += " attribute vec4 aBoneIndices; attribute vec4 aBoneWeights;";
            skeletal::appendGlesSkeletalFunctions(defaultCodeVs, skeletalLbsPaletteSize, skeletalMethod);
        }
        defaultCodeVs += " uniform mat4 mvpMatrix;";
        if ((hasNormal && useReservedLightScaffolding) || (hasUV && useReservedLightScaffolding)) defaultCodeVs += " uniform mat4 mvMatrix;";
        if (hasNormal && useReservedLightScaffolding) defaultCodeVs += " varying vec3 vNormalView;";
        if (hasUV) defaultCodeVs += " varying vec2 vTexCoord;";
        if (useReservedLightScaffolding && (hasNormal || hasUV)) defaultCodeVs += " varying vec3 vPositionView;";
#if USE_NORMAL_MAPPING_3D
        if (usesNormalMappingVariant() && hasNormal && hasUV && useReservedLightScaffolding)
            defaultCodeVs += " attribute vec4 aTangent; varying vec4 vTangentView;";
#endif
        defaultCodeVs += " void main() {";
        if (useMorph)
        {
            defaultCodeVs += " vec4 morphPosition=aPosition;";
            if (useMorphNormals)
                defaultCodeVs += " vec3 morphNormal=aNormal;";
            defaultCodeVs += " applyMorph(morphPosition";
            if (useMorphNormals)
                defaultCodeVs += ",morphNormal";
            defaultCodeVs += ");";
        }
        if (skeletalLbsPaletteSize > 0)
        {
            skeletal::appendGlesSkeletalDeformation(defaultCodeVs, skeletalMethod,
                                                     hasNormal && useReservedLightScaffolding, useMorph);
        }
        else
            defaultCodeVs += useMorph ? " vec4 skinnedPosition = morphPosition;" :
                " vec4 skinnedPosition = aPosition;";
        defaultCodeVs += " gl_Position = mvpMatrix * skinnedPosition;";
        if (hasNormal && useReservedLightScaffolding)
            defaultCodeVs += skeletalLbsPaletteSize > 0
                ? " vNormalView = (mvMatrix * vec4(skinnedNormal, 0.0)).xyz;"
                : (useMorph ? " vNormalView = (mvMatrix * vec4(morphNormal, 0.0)).xyz;"
                                   : " vNormalView = (mvMatrix * vec4(aNormal, 0.0)).xyz;");
#if USE_NORMAL_MAPPING_3D
        if (usesNormalMappingVariant() && hasNormal && hasUV && useReservedLightScaffolding)
        {
            if (skeletalLbsPaletteSize > 0)
                defaultCodeVs += "vTangentView = vec4(0.0);";
            else
                defaultCodeVs += R"GLSL(
                    mat3 m = mat3(mvMatrix);
                    vec3 c0 = cross(m[1],m[2]), c1 = cross(m[2],m[0]), c2 = cross(m[0],m[1]);
                    float det = dot(m[0],c0);
                    vTangentView = vec4(m * aTangent.xyz, aTangent.w * sign(det));
                    vNormalView = abs(det) > 0.00000001
                        ? (mat3(c0,c1,c2) * aNormal) / det : aNormal;
                )GLSL";
        }
#endif
#if USE_NORMAL_MAPPING_3D
        if (!usesNormalMappingVariant() && hasNormal && hasUV && useReservedLightScaffolding && skeletalLbsPaletteSize == 0)
        {
            if (useMorph && useMorphNormals)
                defaultCodeVs += R"GLSL(
                    mat3 m = mat3(mvMatrix);
                    vec3 c0 = cross(m[1],m[2]), c1 = cross(m[2],m[0]), c2 = cross(m[0],m[1]);
                    float det = dot(m[0],c0);
                    vNormalView = abs(det) > 0.00000001 ? (mat3(c0,c1,c2) * morphNormal) / det : morphNormal;
                )GLSL";
            else
                defaultCodeVs += R"GLSL(
                    mat3 m = mat3(mvMatrix);
                    vec3 c0 = cross(m[1],m[2]), c1 = cross(m[2],m[0]), c2 = cross(m[0],m[1]);
                    float det = dot(m[0],c0);
                    vNormalView = abs(det) > 0.00000001 ? (mat3(c0,c1,c2) * aNormal) / det : aNormal;
                )GLSL";
        }
#endif
        if (useReservedLightScaffolding && (hasNormal || hasUV)) defaultCodeVs += " vPositionView = (mvMatrix * skinnedPosition).xyz;";
        if (hasUV) defaultCodeVs += " vTexCoord = aTextCoord;";
        defaultCodeVs += " }";
        if (gles_shaderSpecific->programObject)
        {
            PRINT_IF_DEBUG("programObject already has a value [%d]", gles_shaderSpecific->programObject);
            return true;
        }
        std::string effectivePixelCode = this->pShader ? this->pShader->getCode() : defaultCodePs;
#if USE_NORMAL_MAPPING_3D
        if (this->pShader && this->pShader->fileName == "lit textured.ps" && (this->vShader || !usesNormalMappingVariant()))
        {
            // The legacy custom-VS contract does not include the new tangent varying.
            const std::string helper = normal_map::fragmentGles();
            const auto at = effectivePixelCode.find(helper);
            if (at != std::string::npos) effectivePixelCode.erase(at,helper.size());
            const auto call = effectivePixelCode.find("mbmMappedNormal()");
            if (call != std::string::npos) effectivePixelCode.replace(call,std::string("mbmMappedNormal()").size(),"normalize(vNormalView)");
        }
#endif
        if (this->pShader == nullptr && this->vShader == nullptr)
        {
            if (!loadShaderProgram(this->pShader, this->vShader, backendShaderSpecific, defaultCodeVs.c_str(), defaultCodePs.c_str()))
                return false;
        }
        else if (this->pShader == nullptr && this->vShader)
        {
            if (!loadShaderProgram(this->pShader, this->vShader, backendShaderSpecific, this->vShader->getCode(), defaultCodePs.c_str()))
                return false;
        }
        else if (this->pShader && this->vShader == nullptr)
        {
            if (!loadShaderProgram(this->pShader, this->vShader, backendShaderSpecific, defaultCodeVs.c_str(), effectivePixelCode.c_str()))
                return false;
        }
        else if (this->pShader && this->vShader)
        {
            if (!loadShaderProgram(this->pShader, this->vShader, backendShaderSpecific, this->vShader->getCode(), effectivePixelCode.c_str()))
                return false;
        }

        // In OpenGL, a uniform location of - 1 means "not found", 
        // but a handle of 0 suggests GLGetUniformLocation() isn't finding the uniform in your shader.

        const std::string vertexShaderCode(this->vShader ? this->vShader->getCode() : defaultCodeVs);
        const std::string pixelShaderCode(effectivePixelCode);
        const std::string bothShaderCode(pixelShaderCode + vertexShaderCode);
#if USE_NORMAL_MAPPING_3D
        gles_shaderSpecific->tangentHandle = glGetAttribLocation(gles_shaderSpecific->programObject, "aTangent");
#endif
        const SHADER_TEXTURE_NAMING textureNaming =
            detectShaderTextureNamingProfile(bothShaderCode.c_str());

        if (bothShaderCode.find("aPosition") != std::string::npos)
        {
            gles_shaderSpecific->positionHandle = GLGetAttribLocation(gles_shaderSpecific->programObject, "aPosition");
        }
        if (bothShaderCode.find("mvpMatrix") != std::string::npos)
        {
            gles_shaderSpecific->mvpMatrixHandle = GLGetUniformLocationOptional(gles_shaderSpecific->programObject, "mvpMatrix");
        }
        if (bothShaderCode.find("mvMatrix") != std::string::npos)
        {
            gles_shaderSpecific->mvMatrixHandle = GLGetUniformLocationOptional(gles_shaderSpecific->programObject, "mvMatrix");
        }
        if (vertexShaderCode.find("aNormal") != std::string::npos)
        {   // Attributes are vertex-only; use Optional - aNormal can be inactive if linker optimizes out unused varying
            gles_shaderSpecific->normalHandle = GLGetAttribLocationOptional(gles_shaderSpecific->programObject, "aNormal");
        }
        else
        {
            gles_shaderSpecific->normalHandle = -1;
        }
        if (bothShaderCode.find("aTextCoord") != std::string::npos)
        {
            gles_shaderSpecific->texCoordHandle = GLGetAttribLocation(gles_shaderSpecific->programObject, "aTextCoord");
        }
        else
        {
            gles_shaderSpecific->texCoordHandle = -1;
        }
        if (vertexShaderCode.find("aBoneIndices") != std::string::npos)
        {
            gles_shaderSpecific->boneIndicesHandle =
                GLGetAttribLocation(gles_shaderSpecific->programObject, "aBoneIndices");
            gles_shaderSpecific->boneWeightsHandle =
                GLGetAttribLocation(gles_shaderSpecific->programObject, "aBoneWeights");
            gles_shaderSpecific->bonePaletteHandle =
                GLGetUniformLocation(gles_shaderSpecific->programObject, "bonePalette[0]");
        }
        if (useMorph)
        {
            gles_shaderSpecific->morphVertexIdHandle =
                GLGetAttribLocation(gles_shaderSpecific->programObject, "aMorphVertexId");
            gles_shaderSpecific->morphTextureHandle =
                GLGetUniformLocation(gles_shaderSpecific->programObject, "morphTexture");
            gles_shaderSpecific->morphWeightsHandle =
                GLGetUniformLocation(gles_shaderSpecific->programObject, "morphWeights[0]");
            gles_shaderSpecific->morphActive =
                gles_shaderSpecific->morphVertexIdHandle >= 0 &&
                gles_shaderSpecific->morphTextureHandle >= 0 &&
                gles_shaderSpecific->morphWeightsHandle >= 0;
        }
        if (morphTextureBlend)
        {
            gles_shaderSpecific->morphTextureBlendSamplerHandle =
                GLGetUniformLocation(gles_shaderSpecific->programObject, "MorphTextureTarget");
            gles_shaderSpecific->morphTextureBlendWeightHandle =
                GLGetUniformLocation(gles_shaderSpecific->programObject, "MorphTextureBlendWeight");
            if (gles_shaderSpecific->morphTextureBlendSamplerHandle < 0 ||
                gles_shaderSpecific->morphTextureBlendWeightHandle < 0)
                return false;
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_DIFFUSE, textureNaming))
        {
            gles_shaderSpecific->samplerHandle0 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_DIFFUSE, textureNaming));
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_ANIMATION_EFFECT, textureNaming))
        {
            gles_shaderSpecific->samplerHandle1 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_ANIMATION_EFFECT, textureNaming));
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_NORMAL, textureNaming))
        {
            gles_shaderSpecific->samplerHandle2 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_NORMAL, textureNaming));
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_SPECULAR, textureNaming))
        {
            gles_shaderSpecific->samplerHandle3 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_SPECULAR, textureNaming));
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_EMISSIVE, textureNaming))
        {
            gles_shaderSpecific->samplerHandle4 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_EMISSIVE, textureNaming));
        }
        if (shaderCodeDeclaresTextureRole(bothShaderCode.c_str(), TEXTURE_ROLE_MASK, textureNaming))
        {
            gles_shaderSpecific->samplerHandle5 = GLGetUniformLocation(
                gles_shaderSpecific->programObject,
                getTextureRoleShaderName(TEXTURE_ROLE_MASK, textureNaming));
        }

        if (this->usesPureDefaultShaderPair() && !useMorph && !morphTextureBlend)
        {
            DefaultProgramCacheEntry entry;
            entry.programObject   = gles_shaderSpecific->programObject;
            entry.positionHandle  = gles_shaderSpecific->positionHandle;
            entry.texCoordHandle  = gles_shaderSpecific->texCoordHandle;
            entry.normalHandle    = gles_shaderSpecific->normalHandle;
#if USE_NORMAL_MAPPING_3D
            entry.tangentHandle = gles_shaderSpecific->tangentHandle;
#endif
            entry.boneIndicesHandle = gles_shaderSpecific->boneIndicesHandle;
            entry.boneWeightsHandle = gles_shaderSpecific->boneWeightsHandle;
            entry.mvpMatrixHandle = gles_shaderSpecific->mvpMatrixHandle;
            entry.mvMatrixHandle  = gles_shaderSpecific->mvMatrixHandle;
            entry.bonePaletteHandle = gles_shaderSpecific->bonePaletteHandle;
            entry.skeletalLbsPaletteSize = gles_shaderSpecific->skeletalLbsPaletteSize;
            entry.skeletalMethod = gles_shaderSpecific->skeletalMethod;
            entry.samplerHandle0  = gles_shaderSpecific->samplerHandle0;
            entry.samplerHandle1  = gles_shaderSpecific->samplerHandle1;
            entry.samplerHandle2  = gles_shaderSpecific->samplerHandle2;
            entry.samplerHandle3  = gles_shaderSpecific->samplerHandle3;
            entry.samplerHandle4  = gles_shaderSpecific->samplerHandle4;
            entry.samplerHandle5  = gles_shaderSpecific->samplerHandle5;
            const uint64_t key = makeDefaultProgramCacheKey(
                fvf, useReservedLightScaffolding, canUsePointLight2D, skeletalLbsPaletteSize,
                gles_shaderSpecific->skeletalMethod, usesNormalMappingVariant());
            getDefaultProgramCache()[key] = entry;
            // Ownership of programObject now belongs to the cache for the rest of the process
            // lifetime -- this instance (the one that happened to trigger the compile) must not
            // delete it on destruction/onRestore/releaseShader, or every other instance sharing
            // this program (including future placements) would be left with a dangling id.
            gles_shaderSpecific->isSharedProgram = true;
        }

        return true;
    }


#if USE_NORMAL_MAPPING_3D
    bool normal_map::uploadBackend(BUFFER_GL *buffer, const VEC3 *positions, const VEC3 *normals,
                                      const VEC2 *uv, const PREPARED &prepared)
    {
        if (prepared.batches.empty()) return true;
        auto *backend = buffer->getBackendBuffer();
        if (!backend || !positions || !normals || !uv) return false;
        BUFFER_SPECIFIC pending;
        pending.normalMapSubsets.resize(buffer->totalSubset);
        for (const auto &source : prepared.batches)
        {
            std::vector<float> vertices;
            vertices.reserve(source.sourceVertices.size()*12);
            for (size_t i=0; i<source.sourceVertices.size(); ++i)
            {
                const auto index = source.sourceVertices[i];
                const auto &p = positions[index]; const auto &n = normals[index]; const auto &t = source.tangents[i];
                vertices.insert(vertices.end(), {p.x,p.y,p.z,n.x,n.y,n.z,uv[index].x,uv[index].y,t.x,t.y,t.z,t.sign});
            }
            auto &batch = pending.normalMapSubsets[source.subset].batches.emplace_back();
            // Keep errors until the transaction check below. Debug GL* wrappers
            // drain glGetError and could otherwise publish a failed upload.
            glGenBuffers(2,batch.buffers);
            glBindBuffer(GL_ARRAY_BUFFER,batch.buffers[0]);
            glBufferData(GL_ARRAY_BUFFER, vertices.size()*sizeof(float),vertices.data(),GL_STATIC_DRAW);
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,batch.buffers[1]);
            glBufferData(GL_ELEMENT_ARRAY_BUFFER,source.indices.size()*sizeof(uint16_t),source.indices.data(),GL_STATIC_DRAW);
            batch.indexCount = static_cast<uint32_t>(source.indices.size());
            if (!batch.buffers[0] || !batch.buffers[1] || glGetError() != GL_NO_ERROR) return false;
        }
        glBindBuffer(GL_ARRAY_BUFFER,0); glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,0);
        backend->releaseNormalMap();
        backend->normalMapSubsets.swap(pending.normalMapSubsets);
        return true;
    }

    void normal_map::setBackendSettings(BUFFER_GL *buffer, uint32_t subset, int greenSign, float strength)
    {
        auto *backend = buffer ? buffer->getBackendBuffer() : nullptr;
        if (!backend || subset >= backend->normalMapSubsets.size()) return;
        backend->normalMapSubsets[subset].greenSign = greenSign;
        backend->normalMapSubsets[subset].strength = strength;
    }

    static bool drawNormalMappedSubset(const GLES_PS_VS *shader, const BUFFER_GL *buffer, uint32_t subset)
    {
        if (shader->tangentHandle == -1) return false;
        const GLint active = GLGetUniformLocationOptional(shader->programObject,"HasTangentBasis");
        if (active != -1) { GLUniform1i(active,0); }
        const auto *backend = buffer->getBackendBuffer();
        LIGHT_TARGET target = LIGHT_TARGET_3D;
        DEVICE::getInstance()->getLightTargetForCurrentRender(target);
        if (active == -1 || shader->tangentHandle == -1 || shader->skeletalLbsPaletteSize != 0 ||
            target != LIGHT_TARGET_3D || !buffer->getTextureByStage(2,subset) ||
            subset >= backend->normalMapSubsets.size()) return false;
        const auto &data = backend->normalMapSubsets[subset];
        if (data.batches.empty() || data.strength == 0) return false;
        GLUniform1i(active,1);
        const GLint settings = GLGetUniformLocationOptional(shader->programObject,"NormalMapSettings");
        // Encode a proportional vector with components <= 1, avoiding mediump overflow
        // for any finite accepted strength before fragment normalization.
        const float xyScale = data.strength > 1.0f ? 1.0f : data.strength;
        const float zScale = data.strength > 1.0f ? 1.0f/data.strength : 1.0f;
        glUniform3f(settings,static_cast<float>(data.greenSign),xyScale,zScale);
        for (const auto &batch : data.batches)
        {
            GLBindBuffer(GL_ARRAY_BUFFER,batch.buffers[0]);
            const GLint attributes[] = {shader->positionHandle,shader->normalHandle,shader->texCoordHandle,shader->tangentHandle};
            const int sizes[] = {3,3,2,4}; const size_t offsets[] = {0,3,6,8};
            for (int i=0;i<4;++i)
            {
                if (attributes[i] < 0) continue;
                GLEnableVertexAttribArray(attributes[i]);
                GLVertexAttribPointer(attributes[i],sizes[i],GL_FLOAT,GL_FALSE,12*sizeof(float),
                                      reinterpret_cast<const void *>(offsets[i]*sizeof(float)));
            }
            GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER,batch.buffers[1]);
            GLDrawElements(GL_TRIANGLES,batch.indexCount,GL_UNSIGNED_SHORT,nullptr);
        }
        glDisableVertexAttribArray(shader->tangentHandle);
        return true;
    }

#endif
    bool SHADER::hasNormalMappingInterface() const noexcept
    {
#if USE_NORMAL_MAPPING_3D
        const auto *shader = static_cast<const GLES_PS_VS *>(getBackendShaderSpecific());
        return shader && shader->tangentHandle != -1;
#else
        return false;
#endif
    }

    bool SHADER::renderBackend(const BUFFER_GL *pBufferId, const RENDERIZABLE *renderizableOwner,
                        const int32_t subsetIndex, const float *skeletalPaletteRows,
                        const uint32_t skeletalPaletteFloatCount,
                        const float *morphWeights, const uint32_t morphWeightCount,
                        const float morphTextureBlendWeight) const
    {
#if !defined(USE_MESH_MORPH_TRANSITION)
        (void)morphTextureBlendWeight;
#endif
        const ScopedRenderizableContext scopedRenderizableContext(renderizableOwner);
        void *backendShaderSpecific = getBackendShaderSpecific();
        const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(backendShaderSpecific);
        const ScopedMeshNoCulling noCulling(pBufferId->mode_cull_face);
        if (pBufferId->mode_cull_face != util::CULL_FRONT_AND_BACK)
        {
            GLCullFace(pBufferId->mode_cull_face);//GL_FRONT 1028, GL_BACK 1029 (CullFaceMode)
        }
        GLFrontFace(pBufferId->mode_front_face_direction);//GL_CCW 2305 , GL_CW 2304(FrontFaceDirection)
        const GLenum modeDrawGl       = getOpenGlEsModeDraw(pBufferId->mode_draw);
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer)
            return false;
        
        if (pBufferId->isIndexBuffer()) // Index buffer
        {
            if (!backendBuffer->vboVertNorTexIB[0])
                return false;
            GLUseProgram(gles_shaderSpecific->programObject);
#if defined(USE_MESH_MORPH_TRANSITION)
            if (gles_shaderSpecific->morphTextureBlendActive)
            {
                if (gles_shaderSpecific->morphTextureBlendSamplerHandle < 0 ||
                    gles_shaderSpecific->morphTextureBlendWeightHandle < 0)
                    return false;
                GLUniform1i(gles_shaderSpecific->morphTextureBlendSamplerHandle, 7);
                GLUniform1f(gles_shaderSpecific->morphTextureBlendWeightHandle,
                    std::max(0.0f, std::min(1.0f, morphTextureBlendWeight)));
            }
#endif
            //-----------------------------------------------------------------------------------------------------------
            GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[0]);
            GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
            GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
            //-----------------------------------------------------------------------------------------------------------
            if (gles_shaderSpecific->normalHandle != -1) // Normal (nem sempre temos normal nos shaders)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[1]);
                GLEnableVertexAttribArray(gles_shaderSpecific->normalHandle);
                GLVertexAttribPointer(gles_shaderSpecific->normalHandle, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
            }
            //-----------------------------------------------------------------------------------------------------------
            if (gles_shaderSpecific->texCoordHandle != -1)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertNorTexIB[2]);
                GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);
            }
            if (!bindAndUploadLbsIndexed(gles_shaderSpecific, backendBuffer,
                                         skeletalPaletteRows, skeletalPaletteFloatCount))
                return false;
            if (!bindMorph(gles_shaderSpecific, backendBuffer,
                                 morphWeights, morphWeightCount))
                return false;
            if (gles_shaderSpecific->morphActive)
            {
                if (gles_shaderSpecific->morphVertexIdHandle < 0 || !backendBuffer->vboMorphVertexIdIB)
                    return false;
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboMorphVertexIdIB);
                GLEnableVertexAttribArray(gles_shaderSpecific->morphVertexIdHandle);
                GLVertexAttribPointer(gles_shaderSpecific->morphVertexIdHandle, 1, GL_FLOAT, GL_FALSE,
                                      sizeof(float), nullptr);
            }
            //-----------------------------------------------------------------------------------------------------------
            if (gles_shaderSpecific->mvpMatrixHandle != -1)
            {
                GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, mvpMatrix.p);
            }
            if (gles_shaderSpecific->mvMatrixHandle != -1)
            {
                GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, mvMatrixLightSpace.p);
            }
            //-----------------------------------------------------------------------------------------------------------
            // TextureAnimationEffect is one shared texture per animation, not per-subset (see
            // BUFFER_GL::setTextureByStage/getTextureByStage callers) - bind it once here, outside
            // the per-subset loop, instead of redundantly rebinding the same texture every subset.
            bindTextureRoleOpenGlEs(pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);
            const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
            const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
            if (lastSubset > pBufferId->totalSubset)
                return false;
            for (uint32_t i = firstSubset; i < lastSubset; ++i)
            {
                // if(pBufferId->hasColorKeying[i])
                //  glEnable(GL_BLEND);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
                GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[i]);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_NORMAL, gles_shaderSpecific->samplerHandle2);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_SPECULAR, gles_shaderSpecific->samplerHandle3);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_EMISSIVE, gles_shaderSpecific->samplerHandle4);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_MASK, gles_shaderSpecific->samplerHandle5);
#if defined(USE_MESH_MORPH_TRANSITION)
                if (!bindMorphTextureBlendOpenGlEs(pBufferId, i, gles_shaderSpecific)) return false;
#endif
                uploadReservedLightUniformsOpenGlEs(gles_shaderSpecific->programObject, pBufferId, i);
                disableUnusedVertexAttribs(gles_shaderSpecific, gles_shaderSpecific->normalHandle != -1, gles_shaderSpecific->texCoordHandle != -1);
#if USE_NORMAL_MAPPING_3D
                if (drawNormalMappedSubset(gles_shaderSpecific,pBufferId,i))
                {
                    // Prepared draws use distinct vertices. Restore source attributes for the next subset.
                    const GLint attributes[] = {gles_shaderSpecific->positionHandle,gles_shaderSpecific->normalHandle,gles_shaderSpecific->texCoordHandle};
                    for (int a=0; a<3; ++a)
                    {
                        if (attributes[a] < 0) continue;
                        GLBindBuffer(GL_ARRAY_BUFFER,backendBuffer->vboVertNorTexIB[a]);
                        GLVertexAttribPointer(attributes[a],a==2 ? 2 : 3,GL_FLOAT,GL_FALSE,(a==2 ? 2 : 3)*sizeof(float),nullptr);
                    }
                }
                else
#endif
                { GLDrawElements(modeDrawGl, pBufferId->indexCountIB[i], GL_UNSIGNED_SHORT, nullptr); }
            }
        }
        else // Vertex buffer
        {
            if (!backendBuffer->vboVertexSubsetVB)
                return false;
            GLUseProgram(gles_shaderSpecific->programObject);
#if defined(USE_MESH_MORPH_TRANSITION)
            if (gles_shaderSpecific->morphTextureBlendActive)
            {
                if (gles_shaderSpecific->morphTextureBlendSamplerHandle < 0 ||
                    gles_shaderSpecific->morphTextureBlendWeightHandle < 0)
                    return false;
                GLUniform1i(gles_shaderSpecific->morphTextureBlendSamplerHandle, 7);
                GLUniform1f(gles_shaderSpecific->morphTextureBlendWeightHandle,
                    std::max(0.0f, std::min(1.0f, morphTextureBlendWeight)));
            }
#endif
            if (!bindMorph(gles_shaderSpecific, backendBuffer,
                                 morphWeights, morphWeightCount))
                return false;
            // See the index-buffer branch above - shared, not per-subset.
            bindTextureRoleOpenGlEs(pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);
            const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
            const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
            if (lastSubset > pBufferId->totalSubset)
                return false;
            for (uint32_t i = firstSubset; i < lastSubset; ++i)
            {
                GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboVertexSubsetVB[i]);
                GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->normalHandle != -1 && backendBuffer->vboNormalSubsetVB && backendBuffer->vboNormalSubsetVB[i] != 0)
                {
                    GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboNormalSubsetVB[i]);
                    GLEnableVertexAttribArray(gles_shaderSpecific->normalHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->normalHandle, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
                }
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->texCoordHandle != -1 && backendBuffer->vboTextureSubsetVB && backendBuffer->vboTextureSubsetVB[i] != 0)
                {
                    GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboTextureSubsetVB[i]);
                    GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);
                }
                if (!bindAndUploadLbsSubset(gles_shaderSpecific, backendBuffer, i,
                                            skeletalPaletteRows, skeletalPaletteFloatCount))
                    return false;
                if (gles_shaderSpecific->morphActive)
                {
                    if (gles_shaderSpecific->morphVertexIdHandle < 0 ||
                        !backendBuffer->vboMorphVertexIdVB ||
                        !backendBuffer->vboMorphVertexIdVB[i])
                        return false;
                    GLBindBuffer(GL_ARRAY_BUFFER, backendBuffer->vboMorphVertexIdVB[i]);
                    GLEnableVertexAttribArray(gles_shaderSpecific->morphVertexIdHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->morphVertexIdHandle, 1, GL_FLOAT, GL_FALSE,
                                          sizeof(float), nullptr);
                }
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->mvpMatrixHandle != -1)
                {
                    GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, mvpMatrix.p);
                }
                if (gles_shaderSpecific->mvMatrixHandle != -1)
                {
                    GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, mvMatrixLightSpace.p);
                }
                //-----------------------------------------------------------------------------------------------------------
                // if(pBufferId->hasColorKeying[i])
                //  glEnable(GL_BLEND);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_NORMAL, gles_shaderSpecific->samplerHandle2);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_SPECULAR, gles_shaderSpecific->samplerHandle3);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_EMISSIVE, gles_shaderSpecific->samplerHandle4);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_MASK, gles_shaderSpecific->samplerHandle5);
#if defined(USE_MESH_MORPH_TRANSITION)
                if (!bindMorphTextureBlendOpenGlEs(pBufferId, i, gles_shaderSpecific)) return false;
#endif

                const bool useNormal = (gles_shaderSpecific->normalHandle != -1)
                    && backendBuffer->vboNormalSubsetVB && backendBuffer->vboNormalSubsetVB[i] != 0;
                const bool useTexCoord = (gles_shaderSpecific->texCoordHandle != -1)
                    && backendBuffer->vboTextureSubsetVB && backendBuffer->vboTextureSubsetVB[i] != 0;
                uploadReservedLightUniformsOpenGlEs(gles_shaderSpecific->programObject, pBufferId, i);
                disableUnusedVertexAttribs(gles_shaderSpecific, useNormal, useTexCoord);

#if USE_NORMAL_MAPPING_3D
                if (!drawNormalMappedSubset(gles_shaderSpecific,pBufferId,i))
#endif
                { GLDrawArrays(modeDrawGl, 0, pBufferId->vertexCountVB[i]); }
            }
        }
        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        return true;
    }

    bool SHADER::renderDynamic(const BUFFER_GL *pBufferId,const VEC3 *vertex,const VEC3 *normal,const VEC2 *uv,
                               const RENDERIZABLE *renderizableOwner) const
    {
        const ScopedRenderizableContext scopedRenderizableContext(renderizableOwner);
        void *backendShaderSpecific = getBackendShaderSpecific();
        const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(backendShaderSpecific);
        const ScopedMeshNoCulling noCulling(pBufferId->mode_cull_face);
        if (pBufferId->mode_cull_face != util::CULL_FRONT_AND_BACK)
        {
            GLCullFace(pBufferId->mode_cull_face);//GL_FRONT, GL_BACK (CullFaceMode)
        }
        GLFrontFace(pBufferId->mode_front_face_direction);//GL_CCW, GL_CW (FrontFaceDirection)
        const GLenum modeDrawGl       = getOpenGlEsModeDraw(pBufferId->mode_draw);
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer)
            return false;

        if (pBufferId->isIndexBuffer()) // Index buffer
        {
            if (!backendBuffer->vboIndexSubsetIB)
                return false;
            GLUseProgram(gles_shaderSpecific->programObject);
            //-----------------------------------------------------------------------------------------------------------
            GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
            GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
            //-----------------------------------------------------------------------------------------------------------
            if (gles_shaderSpecific->normalHandle != -1 && normal)
            {
                GLEnableVertexAttribArray(gles_shaderSpecific->normalHandle);
                GLVertexAttribPointer(gles_shaderSpecific->normalHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), normal);
            }
            //-----------------------------------------------------------------------------------------------------------
            GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
            GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
            //-----------------------------------------------------------------------------------------------------------
            if (gles_shaderSpecific->mvpMatrixHandle != -1)
            {
                GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, mvpMatrix.p);
            }
            if (gles_shaderSpecific->mvMatrixHandle != -1)
            {
                GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, mvMatrixLightSpace.p);
            }
            //-----------------------------------------------------------------------------------------------------------
            // TextureAnimationEffect is shared per-animation, not per-subset - bind once, outside the loop.
            bindTextureRoleOpenGlEs(pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);
            for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
            {
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
                GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[i]);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_NORMAL, gles_shaderSpecific->samplerHandle2);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_SPECULAR, gles_shaderSpecific->samplerHandle3);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_EMISSIVE, gles_shaderSpecific->samplerHandle4);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_MASK, gles_shaderSpecific->samplerHandle5);
                uploadReservedLightUniformsOpenGlEs(gles_shaderSpecific->programObject, pBufferId, i);
                disableUnusedVertexAttribs(gles_shaderSpecific, gles_shaderSpecific->normalHandle != -1, gles_shaderSpecific->texCoordHandle != -1);
                GLDrawElements(modeDrawGl, pBufferId->indexCountIB[i], GL_UNSIGNED_SHORT, nullptr);
            }
        }
        else // Vertex buffer
        {
            if (!pBufferId->vertexCountVB)
                return false;
            GLUseProgram(gles_shaderSpecific->programObject);
            // Shared per-animation, not per-subset - bind once, outside the loop.
            bindTextureRoleOpenGlEs(pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);
            for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
            {
                GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->normalHandle != -1 && normal)
                {
                    GLEnableVertexAttribArray(gles_shaderSpecific->normalHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->normalHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), normal);
                }
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->texCoordHandle != -1 && uv)
                {
                    GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
                }
                //-----------------------------------------------------------------------------------------------------------
                if (gles_shaderSpecific->mvpMatrixHandle != -1)
                {
                    GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, mvpMatrix.p);
                }
                if (gles_shaderSpecific->mvMatrixHandle != -1)
                {
                    GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, mvMatrixLightSpace.p);
                }
                //-----------------------------------------------------------------------------------------------------------
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_NORMAL, gles_shaderSpecific->samplerHandle2);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_SPECULAR, gles_shaderSpecific->samplerHandle3);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_EMISSIVE, gles_shaderSpecific->samplerHandle4);
                bindTextureRoleOpenGlEs(pBufferId, i, TEXTURE_ROLE_MASK, gles_shaderSpecific->samplerHandle5);

                const bool useNormal = (gles_shaderSpecific->normalHandle != -1) && (normal != nullptr);
                const bool useTexCoord = (gles_shaderSpecific->texCoordHandle != -1) && (uv != nullptr);
                uploadReservedLightUniformsOpenGlEs(gles_shaderSpecific->programObject, pBufferId, i);
                disableUnusedVertexAttribs(gles_shaderSpecific, useNormal, useTexCoord);

                GLDrawArrays(modeDrawGl, 0, pBufferId->vertexCountVB[i]);
            }
        }
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        return true;
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const PARTICLE_CONTROL* particleControl) const
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(backendShaderSpecific);
        constexpr uint32_t index_subset = 0;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer)
            return false;
        bindTextureRoleOpenGlEs(pBufferId, index_subset, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
        const GLenum modeDrawGl      = getOpenGlEsModeDraw(pBufferId->mode_draw);
        if (GL_TRIANGLES != modeDrawGl)
        {
            ERROR_AT(__LINE__, __FILE__, "Mode draw for OpenGlEs renderParticle not supported!");
            return false;
        }
        bindTextureRoleOpenGlEs(
            pBufferId, index_subset, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);

        GLboolean depthTestEnabled = true;
        glGetBooleanv(GL_DEPTH_TEST, &depthTestEnabled);
        GLDisable(GL_DEPTH_TEST);
        // Disable face culling for particle quads – a previous draw (e.g. LINE_MESH)
        // may have set glCullFace(GL_FRONT_AND_BACK) which would cull every triangle.
        const GLboolean cullFaceEnabled = glIsEnabled(GL_CULL_FACE);
        if (cullFaceEnabled)
        {
            GLDisable(GL_CULL_FACE);
        }
        
        if (gles_shaderSpecific->mvpMatrixHandle != -1)
        {
            GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, SHADER::mvpMatrix.p);
        }
        if (gles_shaderSpecific->mvMatrixHandle != -1)
        {
            GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, SHADER::mvMatrixLightSpace.p);
        }
        // Unbind VBO so vertex pointers are treated as client-side arrays, and disable
        // stale attrib arrays left by a previous draw (e.g. LINE_MESH position-only shader)
        // to avoid GL_INVALID_OPERATION on strict GLES drivers (ANGLE, Mesa).
        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        disableUnusedVertexAttribs(gles_shaderSpecific, false, gles_shaderSpecific->texCoordHandle >= 0);
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[index_subset]);
        VAR_SHADER* var = this->pShader
            ? this->pShader->getVarByName("color")
            : nullptr;

        const uint32_t totalAlive = particleControl->getTotalAlive();
        const VERTEX_UV* buffer = particleControl->getVertexBuffer();
        if (var)
        {
            const ATT_PARTICLE* particles = particleControl->getAttParticle();
            const int32_t handleVar = *static_cast<int32_t*>(var->ptrHandleVar);
            for (unsigned int i = 0; i < totalAlive; ++i)
            {
                const float* vertex = reinterpret_cast<const float*>(&buffer[i * 4]);
                const ATT_PARTICLE* particle = &particles[i];
                GLUniform4f(handleVar, particle->r, particle->g, particle->b, particle->a);
                GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VERTEX_UV), vertex);
        
                GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VERTEX_UV), &vertex[3]);
        
                GLDrawElements(modeDrawGl, 6, GL_UNSIGNED_SHORT, nullptr);
            }
        }
        else
        {
            
            for (unsigned int i = 0; i < totalAlive; ++i)
            {
                const float* vertex = reinterpret_cast<const float*>(&buffer[i * 4]);
                GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VERTEX_UV), vertex);
        
                GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VERTEX_UV), &vertex[3]);
        
                GLDrawElements(modeDrawGl, 6, GL_UNSIGNED_SHORT, nullptr);
            }
        }
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        if (cullFaceEnabled)
        {
            GLEnable(GL_CULL_FACE);
        }
        if (depthTestEnabled)
        {
            GLEnable(GL_DEPTH_TEST);
        }
        return true;
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const FLUID_GROUP* pGroup) const
    {
        return renderParticle(pBufferId, pGroup, false);
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const FLUID_GROUP* pGroup, const bool is3d) const
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        const GLES_PS_VS* gles_shaderSpecific = static_cast<const GLES_PS_VS*>(backendShaderSpecific);
        constexpr uint32_t index_subset = 0;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer)
            return false;
        bindTextureRoleOpenGlEs(pBufferId, index_subset, TEXTURE_ROLE_DIFFUSE, gles_shaderSpecific->samplerHandle0);
        const GLenum modeDrawGl = getOpenGlEsModeDraw(pBufferId->mode_draw);
        if (GL_TRIANGLES != modeDrawGl)
        {
            ERROR_AT(__LINE__, __FILE__, "Mode draw for OpenGlEs renderParticle not supported!");
            return false;
        }
        bindTextureRoleOpenGlEs(
            pBufferId, index_subset, TEXTURE_ROLE_ANIMATION_EFFECT, gles_shaderSpecific->samplerHandle1);

        GLboolean depthTestEnabled = true;
        glGetBooleanv(GL_DEPTH_TEST, &depthTestEnabled);
        struct FluidDepthScope
        {
            GLboolean test, write;
            ~FluidDepthScope()
            {
                glDepthMask(write);
                if (test) { GLEnable(GL_DEPTH_TEST); }
                else { GLDisable(GL_DEPTH_TEST); }
            }
        } depthScope{depthTestEnabled, GL_TRUE};
        glGetBooleanv(GL_DEPTH_WRITEMASK, &depthScope.write);
        if (is3d)
        {
            GLEnable(GL_DEPTH_TEST);
            glDepthMask(GL_FALSE);
        }
        else
        {
            GLDisable(GL_DEPTH_TEST);
        }
        // Disable face culling for particle quads – a previous draw (e.g. LINE_MESH)
        // may have set glCullFace(GL_FRONT_AND_BACK) which would cull every triangle.
        const GLboolean cullFaceEnabled = glIsEnabled(GL_CULL_FACE);
        if (cullFaceEnabled)
        {
            GLDisable(GL_CULL_FACE);
        }

        if (gles_shaderSpecific->mvpMatrixHandle != -1)
        {
            GLUniformMatrix4fv(gles_shaderSpecific->mvpMatrixHandle, 1, GL_FALSE, SHADER::mvpMatrix.p);
        }
        if (gles_shaderSpecific->mvMatrixHandle != -1)
        {
            GLUniformMatrix4fv(gles_shaderSpecific->mvMatrixHandle, 1, GL_FALSE, SHADER::mvMatrixLightSpace.p);
        }

        // Unbind VBO so vertex pointers are treated as client-side arrays, and disable
        // stale attrib arrays left by a previous draw (e.g. LINE_MESH position-only shader)
        // to avoid GL_INVALID_OPERATION on strict GLES drivers (ANGLE, Mesa).
        GLBindBuffer(GL_ARRAY_BUFFER, 0);
        disableUnusedVertexAttribs(gles_shaderSpecific, false, gles_shaderSpecific->texCoordHandle >= 0);
        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, backendBuffer->vboIndexSubsetIB[index_subset]);
        VAR_SHADER* var = this->pShader
            ? this->pShader->getVarByName("color")
            : nullptr;
        if (pGroup->segmented)
        {
            if (var && pGroup->color)
            {
                const int32_t handleVar = *static_cast<int32_t*>(var->ptrHandleVar);
                GLUniform4f(handleVar, pGroup->color->r, pGroup->color->g, pGroup->color->b, pGroup->color->a);

                for (unsigned int i = 0; i < pGroup->totalParticleToRender; ++i)
                {
                    const float* vertex = reinterpret_cast<float*>(&pGroup->vertex_particle[i * 4]);
					const float* uv = reinterpret_cast<float*>(&pGroup->uv[i * 4]);// note that when segmented we have different uv for each particle
                    GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
                    GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
                    GLDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, nullptr);
                }
            }
            else
            {
                for (unsigned int i = 0; i < pGroup->totalParticleToRender; ++i)
                {
                    //if(i != 168/2 && i != 168/2+1 && i != 168/2+2 && i != 168/2+4)
                    {
                        const float* vertex = reinterpret_cast<float*>(&pGroup->vertex_particle[i * 4]);// note that when segmented we have different uv for each particle
                        const float* uv = reinterpret_cast<float*>(&pGroup->uv[i * 4]);
                        GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                        GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
                        GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                        GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
                        GLDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, nullptr);
                    }
                }
            }
        }
        else
        {
            if (var && pGroup->color)
            {
                const int32_t handleVar = *static_cast<int32_t*>(var->ptrHandleVar);
                GLUniform4f(handleVar, pGroup->color->r, pGroup->color->g, pGroup->color->b, pGroup->color->a);
                for (unsigned int i = 0; i < pGroup->totalParticleToRender; ++i)
                {
                    const float* vertex = reinterpret_cast<float*>(&pGroup->vertex_particle[i * 4]);
					const float* uv = reinterpret_cast<float*>(pGroup->uv);//note that when not segmented we have same uv for all particles
                    GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
                    GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
                    GLDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, nullptr);
                }
            }
            else
            {
                for (unsigned int i = 0; i < pGroup->totalParticleToRender; ++i)
                {
                    const float* vertex = reinterpret_cast<float*>(&pGroup->vertex_particle[i * 4]);
                    const float* uv = reinterpret_cast<float*>(pGroup->uv);//note that when not segmented we have same uv for all particles
                    GLEnableVertexAttribArray(gles_shaderSpecific->positionHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->positionHandle, 3, GL_FLOAT, GL_FALSE, sizeof(VEC3), vertex);
                    GLEnableVertexAttribArray(gles_shaderSpecific->texCoordHandle);
                    GLVertexAttribPointer(gles_shaderSpecific->texCoordHandle, 2, GL_FLOAT, GL_FALSE, sizeof(VEC2), uv);
                    GLDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, nullptr);
                }
            }
        }

        GLBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        if (cullFaceEnabled)
        {
            GLEnable(GL_CULL_FACE);
        }
        if (depthTestEnabled)
        {
            GLEnable(GL_DEPTH_TEST);
        }
        return true;
    }

    static uint32_t compileCodeShader(BASE_SHADER* ptrShader,  const unsigned int type, const char *shaderSrc)
    {
        GLint compiled = 0;
        // Create the shader object
        uint32_t shader = GLCreateShader(type);
        if (shader == 0)
        {
            PRINT_IF_DEBUG("GLCreateShader returned 0");
            return 0;
        }
        // Load the shader source
        GLShaderSource(shader, 1, &shaderSrc, nullptr);
        // Compile the shader
        GLCompileShader(shader);
        // Check the compile status
        GLGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
        if (!compiled)
        {
            PRINT_IF_DEBUG("failed on compile shader [%s]",shaderSrc ? shaderSrc : "null");
            GLint infoLen = 0;
            GLGetShaderiv(shader, GL_INFO_LOG_LENGTH, &infoLen);
            if (infoLen > 1)
            {
                auto *infoLog = static_cast<char *>(malloc(sizeof(char) * static_cast<size_t>(infoLen)));
                GLGetShaderInfoLog(shader, infoLen, nullptr, infoLog);
                PRINT_IF_DEBUG("Error compiling shader:%s\n%s\n",
                    ptrShader ? ptrShader->fileName.c_str() : "nullptr", infoLog);
                free(infoLog);
            }
            GLDeleteShader(shader);
            return 0;
        }
        return shader;
    }

    static uint32_t loadShaderProgram(BASE_SHADER* pShader, BASE_SHADER* vShader,  void * ptrShaderSpecific, const char *vertShaderSrc, const char *fragShaderSrc)
    {
        GLES_PS_VS* gles_shaderSpecific = static_cast<GLES_PS_VS*>(ptrShaderSpecific);
        GLint linked = 0;
        if (gles_shaderSpecific->programObject)
        {
            PRINT_IF_DEBUG("programObject already exists");
            return gles_shaderSpecific->programObject;
        }
        // Load the vertex/fragment shaders
        uint32_t vertexShader = compileCodeShader(pShader, GL_VERTEX_SHADER, vertShaderSrc);
        if (vertexShader == 0)
        {
            PRINT_IF_DEBUG("vertexShader == 0");
            return 0;
        }
        uint32_t fragmentShader = compileCodeShader(vShader, GL_FRAGMENT_SHADER, fragShaderSrc);
        if (fragmentShader == 0)
        {
            PRINT_IF_DEBUG("fragmentShader == 0");
            GLDeleteShader(vertexShader);
            return 0;
        }
        // Create the program object
        gles_shaderSpecific->programObject = GLCreateProgram();
        if (gles_shaderSpecific->programObject == 0)
        {
            PRINT_IF_DEBUG("Failed to create programObject");
            GLDeleteShader(vertexShader);
            GLDeleteShader(fragmentShader);
            return 0;
        }
        GLAttachShader(gles_shaderSpecific->programObject, vertexShader);
        GLAttachShader(gles_shaderSpecific->programObject, fragmentShader);
        // Link the program
        GLLinkProgram(gles_shaderSpecific->programObject);
        // Check the link status
        GLGetProgramiv(gles_shaderSpecific->programObject, GL_LINK_STATUS, &linked);
        if (linked == 0)
        {
            GLDeleteShader(vertexShader);
            GLDeleteShader(fragmentShader);
            PRINT_IF_DEBUG("linked status failed");
            GLint infoLen = 0;
            GLGetProgramiv(gles_shaderSpecific->programObject, GL_INFO_LOG_LENGTH, &infoLen);
            if (infoLen > 1)
            {
                char *infoLog = static_cast<char *>(malloc(sizeof(char) * static_cast<size_t>(infoLen)));
                GLGetProgramInfoLog(gles_shaderSpecific->programObject, infoLen, nullptr, infoLog);
                PRINT_IF_DEBUG("Error linking program:\n%s\n", infoLog);
                free(infoLog);
            }
            GLDeleteProgram(gles_shaderSpecific->programObject);
            gles_shaderSpecific->programObject = 0;
            return 0;
        }
        // Free up no longer needed shader resources
        GLDeleteShader(vertexShader);
        GLDeleteShader(fragmentShader);
        return gles_shaderSpecific->programObject;
    }
}

#endif // USE_OPENGL_ES
