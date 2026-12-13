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


#if defined (USE_DIRECTX9)

#include <core_mbm/render-features.h>
#include <shader.h>
#include "private/normal-map-upload.h"
#include "private/normal-map-preparation.h"
#include "private/normal-map-hlsl9.h"
#include <util-interface.h>
#include <shader-var-cfg.h>
#include <device.h>
#include <light.h>
#include "specific-directx9-context.h"
#include "specific-directx9-buffer.h"
#include "specific-directx9-shader.h"
#include "specific-directx9-vertex.h"
#include "skeletal-directx9-shader-source.h"
#include "skeletal-gpu-lbs.h"
#include <header-mesh.h>
#include <draw-compatibility.h>
#include <texture-manager.h>
#include <particle-control.h>
#include <shader-resource.h>
#include <algorithm>
#include <unordered_set>

namespace mbm
{
#if USE_NORMAL_MAPPING_3D
    struct NORMAL_MAP_VERTEX_D3D9
    {
        VEC3 position, normal;
        VEC2 uv;
        normal_map::TANGENT tangent;
    };

    bool normal_map::uploadBackend(BUFFER_GL *buffer, const VEC3 *positions, const VEC3 *normals,
                                 const VEC2 *uv, const PREPARED &prepared)
    {
        if (prepared.batches.empty()) return true;
        auto *backend = buffer ? buffer->getBackendBuffer() : nullptr;
        if (!backend || !positions || !normals || !uv) return false;
        BUFFER_SPECIFIC pending;
        pending.normalMapSubsets.resize(buffer->totalSubset);
        auto *device = DEVICE::getInstance()->getSpecificContextDevice()->pd3dDevice;
        for (const auto &source : prepared.batches)
        {
            if (source.subset >= buffer->totalSubset || source.sourceVertices.size() != source.tangents.size())
                return false;
            std::vector<NORMAL_MAP_VERTEX_D3D9> vertices(source.sourceVertices.size());
            for (size_t i = 0; i < vertices.size(); ++i)
            {
                const auto index = source.sourceVertices[i];
                if (index >= buffer->sizeOfArrayVertex) return false;
                vertices[i] = {positions[index],normals[index],uv[index],source.tangents[i]};
            }
            auto &batch = pending.normalMapSubsets[source.subset].batches.emplace_back();
            batch.vertexCount = static_cast<UINT>(vertices.size());
            batch.indexCount = static_cast<UINT>(source.indices.size());
            const UINT vertexBytes = batch.vertexCount*sizeof(NORMAL_MAP_VERTEX_D3D9);
            const UINT indexBytes = batch.indexCount*sizeof(uint16_t);
            if (FAILED(device->CreateVertexBuffer(vertexBytes,D3DUSAGE_WRITEONLY,0,D3DPOOL_MANAGED,&batch.vertices,nullptr)) ||
                FAILED(device->CreateIndexBuffer(indexBytes,D3DUSAGE_WRITEONLY,D3DFMT_INDEX16,D3DPOOL_MANAGED,&batch.indices,nullptr)))
                return false;
            void *data = nullptr;
            if (FAILED(batch.vertices->Lock(0,0,&data,0))) return false;
            memcpy(data,vertices.data(),vertexBytes);
            if (FAILED(batch.vertices->Unlock())) return false;
            if (FAILED(batch.indices->Lock(0,0,&data,0))) return false;
            memcpy(data,source.indices.data(),indexBytes);
            if (FAILED(batch.indices->Unlock())) return false;
        }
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

#endif
    // Process-lifetime cache of compiled "pure default shader pair" D3D9 shaders (no custom .cfg
    // effect), keyed by the small set of flags that fully determine the generated HLSL source (see
    // SHADER::compileShader below -- unlike the OpenGL ES backend, DX9's default source only varies
    // with fvf/useReservedLightScaffolding, there is no canUsePointLight2D concept here). Mirrors
    // the same cache in shader-opengl_es.cpp and fixes the same symptom: every placed instance of
    // the same mesh type otherwise recompiles+relinks byte-identical HLSL from scratch via
    // D3DXCompileShader, which is what made placing 400 copies of one mesh a 20+ second stall when
    // running the DirectX9 backend (confirmed: switching to the OpenGL ES backend on the same
    // Windows machine dropped the same operation to under half a second once that cache landed).
    //
    // D3D9 shader/constant-table objects are COM (IUnknown-derived), so -- unlike the raw GLuint
    // case in the GL backend -- ownership can ride on ordinary AddRef/Release: the cache holds one
    // dedicated reference of its own (added right after a successful compile) so the objects survive
    // for the rest of the process lifetime regardless of which instances come and go, and every
    // instance that shares a cached entry (including the one that originally compiled it) just
    // AddRef()s its own share and Release()s it normally on destruction via D3D_PS_VS::release() --
    // no extra "don't delete, I don't own this" flag needed.
    struct DefaultProgramCacheEntryD3D9
    {
        IDirect3DPixelShader9 *pd3dPixelShader;
        IDirect3DVertexShader9 *pd3dVertexShader;
        ID3DXConstantTable *constantTablePS;
        ID3DXConstantTable *constantTableVS;
        D3DXHANDLE mvpMatrixHandle;
        D3DXHANDLE mvMatrixHandle;
        D3DXHANDLE bonePaletteHandle;
        uint32_t skeletalPaletteSize;
        SKELETAL_SHADER_METHOD skeletalMethod;
        D3DXHANDLE samplerHandle0, samplerHandle1, samplerHandle2;
    };

    static uint64_t makeDefaultProgramCacheKeyD3D9(const FVF_PROVIDE_BY_ENGINE fvf,
                                                    const bool useReservedLightScaffolding,
                                                    const uint32_t skeletalPaletteSize,
                                                    const SKELETAL_SHADER_METHOD skeletalMethod,
                                                    const bool normalMapping)
    {
        return (static_cast<uint64_t>(skeletalMethod) << 56u) |
               (static_cast<uint64_t>(normalMapping) << 55u) |
               (static_cast<uint64_t>(skeletalPaletteSize) << 8u) |
               (static_cast<uint64_t>(fvf) << 1u) | (useReservedLightScaffolding ? 1u : 0u);
    }

    static std::unordered_map<uint64_t, DefaultProgramCacheEntryD3D9> &getDefaultProgramCacheD3D9()
    {
        static std::unordered_map<uint64_t, DefaultProgramCacheEntryD3D9> cache;
        return cache;
    }

    static const MATRIX &getViewMatrixForLightTargetD3D(const LIGHT_TARGET target)
    {
        const CAMERA &camera = DEVICE::getInstance()->getCamera();
        return target == LIGHT_TARGET_2DW ? camera.matrixView2d : camera.matrixView;
    }

    static VEC3 getLightDirectionViewD3D(const LIGHT_STATE &lightState, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTargetD3D(target);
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

    static VEC3 getLightPositionViewD3D(const LIGHT_STATE &lightState, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTargetD3D(target);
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

    static VEC3 getPointLightPositionViewD3D(const VEC3 &pointPosition, const LIGHT_TARGET target)
    {
        const MATRIX &view = getViewMatrixForLightTargetD3D(target);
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

    static bool bufferHasUvD3D(const BUFFER_GL *pBufferId) noexcept
    {
        if (pBufferId == nullptr)
            return false;
        return pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_UV ||
               pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
    }

    static bool bufferHasNormalD3D(const BUFFER_GL *pBufferId) noexcept
    {
        if (pBufferId == nullptr)
            return false;
        return pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR ||
               pBufferId->fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
    }

    static const float *resolveSkeletalPaletteD3D9(const D3D_PS_VS *shader, const float *rows,
                                                    const uint32_t floatCount)
    {
        const uint32_t floatsPerBone = shader->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID ? 8u : 12u;
        if (rows)
            return floatCount == shader->skeletalPaletteSize * floatsPerBone ? rows : nullptr;
        static std::unordered_map<uint64_t, std::vector<float>> identities;
        const uint64_t key = (static_cast<uint64_t>(shader->skeletalMethod) << 32u) | shader->skeletalPaletteSize;
        auto found = identities.find(key);
        if (found != identities.end()) return found->second.data();
        std::vector<float> values(static_cast<size_t>(shader->skeletalPaletteSize) * floatsPerBone, 0.0f);
        for (uint32_t bone = 0; bone < shader->skeletalPaletteSize; ++bone)
        {
            if (shader->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID)
                values[(bone * 8u) + 3u] = 1.0f;
            else
            {
                values[(bone * 12u) + 0u] = 1.0f;
                values[(bone * 12u) + 5u] = 1.0f;
                values[(bone * 12u) + 10u] = 1.0f;
            }
        }
        return identities.emplace(key, std::move(values)).first->second.data();
    }

    static int getReservedLightModeD3D(const LIGHT_STATE &lightState, const LIGHT_TARGET target,
                                       const BUFFER_GL *pBufferId) noexcept
    {
        if (lightState.enabled == false)
            return 0;
        if (target == LIGHT_TARGET_2DW)
            return bufferHasUvD3D(pBufferId) ? 2 : 0;
        return bufferHasNormalD3D(pBufferId) ? 1 : 0;
    }

    static util::MATERIAL getReservedMaterialForCurrentRenderD3D()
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

    struct ScopedRenderizableContextD3D
    {
        DEVICE *device;

        ScopedRenderizableContextD3D(const RENDERIZABLE *renderizableOwner) noexcept
            : device(DEVICE::getInstance())
        {
            device->setRenderizableForCurrentRender(renderizableOwner);
        }

        ~ScopedRenderizableContextD3D() noexcept
        {
            device->clearRenderizableForCurrentRender();
        }
    };

    static void setFloatConstantElementsD3D(ID3DXConstantTable *constantTable, IDirect3DDevice9 *pd3dDevice,
                                            const char *constantName, const float *values,
                                            const uint32_t floatsPerElement,
                                            const uint32_t totalElements) noexcept
    {
        if (constantTable == nullptr || pd3dDevice == nullptr || constantName == nullptr || values == nullptr ||
            floatsPerElement == 0u || totalElements == 0u)
            return;
        D3DXHANDLE baseHandle = constantTable->GetConstantByName(nullptr, constantName);
        if (baseHandle == nullptr)
            return;
        constantTable->SetFloatArray(pd3dDevice, baseHandle, values, floatsPerElement);
        for (uint32_t i = 1; i < totalElements; ++i)
        {
            D3DXHANDLE elementHandle = constantTable->GetConstantElement(baseHandle, i);
            if (elementHandle == nullptr)
                break;
            constantTable->SetFloatArray(pd3dDevice, elementHandle, values + (i * floatsPerElement), floatsPerElement);
        }
    }

    static void uploadReservedLightConstantsD3D(IDirect3DDevice9 *pd3dDevice, ID3DXConstantTable *constantTable,
                                                const BUFFER_GL *pBufferId, const uint32_t subsetIndex)
    {
        if (pd3dDevice == nullptr || constantTable == nullptr)
            return;
        LIGHT_STATE lightState;
        LIGHT_TARGET lightTarget = LIGHT_TARGET_3D;
        const bool hasRenderLight = DEVICE::getInstance()->getLightStateForCurrentRender(lightState);
        DEVICE::getInstance()->getLightTargetForCurrentRender(lightTarget);
        if (hasRenderLight == false)
            lightState = LIGHT_STATE();
        const util::MATERIAL material = getReservedMaterialForCurrentRenderD3D();
        const int lightMode = getReservedLightModeD3D(lightState, lightTarget, pBufferId);
        const int enabled = lightMode != 0 ? 1 : 0;
        const int hasNormalMap = (lightMode == 2 && pBufferId && pBufferId->getTextureByStage(2, subsetIndex)) ? 1 : 0;
        const VEC3 directionView = getLightDirectionViewD3D(lightState, lightTarget);
        VEC3 positionView = getLightPositionViewD3D(lightState, lightTarget);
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
                    getPointLightPositionViewD3D(pointLightSelections[i].pointLight.position, lightTarget);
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

        D3DXHANDLE handle = constantTable->GetConstantByName(nullptr, "LightEnabled");
        if (handle)
            constantTable->SetInt(pd3dDevice, handle, enabled);
        handle = constantTable->GetConstantByName(nullptr, "LightCount");
        if (handle)
            constantTable->SetInt(pd3dDevice, handle, lightCount);
        handle = constantTable->GetConstantByName(nullptr, "LightMode");
        if (handle)
            constantTable->SetInt(pd3dDevice, handle, lightMode);
        handle = constantTable->GetConstantByName(nullptr, "AmbientColor");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &lightState.ambientColor.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "LightDirectionView");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &directionView.x, 3);
        handle = constantTable->GetConstantByName(nullptr, "DirectionalColor");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &lightState.directionalColor.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "LightPositionView");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &positionView.x, 3);
        handle = constantTable->GetConstantByName(nullptr, "LightRadius");
        if (handle)
            constantTable->SetFloat(pd3dDevice, handle, lightRadius);
        handle = constantTable->GetConstantByName(nullptr, "LightColor");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &lightColor.r, 4);
        setFloatConstantElementsD3D(constantTable, pd3dDevice, "LightPositionView", lightPositionViewArray, 3u,
                                    DEFAULT_SUPPORTED_MAX_LIGHTS);
        setFloatConstantElementsD3D(constantTable, pd3dDevice, "LightRadius", lightRadiusArray, 1u,
                                    DEFAULT_SUPPORTED_MAX_LIGHTS);
        setFloatConstantElementsD3D(constantTable, pd3dDevice, "LightColor", lightColorArray, 4u,
                                    DEFAULT_SUPPORTED_MAX_LIGHTS);
        handle = constantTable->GetConstantByName(nullptr, "HasNormalMap");
        if (handle)
            constantTable->SetInt(pd3dDevice, handle, hasNormalMap);
        handle = constantTable->GetConstantByName(nullptr, "MaterialDiffuse");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &material.Diffuse.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "MaterialAmbient");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &material.Ambient.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "MaterialSpecular");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &material.Specular.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "MaterialEmissive");
        if (handle)
            constantTable->SetFloatArray(pd3dDevice, handle, &material.Emissive.r, 4);
        handle = constantTable->GetConstantByName(nullptr, "MaterialPower");
        if (handle)
            constantTable->SetFloat(pd3dDevice, handle, material.Power);
    }

    static TEXTURE *getBoundTextureForRoleD3D(const BUFFER_GL *pBufferId,
                                              const uint32_t subsetIndex,
                                              const TEXTURE_ROLE role)
    {
        if (pBufferId == nullptr)
            return nullptr;
        const uint32_t stageIndex = static_cast<uint32_t>(getTextureRoleBackendSlot(role));
        // Callers always pass subsetIndex=0 for TEXTURE_ROLE_ANIMATION_EFFECT (it's one shared
        // texture per animation, not per-subset - see the per-draw-call bind sites), so no
        // role-specific override is needed here.
        TEXTURE *texture = pBufferId->getTextureByStage(stageIndex, subsetIndex);
        if (texture)
            return texture;
        return TEXTURE_MANAGER::getInstance()->getFallbackTexture(role);
    }

    static void bindTextureRoleD3D(IDirect3DDevice9 *pd3dDevice,
                                   const BUFFER_GL *pBufferId,
                                   const uint32_t subsetIndex,
                                   const TEXTURE_ROLE role)
    {
        if (pd3dDevice == nullptr)
            return;
        TEXTURE *texture = getBoundTextureForRoleD3D(pBufferId, subsetIndex, role);
        IDirect3DTexture9 *d3dTexture = texture
            ? static_cast<IDirect3DTexture9*>(texture->getBackendTexturePointer())
            : nullptr;
        pd3dDevice->SetTexture(getTextureRoleBackendSlot(role), d3dTexture);
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    static bool bindMorphTextureBlendD3D9(IDirect3DDevice9 *pd3dDevice,
                                          const BUFFER_GL *buffer,
                                          const uint32_t subsetIndex)
    {
        TEXTURE *texture = buffer ? buffer->getTextureByStage(6, subsetIndex) : nullptr;
        IDirect3DTexture9 *target = texture ?
            static_cast<IDirect3DTexture9 *>(texture->getBackendTexturePointer()) : nullptr;
        if (!pd3dDevice || !target) return false;
        if (FAILED(pd3dDevice->SetTexture(7, target))) return false;
        static constexpr D3DSAMPLERSTATETYPE samplerStates[] = {
            D3DSAMP_MINFILTER, D3DSAMP_MAGFILTER, D3DSAMP_MIPFILTER,
            D3DSAMP_ADDRESSU, D3DSAMP_ADDRESSV
        };
        for (const D3DSAMPLERSTATETYPE samplerState : samplerStates)
        {
            DWORD value = 0;
            if (SUCCEEDED(pd3dDevice->GetSamplerState(0, samplerState, &value)))
                pd3dDevice->SetSamplerState(7, samplerState, value);
        }
        return true;
    }
#endif

    BUFFER_SPECIFIC::BUFFER_SPECIFIC() noexcept :
        FVF(FVF_PROVIDE_BY_ENGINE::FVF_POS),
        sizeStructVertexInBytes(0),
        pVertexBuffer(nullptr),
        pSkinVertexBuffer(nullptr),
        pIndexBuffer(nullptr),
        morphTexture(nullptr),
        morphVertexIdBufferIB(nullptr),
        morphTextureWidth(0),
        morphTextureHeight(0),
        morphRowsPerTarget(0),
        morphTargetCount(0),
        morphHasNormals(false)
    {

    }

    BUFFER_SPECIFIC::~BUFFER_SPECIFIC()
    {
        this->release();
    }

    void BUFFER_SPECIFIC::releaseMorph() noexcept
    {
        if (morphTexture) morphTexture->Release();
        if (morphVertexIdBufferIB) morphVertexIdBufferIB->Release();
        for (IDirect3DVertexBuffer9 *buffer : morphVertexIdBufferVB)
            if (buffer) buffer->Release();
        morphVertexIdBufferVB.clear();
        morphTexture = nullptr;
        morphVertexIdBufferIB = nullptr;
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
            {
                if (batch.vertices) batch.vertices->Release();
                if (batch.indices) batch.indices->Release();
            }
        normalMapSubsets.clear();
    }

#endif
    void BUFFER_SPECIFIC::release()
    {
#if USE_NORMAL_MAPPING_3D
        releaseNormalMap();
#endif
        releaseMorph();
        if (pVertexBuffer)
            pVertexBuffer->Release();
        pVertexBuffer = nullptr;

        if (pSkinVertexBuffer)
            pSkinVertexBuffer->Release();
        pSkinVertexBuffer = nullptr;

        if (pIndexBuffer)
            pIndexBuffer->Release();
        pIndexBuffer = nullptr;
        sizeStructVertexInBytes = 0;
    }

    BUFFER_GL::BUFFER_GL() :
        indexStartIB(nullptr),
        indexCountIB(nullptr),
        vertexStartVB(nullptr),
        vertexCountVB(nullptr),
        sizeOfArrayVertex(0),
        fvf(FVF_PROVIDE_BY_ENGINE::FVF_POS_UV),
        mode_draw(util::MODE_DRAW_TRIANGLES),
        mode_cull_face(util::CULL_BACK),
        mode_front_face_direction(util::CCW),
        totalSubset(0),
        initializedIndexBuffer(false)
    {
        //we initialize this at the moment (just once)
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
        //we do not delete bs
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->release();
        totalSubset   = 0;
    }

    D3D_VERTEX_CONVERTER::D3D_VERTEX_CONVERTER(const VEC3* _pos, const VEC3* _normal, const VEC2* _uv, unsigned int _size_array) noexcept:
        pos(_pos), normal(_normal), uv(_uv), size_array(_size_array)
    {
        if (pos && uv && normal)
        {
            FVF = FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
        }
        else if (pos && normal)
        {
            FVF = FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR;
        }
        else if (pos && uv)
        {
            FVF = FVF_PROVIDE_BY_ENGINE::FVF_POS_UV;
        }
        else
        {
            FVF = FVF_PROVIDE_BY_ENGINE::FVF_POS;
        }
    }

    void D3D_VERTEX_CONVERTER::copyTod3dVertexBuffer(void* pvertex) const noexcept
    {
        if (pvertex)
        {
            switch (FVF)
            {
                case FVF_PROVIDE_BY_ENGINE::FVF_POS:
                {
                    VEC3* vertex = static_cast<VEC3*>(pvertex);
                    for (unsigned int i = 0; i < size_array; ++i)
                    {
                        vertex[i].x = pos[i].x;
                        vertex[i].y = pos[i].y;
                        vertex[i].z = pos[i].z;
                    }
                }
                break;
                case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR:
                {
                    VERTEX_NORMAL* vertex = static_cast<VERTEX_NORMAL*>(pvertex);
                    for (unsigned int i = 0; i < size_array; ++i)
                    {
                        vertex[i].x = pos[i].x;
                        vertex[i].y = pos[i].y;
                        vertex[i].z = pos[i].z;
                        vertex[i].nx = normal[i].x;
                        vertex[i].ny = normal[i].y;
                        vertex[i].nz = normal[i].z;
                    }
                }
                break;
                case FVF_PROVIDE_BY_ENGINE::FVF_POS_UV:
                {
                    VERTEX_UV* vertex = static_cast<VERTEX_UV*>(pvertex);
                    for (unsigned int i = 0; i < size_array; ++i)
                    {
                        vertex[i].x = pos[i].x;
                        vertex[i].y = pos[i].y;
                        vertex[i].z = pos[i].z;
                        vertex[i].u = uv[i].x;
                        vertex[i].v = uv[i].y;
                    }
                }
                break;
                case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV:
                {
                    VERTEX_NORMAL_UV* vertex = static_cast<VERTEX_NORMAL_UV*>(pvertex);
                    for (unsigned int i = 0; i < size_array; ++i)
                    {
                        vertex[i].x = pos[i].x;
                        vertex[i].y = pos[i].y;
                        vertex[i].z = pos[i].z;
                        vertex[i].nx = normal[i].x;
                        vertex[i].ny = normal[i].y;
                        vertex[i].nz = normal[i].z;
                        vertex[i].u = uv[i].x;
                        vertex[i].v = uv[i].y;
                    }
                }
                break;
            }
        }
    }

    FVF_PROVIDE_BY_ENGINE D3D_VERTEX_CONVERTER::getFVF() const noexcept
    {
        return FVF;
    }

    DWORD D3D_VERTEX_CONVERTER::get3d3FVF() const
    {
        DWORD d3dFVF = 0;
        switch (this->FVF)
        {
            case FVF_PROVIDE_BY_ENGINE::FVF_POS:
            {
                d3dFVF = (D3DFVF_XYZ);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR:
            {
                d3dFVF = (D3DFVF_XYZ | D3DFVF_NORMAL);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_UV:
            {
                d3dFVF = (D3DFVF_XYZ | D3DFVF_TEX0);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV:
            {
                d3dFVF = (D3DFVF_XYZ | D3DFVF_NORMAL| D3DFVF_TEX0);
            }
            break;
        }
        return d3dFVF;
    }

    uint32_t D3D_VERTEX_CONVERTER::getSizeOfStructureInBytes() const noexcept
    {
        uint32_t sizeStructVertexInBytes = 0;
        switch (this->FVF)
        {
            case FVF_PROVIDE_BY_ENGINE::FVF_POS:
            {
                sizeStructVertexInBytes = sizeof(VEC3);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR:
            {
                sizeStructVertexInBytes = sizeof(VERTEX_NORMAL);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_UV:
            {
                sizeStructVertexInBytes = sizeof(VERTEX_UV);
            }
            break;
            case FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV:
            {
                sizeStructVertexInBytes = sizeof(VERTEX_NORMAL_UV);
            }
            break;
        }
        return sizeStructVertexInBytes;
    }
    
    bool BUFFER_GL::loadBuffer(const VEC3* vertex,
                               const VEC3* normal,
                               const VEC2* uv,
                               const uint32_t sizeOfArrayVertex,
                               const uint32_t totalSubsets,
                               const int* vertexStartSubset,
                               const int* vertexCountSubset,
                               const util::INFO_DRAW_MODE* info_draw_mode,
                               const bool isDynamic)
    {
        this->release();
        if (!vertex || !sizeOfArrayVertex || !totalSubsets || !vertexStartSubset || !vertexCountSubset)
            return false;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        this->initializeVertexBufferControl(totalSubsets, sizeOfArrayVertex, vertexStartSubset, vertexCountSubset, info_draw_mode);
        const D3D_VERTEX_CONVERTER d3d_converter(vertex, normal, uv, sizeOfArrayVertex);
        this->fvf = backendBuffer->FVF = d3d_converter.getFVF();
        const DWORD DFVF = d3d_converter.get3d3FVF();
        backendBuffer->sizeStructVertexInBytes = d3d_converter.getSizeOfStructureInBytes();
        
        // Managed source geometry is readable for Mesh Debug extraction.
        const DWORD bufferUsage = isDynamic ? (D3DUSAGE_DYNAMIC | D3DUSAGE_WRITEONLY) : 0;
        const D3DPOOL d3dPoll = isDynamic ? D3DPOOL_DEFAULT : D3DPOOL_MANAGED;
        if (FAILED(pd3dDevice->CreateVertexBuffer(//Tamanho Do Vertex Buffer (array * sturtura)
            backendBuffer->sizeStructVertexInBytes  * sizeOfArrayVertex,
            bufferUsage, //Usage
            DFVF,//FVF
            d3dPoll,//memory
            &backendBuffer->pVertexBuffer,//IDirect3DVertexBuffer9
            nullptr)))				//Always null
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create VERTEX BUFFER");
            return false;
        }
        void* pvertex = nullptr;
        if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, 0)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
            return false;
        }
        d3d_converter.copyTod3dVertexBuffer(pvertex);
        backendBuffer->pVertexBuffer->Unlock();
        this->totalSubset = totalSubsets;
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
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        this->initializeIndexBufferControl(totalSubsets, sizeOfArrayVertex, indexStartSubset, indexCountSubset, info_draw_mode);
        const D3D_VERTEX_CONVERTER d3d_converter(vertex, normal, uv, sizeOfArrayVertex);
        this->fvf = backendBuffer->FVF = d3d_converter.getFVF();
        const DWORD DFVF = d3d_converter.get3d3FVF();
        backendBuffer->sizeStructVertexInBytes = d3d_converter.getSizeOfStructureInBytes();

        if (FAILED(pd3dDevice->CreateVertexBuffer(//Tamanho Do Vertex Buffer (array * sturtura)
            backendBuffer->sizeStructVertexInBytes * sizeOfArrayVertex,
            0, // Managed source geometry permits read-only extraction.
            DFVF,//FVF
            D3DPOOL_MANAGED,//local memory
            &backendBuffer->pVertexBuffer,//IDirect3DVertexBuffer9
            nullptr)))				//Always null
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create VERTEX BUFFER");
            return false;
        }
        void* pvertex = nullptr;
        if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, 0)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
            return false;
        }
        d3d_converter.copyTod3dVertexBuffer(pvertex);
        backendBuffer->pVertexBuffer->Unlock();

        // index vertex
        UINT sizeIndexBuffer = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            sizeIndexBuffer += static_cast<UINT>(indexCountSubset[i]);
        }
        const UINT sizeIndexBufferInBytes = sizeIndexBuffer * sizeof(uint16_t);

        if (FAILED(pd3dDevice->CreateIndexBuffer(sizeIndexBufferInBytes,
            0,
            D3DFMT_INDEX16,
            D3DPOOL_MANAGED,
            &backendBuffer->pIndexBuffer, nullptr)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create INDEX BUFFER");
            return false;
        }

        int16_t* pIndex = nullptr;
        void** ppIndex = reinterpret_cast<void**>(&pIndex);
        if (FAILED(backendBuffer->pIndexBuffer->Lock(0, 0, ppIndex, 0)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to lock INDEX BUFFER");
            return false;
        }
        memcpy(pIndex, arrayIndices, sizeIndexBufferInBytes);
        backendBuffer->pIndexBuffer->Unlock();

        return true;
    }

    bool BUFFER_GL::loadBufferDynamic(  const uint16_t* arrayIndices,
                                        const unsigned int totalSubsets,
                                        const int* indexStartSubset,
                                        const int* indexCountSubset,
                                        const bool hasNormal,
                                        const bool hasUv,
                                        const util::INFO_DRAW_MODE* info_draw_mode)
    {
        release();
        if ( !arrayIndices || !totalSubsets || !indexStartSubset || !indexCountSubset)
            return false;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        // Find the max vertex count
        // and max size of index buffer
        UINT sizeIndexBuffer = 0;
        uint32_t dynamicVertexCount = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            const int ii = indexStartSubset[i];
            if (ii < 0 || indexCountSubset[i] <= 0)
                return false;
            sizeIndexBuffer += static_cast<UINT>(indexCountSubset[i]);
            for (int j = 0; j < indexCountSubset[i]; ++j)
            {
                const uint16_t indexVertex = arrayIndices[ii + j];
                dynamicVertexCount = std::max<uint32_t>(static_cast<uint32_t>(indexVertex) + 1u,
                                                        dynamicVertexCount);
            }
        }
        if (dynamicVertexCount == 0)
            return false;
        sizeOfArrayVertex = dynamicVertexCount;
        const std::vector<VEC3> vertex(sizeOfArrayVertex);
        const std::vector<VEC3> normal(hasNormal ? sizeOfArrayVertex : 0);
        const std::vector<VEC2> uv(hasUv ? sizeOfArrayVertex : 0);
        this->initializeIndexBufferControl(totalSubsets, sizeOfArrayVertex, indexStartSubset, indexCountSubset, info_draw_mode);
        const D3D_VERTEX_CONVERTER d3d_converter(vertex.data(), hasNormal ? normal.data() : nullptr, hasUv ? uv.data() : nullptr, sizeOfArrayVertex);
        this->fvf = backendBuffer->FVF = d3d_converter.getFVF();
        const DWORD DFVF = d3d_converter.get3d3FVF();
        backendBuffer->sizeStructVertexInBytes = d3d_converter.getSizeOfStructureInBytes();

        // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
        //•	If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
        const DWORD vbUsage = D3DUSAGE_DYNAMIC | D3DUSAGE_WRITEONLY;
        if (FAILED(pd3dDevice->CreateVertexBuffer(//Tamanho Do Vertex Buffer (array * sturtura)
            backendBuffer->sizeStructVertexInBytes * sizeOfArrayVertex,
            vbUsage,
            DFVF,//FVF
            D3DPOOL_DEFAULT,//local memory
            &backendBuffer->pVertexBuffer,//IDirect3DVertexBuffer9
            nullptr)))				//Always null
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create VERTEX BUFFER");
            return false;
        }

        const UINT sizeIndexBufferInBytes = sizeIndexBuffer * sizeof(uint16_t);

        if (FAILED(pd3dDevice->CreateIndexBuffer(sizeIndexBufferInBytes,
            D3DUSAGE_WRITEONLY,
            D3DFMT_INDEX16,
            D3DPOOL_MANAGED,
            &backendBuffer->pIndexBuffer, nullptr)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create INDEX BUFFER");
            return false;
        }

        int16_t* pIndex = nullptr;
        void** ppIndex = reinterpret_cast<void**>(&pIndex);
        if (FAILED(backendBuffer->pIndexBuffer->Lock(0, 0, ppIndex, 0)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to lock INDEX BUFFER");
            return false;
        }
        memcpy(pIndex, arrayIndices, sizeIndexBufferInBytes);
        backendBuffer->pIndexBuffer->Unlock();

        return true;
    }

    bool BUFFER_GL::loadParticleBuffer()
    {
        constexpr uint32_t totalSubset = 1;
        constexpr uint16_t arrayIndices[6] = { 0, 1, 2, 2, 1, 3 };
        constexpr int indexStartSubset = 0;
        constexpr int indexCountSubset = sizeof(arrayIndices) / sizeof(uint16_t);
        constexpr bool hasNormal       = false;
        constexpr bool hasUv           = true;
        return loadBufferDynamic(arrayIndices, totalSubset, &indexStartSubset, &indexCountSubset, hasNormal, hasUv, nullptr);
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
        if (!backendBuffer || !backendBuffer->pVertexBuffer || backendBuffer->sizeStructVertexInBytes == 0)
            return false;
#if USE_NORMAL_MAPPING_3D
        normal_map::discardSource(this);
        backendBuffer->releaseNormalMap();
#endif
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
        }
        const D3D_VERTEX_CONVERTER d3d_converter(vertex, normal, uv, this->sizeOfArrayVertex);
        if (d3d_converter.getSizeOfStructureInBytes() != backendBuffer->sizeStructVertexInBytes)
            return false;
        void* pvertex = nullptr;
        if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
            return false;
        }
        d3d_converter.copyTod3dVertexBuffer(pvertex);
        backendBuffer->pVertexBuffer->Unlock();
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
                ERROR_LOG("max size 255!");
                return false;
            }
            if (isThereVarIntoLsVars(nameVar))
            {
                ERROR_LOG("Variable [%s] already exist.", nameVar);
                return false;
            }
            auto var       = new VAR_SHADER(std::string(nameVar), typeVar, isPS);
            
            if (var->ptrHandleVar == nullptr)
            {
                ERROR_LOG("Not initialized ptrHandleVar: '%s' into shader HLSL! \"", nameVar);
                delete var;
                return true;
            }
            const D3D_PS_VS* d3dPsVs = static_cast<const D3D_PS_VS*>(ptrShaderSpecific);
            D3DXHANDLE* pHandleVar = static_cast<D3DXHANDLE*>(var->ptrHandleVar);
            if (isPS)
            {
                *pHandleVar = d3dPsVs->constantTablePS->GetConstantByName(nullptr, nameVar);
            }
            else
            {
                *pHandleVar = d3dPsVs->constantTableVS->GetConstantByName(nullptr, nameVar);
            }
            
            if (*pHandleVar == nullptr)
            {
                ERROR_LOG("Not found variable: '%s' into shader HLSL! \"", nameVar);
                delete var;
                return true;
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

    void BASE_SHADER::update(void * ptrShaderSpecific) const
    {
        const D3D_PS_VS* d3dPsVs = static_cast<const D3D_PS_VS*>(ptrShaderSpecific);
        if (d3dPsVs->pd3dPixelShader == nullptr && d3dPsVs->pd3dVertexShader == nullptr) // simple check
            return;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        const std::vector<VAR_SHADER *>::size_type s = lsVar.size();
        for (std::vector<VAR_SHADER *>::size_type i = 0; i < s; ++i)
        {
            VAR_SHADER *var = lsVar[i];
            if (var)
            {
                D3DXHANDLE* pHandleVar            = static_cast<D3DXHANDLE*>(var->ptrHandleVar);
                ID3DXConstantTable* constantTable = var->isPS ? d3dPsVs->constantTablePS : d3dPsVs->constantTableVS;
                switch (var->typeVar)
                {
                    // Uniform
                    case VAR_FLOAT: { constantTable->SetFloat(pd3dDevice, *pHandleVar, var->current[0]); }
                    break;
                    case VAR_INT: { constantTable->SetInt(pd3dDevice, *pHandleVar, var->getCurrentInt()); }
                    break;
                    case VAR_VECTOR2:{ constantTable->SetFloatArray(pd3dDevice, *pHandleVar, var->current, 2); }
                    break;
                    case VAR_COLOR_RGB:
                    case VAR_VECTOR: { constantTable->SetFloatArray(pd3dDevice, *pHandleVar, var->current, 3); }
                    break;
                    case VAR_COLOR_RGBA: { constantTable->SetFloatArray(pd3dDevice, *pHandleVar, var->current, 4); }
                    break;
                    default: {}
                    break;
                }
            }
        }
    }

    D3D_PS_VS::D3D_PS_VS() noexcept :
        pd3dPixelShader(nullptr),
        pd3dVertexShader(nullptr),
        constantTablePS(nullptr),
        constantTableVS(nullptr),
        mvpMatrixHandle(nullptr),
        mvMatrixHandle(nullptr),
        bonePaletteHandle(nullptr),
        morphWeightsHandle(nullptr),
        morphTextureBlendWeightHandle(nullptr),
        morphTargetCount(0),
        morphActive(false),
        morphTextureBlendActive(false),
        skeletalPaletteSize(0),
        skeletalMethod(SKELETAL_SHADER_METHOD::NONE),
        samplerHandle0(nullptr),
        samplerHandle1(nullptr),
        samplerHandle2(nullptr)
    {
    }

    D3D_PS_VS::~D3D_PS_VS()
    {
        release();
    }

    void D3D_PS_VS::release() noexcept
    {
#if USE_NORMAL_MAPPING_3D
        if (normalMapDeclaration) normalMapDeclaration->Release();
        if (zeroTangentBuffer) zeroTangentBuffer->Release();
        normalMapDeclaration = nullptr;
        zeroTangentBuffer = nullptr;
        normalMapSettings = nullptr;
#endif
        if (pd3dPixelShader)
        {
            pd3dPixelShader->Release();
            pd3dPixelShader = nullptr;
        }
        if (pd3dVertexShader)
        {
            pd3dVertexShader->Release();
            pd3dVertexShader = nullptr;
        }
        if (constantTablePS)
        {
            constantTablePS->Release();
            constantTablePS = nullptr;
        }
        if (constantTableVS)
        {
            constantTableVS->Release();
            constantTableVS = nullptr;
        }

        mvpMatrixHandle = nullptr;
        mvMatrixHandle  = nullptr;
        bonePaletteHandle = nullptr;
        morphWeightsHandle = nullptr;
        morphTextureBlendWeightHandle = nullptr;
        morphTargetCount = 0;
        morphActive = false;
        morphTextureBlendActive = false;
        skeletalPaletteSize = 0;
        skeletalMethod = SKELETAL_SHADER_METHOD::NONE;
        samplerHandle0  = nullptr;
        samplerHandle1  = nullptr;
        samplerHandle2  = nullptr;
    }

    SHADER::SHADER() : 
        pShader(nullptr),
        vShader(nullptr)
    {
        setBackendShaderSpecific(new D3D_PS_VS());
    }

    SHADER::~SHADER()
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        // Deleting a void* pointer directly in C++ is undefined behavior and should be avoided. 
        delete static_cast<D3D_PS_VS*>(backendShaderSpecific);
        setBackendShaderSpecific(nullptr);
    }

    void SHADER::onRestore()
    {
        resetNormalMappingVariant();
        void *backendShaderSpecific = getBackendShaderSpecific();
        static_cast<D3D_PS_VS*>(backendShaderSpecific)->release();
        this->pShader = nullptr;
        this->vShader = nullptr;
    }

    void SHADER::clearDefaultProgramCache() noexcept
    {
        auto &cache = getDefaultProgramCacheD3D9();
        for (auto &kv : cache)
        {
            DefaultProgramCacheEntryD3D9 &entry = kv.second;
            if (entry.pd3dPixelShader)  entry.pd3dPixelShader->Release();
            if (entry.pd3dVertexShader) entry.pd3dVertexShader->Release();
            if (entry.constantTablePS)  entry.constantTablePS->Release();
            if (entry.constantTableVS)  entry.constantTableVS->Release();
        }
        cache.clear();
    }

    void SHADER::releaseShader()
    {
        resetNormalMappingVariant();
        void *backendShaderSpecific = getBackendShaderSpecific();
        static_cast<D3D_PS_VS*>(backendShaderSpecific)->release();
        this->pShader         = nullptr;
        this->vShader         = nullptr;
    }

#if USE_NORMAL_MAPPING_3D
    static bool initializeNormalMappingD3D9(D3D_PS_VS *shader)
    {
        if (!shader->constantTablePS) return false;
        D3D_PS_VS resources;
        auto *device = DEVICE::getInstance()->getSpecificContextDevice()->pd3dDevice;
        const D3DVERTEXELEMENT9 elements[] = {
            {0,0,D3DDECLTYPE_FLOAT3,D3DDECLMETHOD_DEFAULT,D3DDECLUSAGE_POSITION,0},
            {0,12,D3DDECLTYPE_FLOAT3,D3DDECLMETHOD_DEFAULT,D3DDECLUSAGE_NORMAL,0},
            {0,24,D3DDECLTYPE_FLOAT2,D3DDECLMETHOD_DEFAULT,D3DDECLUSAGE_TEXCOORD,0},
            {1,0,D3DDECLTYPE_FLOAT4,D3DDECLMETHOD_DEFAULT,D3DDECLUSAGE_TANGENT,0},
            D3DDECL_END()
        };
        if (FAILED(device->CreateVertexDeclaration(elements,&resources.normalMapDeclaration)) ||
            FAILED(device->CreateVertexBuffer(16,D3DUSAGE_WRITEONLY,0,D3DPOOL_MANAGED,&resources.zeroTangentBuffer,nullptr)))
            return false;
        void *data = nullptr;
        if (FAILED(resources.zeroTangentBuffer->Lock(0,0,&data,0))) return false;
        memset(data,0,16);
        if (FAILED(resources.zeroTangentBuffer->Unlock())) return false;
        shader->normalMapSettings = shader->constantTablePS->GetConstantByName(nullptr,"NormalMapSettings");
        if (!shader->normalMapSettings) return false;
        shader->normalMapDeclaration = resources.normalMapDeclaration;
        shader->zeroTangentBuffer = resources.zeroTangentBuffer;
        resources.normalMapDeclaration = nullptr;
        resources.zeroTangentBuffer = nullptr;
        return true;
    }

#endif
    bool SHADER::compileBackend(mbm::BASE_SHADER *ptrPshader, mbm::BASE_SHADER *ptrVshader,
                               mbm::FVF_PROVIDE_BY_ENGINE fvf, const uint32_t skeletalPaletteSize,
                               const SKELETAL_SHADER_METHOD skeletalMethod,
                               const uint32_t morphTargetCount, const uint32_t morphTextureWidth,
                               const uint32_t morphTextureHeight, const uint32_t morphRowsPerTarget,
                               const bool morphHasNormals,
                               const bool morphTextureBlend)
    {
        if (fvf == FVF_PROVIDE_BY_ENGINE::FVF_NONE)
            return false;
        this->pShader             = ptrPshader;
        this->vShader             = ptrVshader;
        if (skeletalPaletteSize > 0 && ptrVshader != nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "canonical DirectX9 skinning does not support a custom vertex shader");
            return false;
        }
        const bool hasNormal = (fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR || fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV);
        const bool hasUV = (fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_UV || fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV);
        const bool usesMorph = morphTargetCount > 0 && morphTextureWidth > 0 &&
            morphTextureHeight > 0 && morphRowsPerTarget > 0;
        const bool usesMorphNormals = usesMorph && morphHasNormals && hasNormal;
        if (usesMorph && ptrVshader != nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "canonical DirectX9 morph does not support a custom vertex shader");
            return false;
        }
        if (morphTextureBlend && (!hasUV || ptrPshader || ptrVshader))
            return false;
        const bool useReservedLightScaffolding = this->shouldCompileReservedLightDefault() ||
            (ptrPshader && ptrPshader->fileName == "lit textured.ps");
        auto *context = DEVICE::getInstance()->getSpecificContextDevice();
#if USE_NORMAL_MAPPING_3D
        D3DCAPS9 caps = {};
        const bool supportsNormalMapping = SUCCEEDED(context->pd3dDevice->GetDeviceCaps(&caps)) &&
            caps.VertexShaderVersion >= D3DVS_VERSION(3,0) && caps.PixelShaderVersion >= D3DPS_VERSION(3,0) &&
            strcmp(getVSVersion(),"vs_3_0") == 0 && strcmp(getPSVersion(),"ps_3_0") == 0;
        const bool wantsNormalMapping = usesNormalMappingVariant() && !ptrVshader && skeletalPaletteSize == 0 && hasNormal && hasUV &&
            useDefaultVSWhenNoShader() && (ptrPshader || useDefaultPSWhenNoShader()) &&
            useReservedLightScaffolding && (!ptrPshader || ptrPshader->fileName == "lit textured.ps");
        const bool usesNormalMapping = wantsNormalMapping && supportsNormalMapping;
        if (wantsNormalMapping && !supportsNormalMapping && !context->normalMapUnsupportedReported)
        {
            INFO_LOG("DirectX9 static normal mapping requires vs_3_0/ps_3_0; retaining geometric-normal lighting");
            context->normalMapUnsupportedReported = true;
        }

#else
        constexpr bool usesNormalMapping = false;
#endif
        void *backendShaderSpecific = getBackendShaderSpecific();
        D3D_PS_VS *d3dPsVs = static_cast<D3D_PS_VS *>(backendShaderSpecific);
        d3dPsVs->release();
        d3dPsVs->skeletalPaletteSize = skeletalPaletteSize;
        d3dPsVs->skeletalMethod = skeletalPaletteSize > 0 ? skeletalMethod : SKELETAL_SHADER_METHOD::NONE;

        // Fast path: an earlier instance already compiled+linked this exact (fvf,
        // useReservedLightScaffolding) combination -- every placement of the same mesh type after
        // the first hits this branch, skipping HLSL source generation and the real
        // D3DXCompileShader/CreatePixelShader/CreateVertexShader calls entirely.
        if (!usesMorph && !morphTextureBlend && this->usesPureDefaultShaderPair())
        {
            const uint64_t key = makeDefaultProgramCacheKeyD3D9(
                fvf, useReservedLightScaffolding, skeletalPaletteSize, d3dPsVs->skeletalMethod, usesNormalMapping);
            auto &cache = getDefaultProgramCacheD3D9();
            const auto found = cache.find(key);
            if (found != cache.end())
            {
                const DefaultProgramCacheEntryD3D9 &entry = found->second;
                if (entry.pd3dPixelShader)  entry.pd3dPixelShader->AddRef();
                if (entry.pd3dVertexShader) entry.pd3dVertexShader->AddRef();
                if (entry.constantTablePS)  entry.constantTablePS->AddRef();
                if (entry.constantTableVS)  entry.constantTableVS->AddRef();
                d3dPsVs->pd3dPixelShader  = entry.pd3dPixelShader;
                d3dPsVs->pd3dVertexShader = entry.pd3dVertexShader;
                d3dPsVs->constantTablePS  = entry.constantTablePS;
                d3dPsVs->constantTableVS  = entry.constantTableVS;
                d3dPsVs->mvpMatrixHandle  = entry.mvpMatrixHandle;
                d3dPsVs->mvMatrixHandle   = entry.mvMatrixHandle;
                d3dPsVs->bonePaletteHandle = entry.bonePaletteHandle;
                d3dPsVs->skeletalPaletteSize = entry.skeletalPaletteSize;
                d3dPsVs->skeletalMethod = entry.skeletalMethod;
                d3dPsVs->samplerHandle0   = entry.samplerHandle0;
                d3dPsVs->samplerHandle1   = entry.samplerHandle1;
                d3dPsVs->samplerHandle2   = entry.samplerHandle2;
#if USE_NORMAL_MAPPING_3D
                return !usesNormalMapping || initializeNormalMappingD3D9(d3dPsVs);
#else
                return true;
#endif
            }
        }

        const char *textureDiffuseName =
            getTextureRoleShaderName(TEXTURE_ROLE_DIFFUSE, SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);
        const char *textureNormalName =
            getTextureRoleShaderName(TEXTURE_ROLE_NORMAL, SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);

        std::string defaultCodePs;
        const std::string supportedMaxLights = std::to_string(DEFAULT_SUPPORTED_MAX_LIGHTS);
        if (hasUV)
        {
            defaultCodePs = "sampler2D ";
            defaultCodePs += textureDiffuseName;
            defaultCodePs += " : register(s0);";
            if (morphTextureBlend)
                defaultCodePs += "sampler2D MorphTextureTarget : register(s7);float MorphTextureBlendWeight;";
            defaultCodePs += "float4 main(float2 texCoord : TEXCOORD0";
            if (useReservedLightScaffolding)
            {
                defaultCodePs = "";
                defaultCodePs += "int LightEnabled;"
                    "int LightMode;"
                    "int HasNormalMap;"
                    "float4 AmbientColor;"
                    "float3 LightDirectionView;"
                    "float4 LightColor[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];";
                defaultCodePs += "float4 MaterialDiffuse;"
                    "float4 MaterialAmbient;"
                    "float4 MaterialSpecular;"
                    "float4 MaterialEmissive;"
                    "float MaterialPower;"
                    "float3 LightPositionView[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "float LightRadius[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "int LightCount;";
                if (hasNormal)
                    defaultCodePs += "float4 DirectionalColor;";
                defaultCodePs += "sampler2D ";
                defaultCodePs += textureDiffuseName;
                defaultCodePs += " : register(s0);"
                    "sampler2D ";
                defaultCodePs += textureNormalName;
                defaultCodePs += " : register(s2);";
                if (morphTextureBlend)
                    defaultCodePs += "sampler2D MorphTextureTarget : register(s7);float MorphTextureBlendWeight;";
                defaultCodePs += "float4 main(";
                if (hasNormal)
                {
                    defaultCodePs += "float2 texCoord : TEXCOORD0, float3 normalViewIn : TEXCOORD1, float3 positionViewIn : TEXCOORD2";
                }
                else
                {
                    defaultCodePs += "float2 texCoord : TEXCOORD0, float3 positionViewIn : TEXCOORD1";
                }
                defaultCodePs += ") : COLOR"
                    "{ float4 texColor = tex2D(";
                defaultCodePs += textureDiffuseName;
                defaultCodePs += ", texCoord);";
                if (morphTextureBlend)
                    defaultCodePs += " texColor=lerp(texColor,tex2D(MorphTextureTarget,texCoord),saturate(MorphTextureBlendWeight));";
                defaultCodePs += " if (LightEnabled == 0 || LightMode == 0) return texColor;"
                    " float3 base = texColor.rgb * MaterialDiffuse.rgb;"
                    " float3 light = AmbientColor.rgb * MaterialAmbient.rgb;"
                    " float3 specular = float3(0, 0, 0);";
                if (hasNormal)
                {
                    // LightMode == 1 (3D): directional (DirectionalColor, independent of the point-light
                    // array below so the two don't clobber each other) combined with any selected point
                    // lights, in one pass. LightMode == 2 (2D) falls through to the pre-existing,
                    // untouched point-only block below via the dangling "else".
                    defaultCodePs += " if (LightMode == 1) {"
                        "  float3 normalView = normalize(normalViewIn);"
                        "  float3 viewDir = normalize(-positionViewIn);"
                        "  float3 lightTravel = normalize(LightDirectionView);"
                        "  float diffuse = max(dot(normalView, -lightTravel), 0);"
                        "  light += DirectionalColor.rgb * diffuse;"
                        "  if (diffuse > 0.0f && MaterialPower > 0.0f) {"
                        "   float3 lightDir = normalize(-lightTravel);"
                        "   float3 halfDir = normalize(lightDir + viewDir);"
                        "   float spec = pow(max(dot(normalView, halfDir), 0), MaterialPower);"
                        "   specular += DirectionalColor.rgb * MaterialSpecular.rgb * spec;"
                        "  }"
                        "  for (int i = 0; i < ";
                    defaultCodePs += supportedMaxLights;
                    defaultCodePs += "; ++i) {"
                        "   if (i >= LightCount) break;"
                        "   float3 toLight = LightPositionView[i] - positionViewIn;"
                        "   float dist = length(toLight);"
                        "   if (LightRadius[i] > 0.0001f) {"
                        "    float3 pLightDir = toLight / max(dist, 0.0001f);"
                        "    float pDiffuse = max(dot(normalView, pLightDir), 0);"
                        "    float attenuation = 1.0f - saturate(dist / LightRadius[i]);"
                        "    attenuation *= attenuation;"
                        "    light += LightColor[i].rgb * pDiffuse * attenuation;"
                        "    if (pDiffuse > 0.0f && MaterialPower > 0.0f) {"
                        "     float3 pHalfDir = normalize(pLightDir + viewDir);"
                        "     float pSpec = pow(max(dot(normalView, pHalfDir), 0), MaterialPower);"
                        "     specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;"
                        "    }"
                        "   }"
                        "  }"
                        " } else ";
                }
                else
                {
                    defaultCodePs += " if (LightMode == 2) ";
                }
                defaultCodePs += "{"
                    "  float3 normalView = float3(0, 0, 1);"
                    "  if (HasNormalMap != 0) normalView = normalize((tex2D(";
                defaultCodePs += textureNormalName;
                defaultCodePs += ", texCoord).xyz * 2.0f) - 1.0f);"
                    "  for (int i = 0; i < ";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "; ++i) {"
                    "   if (i >= LightCount) break;"
                    "   float3 toLight = LightPositionView[i] - positionViewIn;"
                    "   float dist = length(toLight);"
                    "   if (LightRadius[i] > 0.0001f) {"
                    "    float3 lightDir = toLight / max(dist, 0.0001f);"
                    "    float diffuse = HasNormalMap != 0 ? max(dot(normalView, lightDir), 0) : 1.0f;"
                    "    float attenuation = 1.0f - saturate(dist / LightRadius[i]);"
                    "    attenuation *= attenuation;"
                    "    light += LightColor[i].rgb * diffuse * attenuation;"
                    "    if (diffuse > 0.0f && MaterialPower > 0.0f) {"
                    "     float3 viewDir = normalize(-positionViewIn);"
                    "     float3 halfDir = normalize(lightDir + viewDir);"
                    "     float spec = pow(max(dot(normalView, halfDir), 0), MaterialPower);"
                    "     specular += LightColor[i].rgb * MaterialSpecular.rgb * spec * attenuation;"
                    "    }"
                    "   }"
                    "  }"
                    " }"
                    " float3 litColor = saturate((base * saturate(light)) + MaterialEmissive.rgb + specular);"
                    " return float4(litColor, texColor.a * MaterialDiffuse.a);";
                defaultCodePs += " }";
            }
            else
            {
                if (morphTextureBlend)
                {
                    defaultCodePs += ") : COLOR{float4 sourceColor=tex2D(";
                    defaultCodePs += textureDiffuseName;
                    defaultCodePs += ",texCoord);float4 targetColor=tex2D(MorphTextureTarget,texCoord);"
                        "return lerp(sourceColor,targetColor,saturate(MorphTextureBlendWeight));}";
                }
                else
                {
                    defaultCodePs += ") : COLOR{ return tex2D(";
                    defaultCodePs += textureDiffuseName;
                    defaultCodePs += ", texCoord); }";
                }
            }
        }
        else
        {
            defaultCodePs = "";
            if (hasNormal && useReservedLightScaffolding)
            {
                defaultCodePs += "int LightEnabled;"
                    "int LightMode;"
                    "float4 AmbientColor;"
                    "float3 LightDirectionView;"
                    "float4 DirectionalColor;"
                    "float3 LightPositionView[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "float LightRadius[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "float4 LightColor[";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "];"
                    "int LightCount;"
                    "float4 MaterialDiffuse;"
                    "float4 MaterialAmbient;"
                    "float4 MaterialSpecular;"
                    "float4 MaterialEmissive;"
                    "float MaterialPower;";
            }
            defaultCodePs += "float4 main(";
            if (hasNormal && useReservedLightScaffolding)
            {
                defaultCodePs += "float3 normalViewIn : TEXCOORD1, float3 positionViewIn : TEXCOORD2";
            }
            defaultCodePs += ") : COLOR"
                "{ float4 baseColor = float4(1,1,1,1);";
            if (hasNormal && useReservedLightScaffolding)
            {
                defaultCodePs += " if (LightEnabled == 0 || LightMode == 0) return baseColor;"
                    " float3 normalView = normalize(normalViewIn);"
                    " float3 viewDir = normalize(-positionViewIn);"
                    " float3 lightTravel = normalize(LightDirectionView);"
                    " float diffuse = max(dot(normalView, -lightTravel), 0);"
                    " float3 base = MaterialDiffuse.rgb;"
                    " float3 light = (AmbientColor.rgb * MaterialAmbient.rgb) + (DirectionalColor.rgb * diffuse);"
                    " float3 specular = float3(0, 0, 0);"
                    " if (diffuse > 0.0f && MaterialPower > 0.0f) {"
                    "  float3 lightDir = normalize(-lightTravel);"
                    "  float3 halfDir = normalize(lightDir + viewDir);"
                    "  float spec = pow(max(dot(normalView, halfDir), 0), MaterialPower);"
                    "  specular = DirectionalColor.rgb * MaterialSpecular.rgb * spec;"
                    " }"
                    " for (int i = 0; i < ";
                defaultCodePs += supportedMaxLights;
                defaultCodePs += "; ++i) {"
                    "  if (i >= LightCount) break;"
                    "  float3 toLight = LightPositionView[i] - positionViewIn;"
                    "  float dist = length(toLight);"
                    "  if (LightRadius[i] > 0.0001f) {"
                    "   float3 pLightDir = toLight / max(dist, 0.0001f);"
                    "   float pDiffuse = max(dot(normalView, pLightDir), 0);"
                    "   float attenuation = 1.0f - saturate(dist / LightRadius[i]);"
                    "   attenuation *= attenuation;"
                    "   light += LightColor[i].rgb * pDiffuse * attenuation;"
                    "   if (pDiffuse > 0.0f && MaterialPower > 0.0f) {"
                    "    float3 pHalfDir = normalize(pLightDir + viewDir);"
                    "    float pSpec = pow(max(dot(normalView, pHalfDir), 0), MaterialPower);"
                    "    specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;"
                    "   }"
                    "  }"
                    " }"
                    " float3 litColor = saturate((base * saturate(light)) + MaterialEmissive.rgb + specular);"
                    " return float4(litColor, MaterialDiffuse.a);";
            }
            else
            {
                defaultCodePs += " return baseColor;";
            }
            defaultCodePs += " }";
        }

        std::string defaultCodeVs = "float4x4 mvpMatrix : register(c0);";
        if ((hasNormal && useReservedLightScaffolding) || (hasUV && useReservedLightScaffolding)) defaultCodeVs += "float4x4 mvMatrix;";
        if (skeletalPaletteSize > 0)
            skeletal::appendDirectX9SkeletalFunctions(defaultCodeVs, skeletalPaletteSize, skeletalMethod);
        if (usesMorph)
            skeletal::appendDirectXMorphFunctions(defaultCodeVs, morphTargetCount,
                                                         morphTextureWidth, morphTextureHeight,
                                                         morphRowsPerTarget, usesMorphNormals);
        defaultCodeVs +=
            "struct VS_INPUT { float4 position : POSITION;";
        if (hasNormal) defaultCodeVs += " float3 normal : NORMAL;";
        if (hasUV) defaultCodeVs += " float2 texCoord : TEXCOORD0;";
        if (usesMorph) defaultCodeVs += " float morphVertexId : TEXCOORD1;";
        if (usesNormalMapping) defaultCodeVs += " float4 tangent : TANGENT0;";
        if (skeletalPaletteSize > 0)
            defaultCodeVs += " float4 boneIndices : BLENDINDICES0; float4 boneWeights : BLENDWEIGHT0;";
        defaultCodeVs += " };"
            "struct VS_OUTPUT { float4 position : POSITION;";
        if (hasUV) defaultCodeVs += " float2 texCoord : TEXCOORD0;";
        if (hasNormal && useReservedLightScaffolding) defaultCodeVs += " float3 normalView : TEXCOORD1;";
        if (hasNormal && useReservedLightScaffolding) defaultCodeVs += " float3 positionView : TEXCOORD2;";
        else if (hasUV && useReservedLightScaffolding) defaultCodeVs += " float3 positionView : TEXCOORD1;";
        if (usesNormalMapping) defaultCodeVs += "float4 tangentView : TEXCOORD3;";
        defaultCodeVs += " };"
            "VS_OUTPUT main(VS_INPUT input)"
            "{ VS_OUTPUT output;";
        if (usesMorph)
        {
            defaultCodeVs += "float4 morphPosition=input.position;";
            if (hasNormal)
                defaultCodeVs += "float3 morphNormal=input.normal;";
            defaultCodeVs += "applyMorph(morphPosition";
            if (usesMorphNormals)
                defaultCodeVs += ",morphNormal";
            defaultCodeVs += ",input.morphVertexId);";
        }
        if (skeletalPaletteSize > 0)
            skeletal::appendDirectX9SkeletalDeformation(defaultCodeVs, skeletalMethod,
                                                         hasNormal && useReservedLightScaffolding,
                                                         usesMorph ? "morphPosition" : "input.position",
                                                         usesMorph ? "morphNormal" : "input.normal");
        else
            defaultCodeVs += usesMorph ? " float4 skinnedPosition=morphPosition;" :
                " float4 skinnedPosition=input.position;";
        defaultCodeVs += " output.position = mul(skinnedPosition, mvpMatrix);";
        if (hasUV) defaultCodeVs += " output.texCoord = input.texCoord;";
        if (hasNormal && useReservedLightScaffolding)
            defaultCodeVs += skeletalPaletteSize > 0
                ? " output.normalView = mul(float4(skinnedNormal,0),mvMatrix).xyz;"
                : (usesMorph ? " output.normalView = mul(float4(morphNormal,0),mvMatrix).xyz;" :
                   " output.normalView = mul(float4(input.normal,0),mvMatrix).xyz;");
        if (hasUV && useReservedLightScaffolding) defaultCodeVs += " output.positionView = mul(skinnedPosition, mvMatrix).xyz;";
        if (usesNormalMapping)
            defaultCodeVs += R"HLSL(
                float3x3 m = (float3x3)mvMatrix;
                float3 c0 = cross(m[1],m[2]), c1 = cross(m[2],m[0]), c2 = cross(m[0],m[1]);
                float det = dot(m[0],c0);
                output.tangentView = float4(mul(input.tangent.xyz,m),input.tangent.w*sign(det));
                output.normalView = abs(det) > 0.00000001
                    ? mul(input.normal,float3x3(c0,c1,c2))/det : input.normal;
            )HLSL";
#if USE_NORMAL_MAPPING_3D
        if (!usesNormalMapping && supportsNormalMapping && !ptrVshader && skeletalPaletteSize == 0 &&
            hasNormal && hasUV && useReservedLightScaffolding)
            defaultCodeVs += R"HLSL(
                float3x3 m = (float3x3)mvMatrix;
                float3 c0=cross(m[1],m[2]), c1=cross(m[2],m[0]), c2=cross(m[0],m[1]);
                float det=dot(m[0],c0);
                output.normalView=abs(det)>0.00000001 ? mul(input.normal,float3x3(c0,c1,c2))/det : input.normal;
            )HLSL";
#endif
        defaultCodeVs += " return output; }";

        constexpr const char* mainFunction = "main";
        const char* versionPS        = getPSVersion();
        const char* versionVS       = getVSVersion();
        ID3DXBuffer* bufferPS       = nullptr;
        ID3DXBuffer* bufferVS       = nullptr;
        ID3DXBuffer* errorBuffer    = nullptr;
        struct RELEASE_COMPILE_BUFFERS
        {
            ID3DXBuffer *&ps, *&vs, *&errors;
            ~RELEASE_COMPILE_BUFFERS()
            {
                if (ps) ps->Release();
                if (vs) vs->Release();
                if (errors) errors->Release();
            }
        } releaseCompileBuffers{bufferPS,bufferVS,errorBuffer};

        std::string effectivePixelCode = ptrPshader ? this->pShader->getCode() : defaultCodePs;
        if (usesNormalMapping)
        {
            const std::string from = "normalize(normalViewIn)";
            const auto normalAt = effectivePixelCode.find(from);
            const auto mainAt = effectivePixelCode.find("float4 main(");
            if (normalAt == std::string::npos || mainAt == std::string::npos) return false;
            effectivePixelCode.replace(normalAt,from.size(),"mbmMappedNormal(normalViewIn,tangentViewIn,texCoord)");
            const auto close = effectivePixelCode.find(')',mainAt);
            effectivePixelCode.insert(close,", float4 tangentViewIn : TEXCOORD3");
            effectivePixelCode.insert(mainAt,normal_map::fragmentHlsl9());
        }
        const char* codePS = effectivePixelCode.c_str();
        const char* codeVS = ptrVshader ? this->vShader->getCode() : defaultCodeVs.c_str();
        const int sizeOfCodePS = strlen(codePS);
        const int sizeOfCodeVS = strlen(codeVS);
        const std::string combinedShaderCode = std::string(codePS) + codeVS;
        const SHADER_TEXTURE_NAMING textureNaming =
            detectShaderTextureNamingProfile(combinedShaderCode.c_str());
#if defined _DEBUG
        constexpr DWORD flag = D3DXSHADER_DEBUG;
#else
        constexpr DWORD flag = D3DXSHADER_SKIPVALIDATION;
#endif
        if (ptrPshader || (ptrPshader == nullptr && useDefaultPSWhenNoShader()))
        {
            if (FAILED(D3DXCompileShader(codePS, sizeOfCodePS, 0, 0, mainFunction, versionPS, flag, &bufferPS, &errorBuffer, &d3dPsVs->constantTablePS)))
            {
                ERROR_AT(__LINE__, __FILE__, "error on load pixel shader:\n [%s]",
                         errorBuffer ? static_cast<const char*>(errorBuffer->GetBufferPointer()) : "no compiler diagnostic");
                pShader = nullptr;
                return false;
            }
        }
        if (errorBuffer) { errorBuffer->Release(); errorBuffer = nullptr; }
        if (ptrVshader || (ptrVshader == nullptr && useDefaultVSWhenNoShader()))
        {
            if (FAILED(D3DXCompileShader(codeVS, sizeOfCodeVS, 0, 0, mainFunction, versionVS, flag, &bufferVS, &errorBuffer, &d3dPsVs->constantTableVS)))
            {
                ERROR_AT(__LINE__, __FILE__, "error on load vertex shader:\n [%s]",
                         errorBuffer ? static_cast<const char*>(errorBuffer->GetBufferPointer()) : "no compiler diagnostic");
                pShader = nullptr;
                return false;
            }
        }
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;

        if (d3dPsVs->pd3dPixelShader)
        {
            d3dPsVs->pd3dPixelShader->Release();
            d3dPsVs->pd3dPixelShader = nullptr;
        }
        if (d3dPsVs->pd3dVertexShader)
        {
            d3dPsVs->pd3dVertexShader->Release();
            d3dPsVs->pd3dVertexShader = nullptr;
        }

        if (bufferPS && FAILED(pd3dDevice->CreatePixelShader(static_cast<DWORD*>(bufferPS->GetBufferPointer()), &d3dPsVs->pd3dPixelShader)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create DirectX9 pixel shader (%s)",versionPS);
            return false;
        }
        if (bufferVS && FAILED(pd3dDevice->CreateVertexShader(static_cast<DWORD*>(bufferVS->GetBufferPointer()), &d3dPsVs->pd3dVertexShader)))
        {
            ERROR_AT(__LINE__, __FILE__, "failed to create DirectX9 vertex shader (%s)",versionVS);
            return false;
        }
        if (d3dPsVs->constantTablePS)
        {
            d3dPsVs->constantTablePS->SetDefaults(pd3dDevice);
            if (shaderCodeDeclaresTextureRole(combinedShaderCode.c_str(), TEXTURE_ROLE_DIFFUSE, textureNaming))
            {
                d3dPsVs->samplerHandle0 = d3dPsVs->constantTablePS->GetConstantByName(
                    nullptr, getTextureRoleShaderName(TEXTURE_ROLE_DIFFUSE, textureNaming));
            }
            if (shaderCodeDeclaresTextureRole(combinedShaderCode.c_str(), TEXTURE_ROLE_ANIMATION_EFFECT, textureNaming))
            {
                d3dPsVs->samplerHandle1 = d3dPsVs->constantTablePS->GetConstantByName(
                    nullptr, getTextureRoleShaderName(TEXTURE_ROLE_ANIMATION_EFFECT, textureNaming));
            }
            if (shaderCodeDeclaresTextureRole(combinedShaderCode.c_str(), TEXTURE_ROLE_NORMAL, textureNaming))
            {
                d3dPsVs->samplerHandle2 = d3dPsVs->constantTablePS->GetConstantByName(
                    nullptr, getTextureRoleShaderName(TEXTURE_ROLE_NORMAL, textureNaming));
            }
            if (morphTextureBlend)
                d3dPsVs->morphTextureBlendWeightHandle =
                    d3dPsVs->constantTablePS->GetConstantByName(nullptr, "MorphTextureBlendWeight");

            //D3DXCONSTANT_DESC desc;
            //UINT count = 1;
            //if (d3dPsVs->samplerHandle0 && SUCCEEDED(constantTablePS->GetConstantDesc(d3dPsVs->samplerHandle0, &desc, &count)))
            //{
            //    int pixelSamplerRegister0 = static_cast<int>(desc.RegisterIndex); // store as member int
            //}
            // set texture to sampler0 (pixel shader sampler index) (later)
            //if (this->pixelSamplerRegister0 >= 0)
            //    pd3dDevice->SetTexture(this->pixelSamplerRegister0, myTexture);

        }
        if (d3dPsVs->constantTableVS)
        {
            d3dPsVs->constantTableVS->SetDefaults(pd3dDevice);
            d3dPsVs->mvpMatrixHandle = d3dPsVs->constantTableVS->GetConstantByName(nullptr, "mvpMatrix");
            d3dPsVs->mvMatrixHandle  = d3dPsVs->constantTableVS->GetConstantByName(nullptr, "mvMatrix");
            d3dPsVs->bonePaletteHandle = d3dPsVs->constantTableVS->GetConstantByName(nullptr, "bonePalette");
            d3dPsVs->morphWeightsHandle = d3dPsVs->constantTableVS->GetConstantByName(
                nullptr, "morphWeights");

            //D3DXCONSTANT_DESC desc;
            //UINT count = 1;
            //if (d3dPsVs->mvpMatrixHandle && SUCCEEDED(d3dPsVs->constantTableVS->GetConstantDesc(d3dPsVs->mvpMatrixHandle, &desc, &count)))
            //{
            //    int vertexMvpRegister = static_cast<int>(desc.RegisterIndex);
            //    int vertexMvpRegisterCount = static_cast<int>(desc.RegisterCount); // number of float4 registers
            //
            //    // set mvp matrix for vertex shader (uses float4 registers)
            //    if (vertexMvpRegister >= 0 && vertexMvpRegisterCount > 0)
            //    {
            //        // assume 'mat' is a float[4*vertexMvpRegisterCount] or D3DXMATRIX compatible
            //        pd3dDevice->SetVertexShaderConstantF(vertexMvpRegister, reinterpret_cast<const float*>(&SHADER::mvpMatrix), vertexMvpRegisterCount);
            //    }
            //}
        }

        d3dPsVs->morphTargetCount = usesMorph ? morphTargetCount : 0u;
        d3dPsVs->morphActive = usesMorph && d3dPsVs->morphWeightsHandle != nullptr;
        d3dPsVs->morphTextureBlendActive = morphTextureBlend;

        if (!usesMorph && !morphTextureBlend && this->usesPureDefaultShaderPair())
        {
            DefaultProgramCacheEntryD3D9 entry;
            entry.pd3dPixelShader  = d3dPsVs->pd3dPixelShader;
            entry.pd3dVertexShader = d3dPsVs->pd3dVertexShader;
            entry.constantTablePS  = d3dPsVs->constantTablePS;
            entry.constantTableVS  = d3dPsVs->constantTableVS;
            entry.mvpMatrixHandle  = d3dPsVs->mvpMatrixHandle;
            entry.mvMatrixHandle   = d3dPsVs->mvMatrixHandle;
            entry.bonePaletteHandle = d3dPsVs->bonePaletteHandle;
            entry.skeletalPaletteSize = d3dPsVs->skeletalPaletteSize;
            entry.skeletalMethod = d3dPsVs->skeletalMethod;
            entry.samplerHandle0   = d3dPsVs->samplerHandle0;
            entry.samplerHandle1   = d3dPsVs->samplerHandle1;
            entry.samplerHandle2   = d3dPsVs->samplerHandle2;
            // The cache holds its own reference (separate from this instance's), so the compiled
            // objects survive even after this instance -- the one that happened to trigger the
            // compile -- is destroyed; every future placement AddRef()s its own share on a cache hit.
            if (entry.pd3dPixelShader)  entry.pd3dPixelShader->AddRef();
            if (entry.pd3dVertexShader) entry.pd3dVertexShader->AddRef();
            if (entry.constantTablePS)  entry.constantTablePS->AddRef();
            if (entry.constantTableVS)  entry.constantTableVS->AddRef();
            const uint64_t key = makeDefaultProgramCacheKeyD3D9(
                fvf, useReservedLightScaffolding, skeletalPaletteSize, d3dPsVs->skeletalMethod, usesNormalMapping);
            getDefaultProgramCacheD3D9()[key] = entry;
        }

#if USE_NORMAL_MAPPING_3D
        return !usesNormalMapping || initializeNormalMappingD3D9(d3dPsVs);
#else
        return true;
#endif
    }


    // -1 = device failure, 0 = source draw, 1 = derived batches already drawn.
#if USE_NORMAL_MAPPING_3D
    static int drawNormalMappedSubsetD3D9(IDirect3DDevice9 *device, const D3D_PS_VS *shader,
                                          const BUFFER_GL *buffer, uint32_t subset, bool &usingDerived)
    {
        if (!shader->normalMapDeclaration) return 0;
        const auto *backend = buffer->getBackendBuffer();
        const BUFFER_SPECIFIC::NORMAL_MAP_SUBSET *data = nullptr;
        LIGHT_TARGET target = LIGHT_TARGET_3D;
        DEVICE::getInstance()->getLightTargetForCurrentRender(target);
        if (target == LIGHT_TARGET_3D && buffer->getTextureByStage(2,subset) &&
            subset < backend->normalMapSubsets.size())
        {
            const auto &candidate = backend->normalMapSubsets[subset];
            if (!candidate.batches.empty() && candidate.strength > 0) data = &candidate;
        }
        const float strength = data ? data->strength : 0;
        const float settings[4] = { data ? static_cast<float>(data->greenSign) : 1,
            strength > 1 ? 1 : strength, strength > 1 ? 1/strength : 1, data ? 1.0f : 0.0f };
        if (FAILED(shader->constantTablePS->SetFloatArray(device,shader->normalMapSettings,settings,4))) return -1;
        if (!data)
        {
            if (usingDerived)
            {
                if (FAILED(device->SetStreamSource(0,backend->pVertexBuffer,0,backend->sizeStructVertexInBytes)) ||
                    FAILED(device->SetStreamSource(1,shader->zeroTangentBuffer,0,0)) ||
                    FAILED(device->SetIndices(backend->pIndexBuffer))) return -1;
                usingDerived = false;
            }
            return 0;
        }
        for (const auto &batch : data->batches)
        {
            if (FAILED(device->SetStreamSource(0,batch.vertices,0,sizeof(NORMAL_MAP_VERTEX_D3D9))) ||
                FAILED(device->SetStreamSource(1,batch.vertices,offsetof(NORMAL_MAP_VERTEX_D3D9,tangent),sizeof(NORMAL_MAP_VERTEX_D3D9))) ||
                FAILED(device->SetIndices(batch.indices)) ||
                FAILED(device->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,0,0,batch.vertexCount,0,batch.indexCount/3))) return -1;
        }
        usingDerived = true;
        return 1;
    }

#endif
    bool SHADER::hasNormalMappingInterface() const noexcept
    {
#if USE_NORMAL_MAPPING_3D
        const auto *shader = static_cast<const D3D_PS_VS *>(getBackendShaderSpecific());
        return shader && shader->normalMapDeclaration != nullptr;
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
        const ScopedRenderizableContextD3D scopedRenderizableContext(renderizableOwner);
        BUFFER_SPECIFIC *backendBuffer = pBufferId ? pBufferId->getBackendBuffer() : nullptr;
        if (backendBuffer == nullptr || backendBuffer->pVertexBuffer == nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "IDirect3DVertexBuffer9 is null, you must load the object first");
            return false;
        };

        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;

        const D3DMATRIX* modelView = reinterpret_cast<const D3DMATRIX*>(&SHADER::modelView);
        if (FAILED(pd3dDevice->SetTransform(D3DTS_WORLD, modelView)))
        {
            ERROR_AT(__LINE__, __FILE__, "Failed to set SetTransform D3DTS_WORLD for modelView");
            return false;
        };

        void *backendShaderSpecific = getBackendShaderSpecific();
        D3D_PS_VS* d3dPsVs = static_cast<D3D_PS_VS*>(backendShaderSpecific);
        const bool morph = d3dPsVs->morphActive;
#if defined(USE_MESH_MORPH_TRANSITION)
        const bool morphTextureBlend = d3dPsVs->morphTextureBlendActive;
#endif
        if (morph && (!backendBuffer->morphTexture || !morphWeights ||
                            morphWeightCount != d3dPsVs->morphTargetCount))
            return false;
#if USE_NORMAL_MAPPING_3D
        bool usingNormalMapBuffers = false;
        if (d3dPsVs->normalMapDeclaration &&
            FAILED(pd3dDevice->SetStreamSource(1,d3dPsVs->zeroTangentBuffer,0,0))) return false;

#endif
        if (d3dPsVs->pd3dPixelShader)
        {
            if (FAILED(pd3dDevice->SetPixelShader(d3dPsVs->pd3dPixelShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader");
                return false;
            }
        }
        else
        {
            if (FAILED(pd3dDevice->SetPixelShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader to null");
                return false;
            }
        }

        if (d3dPsVs->pd3dVertexShader)
        {
            if (FAILED(pd3dDevice->SetVertexShader(d3dPsVs->pd3dVertexShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader");
                return false;
            }
            const D3DXMATRIX* pMvpMatrix    = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvpMatrix);
            const D3DXMATRIX* pMatrixHandle = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvMatrixLightSpace);

            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvpMatrixHandle, pMvpMatrix);
            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvMatrixHandle, pMatrixHandle);
            if (d3dPsVs->skeletalPaletteSize > 0)
            {
                const float *palette = resolveSkeletalPaletteD3D9(
                    d3dPsVs, skeletalPaletteRows, skeletalPaletteFloatCount);
                const uint32_t floatsPerBone = d3dPsVs->skeletalMethod == SKELETAL_SHADER_METHOD::DQS_RIGID ? 8u : 12u;
                if (!palette || !d3dPsVs->bonePaletteHandle ||
                    FAILED(d3dPsVs->constantTableVS->SetFloatArray(pd3dDevice, d3dPsVs->bonePaletteHandle,
                        palette, d3dPsVs->skeletalPaletteSize * floatsPerBone)))
                    return false;
            }
            if (morph && (!d3dPsVs->morphWeightsHandle ||
                                FAILED(d3dPsVs->constantTableVS->SetFloatArray(pd3dDevice,
                                    d3dPsVs->morphWeightsHandle, morphWeights,
                                    morphWeightCount))))
                return false;
        }
        else
        {
            if (FAILED(pd3dDevice->SetVertexShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader to null");
                return false;
            }
        }
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTablePS, pBufferId, 0);
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTableVS, pBufferId, 0);
#if defined(USE_MESH_MORPH_TRANSITION)
        if (morphTextureBlend && (!d3dPsVs->constantTablePS ||
            !d3dPsVs->morphTextureBlendWeightHandle ||
            FAILED(d3dPsVs->constantTablePS->SetFloat(pd3dDevice,
                d3dPsVs->morphTextureBlendWeightHandle,
                std::max(0.0f, std::min(1.0f, morphTextureBlendWeight))))))
            return false;
#endif
        #if defined DEBUG_SHADER_D3D_MINIMIZE_ERROR
        // You might have problem with shader, untill now the flow works fine, but in case suspicios if the constants are lost..
        // Re-apply PS/VS constants after shaders are bound (D3D9 can lose constants otherwise, e.g. pie.ps)
        if (this->pShader)
            this->pShader->update(backendShaderSpecific);
        if (this->vShader)
            this->vShader->update(backendShaderSpecific);
        #endif
        // There is no direct equivalent to the OpenGL constant GL_FRONT in DirectX 9, as the two APIs handle face culling and rendering differently.
        // In OpenGL, GL_FRONT is used to specify the front - facing polygons for operations like culling or lighting, 
        // but DirectX 9 does not use this specific constant or naming convention.

        // Instead, DirectX 9 uses the D3DCULL enumeration to define which polygon faces to cull during rendering.
        // The equivalent behavior to OpenGL's GL_FRONT culling can be achieved by setting the culling mode to D3DCULL_NONE (to render both front and back faces), 
        // D3DCULL_CCW (counter-clockwise, typically front-facing), or D3DCULL_CW (clockwise, typically back-facing), depending on the desired rendering behavior.
        // TODO: use the correct CULLMODE

        switch (pBufferId->mode_cull_face)
        {
            case util::CULL_MODE::CULL_FRONT:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_CW);
            }
            break;
            case util::CULL_MODE::CULL_BACK:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
            }
            break;
            case util::CULL_MODE::CULL_FRONT_AND_BACK:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
            }
            break;
        }
        

        if (pBufferId->isIndexBuffer()) // Index buffer
        {
            // When converting a legacy application to Direct3D 9, 
            // you must add a call to either IDirect3DDevice9::SetFVF to use the fixed function pipeline, 
            // or IDirect3DDevice9::SetVertexDeclaration to use a vertex shader before you make any Draw calls.
            // pd3dDevice->SetFVF(0);//Maybe not needed to disable
            const bool skeletal = d3dPsVs->skeletalPaletteSize > 0;
            IDirect3DVertexDeclaration9 *declaration = nullptr;
#if USE_NORMAL_MAPPING_3D
            declaration = d3dPsVs->normalMapDeclaration;
#endif
            if (!declaration)
                declaration = device->getSpecificContextDevice()->getFVF(backendBuffer->FVF, skeletal, morph);
            if (FAILED(pd3dDevice->SetVertexDeclaration(declaration)))
            {
                ERROR_AT(__LINE__, __FILE__, "SetVertexDeclaration failed");
                return false;
            };
            if (skeletal && (!backendBuffer->pSkinVertexBuffer ||
                FAILED(pd3dDevice->SetStreamSource(1, backendBuffer->pSkinVertexBuffer, 0,
                                                   sizeof(skeletal::GPU_LBS_VERTEX)))))
                return false;

            if (morph)
            {
                pd3dDevice->SetTexture(6, backendBuffer->morphTexture);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MINFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MAGFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MIPFILTER, D3DTEXF_NONE);
            }
            if (morph)
            {
                if (!backendBuffer->morphVertexIdBufferIB ||
                    FAILED(pd3dDevice->SetStreamSource(2, backendBuffer->morphVertexIdBufferIB, 0,
                                                        sizeof(float))))
                    return false;
            }

            if (FAILED(pd3dDevice->SetStreamSource(0,//Stream if have multiples
                backendBuffer->pVertexBuffer,//Pointer from IDirect3DVertexBuffer9 created
                0,		//Position in bytes of start stream
                backendBuffer->sizeStructVertexInBytes)))//Size of structure vertex
            {
                ERROR_AT(__LINE__, __FILE__, "SetStreamSource failed");
                return false;
            };

            if (FAILED(pd3dDevice->SetIndices(backendBuffer->pIndexBuffer)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set index vertex");
                return false;
            }
            if (morph)
            {
                pd3dDevice->SetTexture(6, backendBuffer->morphTexture);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MINFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MAGFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MIPFILTER, D3DTEXF_NONE);
                pd3dDevice->SetSamplerState(6, D3DSAMP_ADDRESSU, D3DTADDRESS_CLAMP);
                pd3dDevice->SetSamplerState(6, D3DSAMP_ADDRESSV, D3DTADDRESS_CLAMP);
            }

            // TextureAnimationEffect stays shared across subsets by design.
            bindTextureRoleD3D(pd3dDevice, pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT);
            const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
            const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
            if (lastSubset > pBufferId->totalSubset)
                return false;
            for (uint32_t i = firstSubset; i < lastSubset; ++i)
            {
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_DIFFUSE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_NORMAL);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_SPECULAR);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_EMISSIVE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_MASK);
#if defined(USE_MESH_MORPH_TRANSITION)
                if (morphTextureBlend && !bindMorphTextureBlendD3D9(pd3dDevice, pBufferId, i)) return false;
#endif
                uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTablePS, pBufferId, i);
                uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTableVS, pBufferId, i);

#if USE_NORMAL_MAPPING_3D
                const int normalDraw = drawNormalMappedSubsetD3D9(pd3dDevice,d3dPsVs,pBufferId,i,usingNormalMapBuffers);
                if (normalDraw < 0) return false;
                if (normalDraw > 0) continue;
#endif

                //https://learn.microsoft.com/en-us/windows/win32/direct3d9/rendering-from-vertex-and-index-buffers

                switch (pBufferId->mode_draw)
                {
                    case util::MODE_DRAW_POINTS:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_POINTS");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINES:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINES");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_LOOP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_LOOP");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_STRIP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_STRIP");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLES:
                    {
                        const UINT countTriangle = pBufferId->indexCountIB[i] / 3;
                        const UINT numVertices   = pBufferId->sizeOfArrayVertex;
                        const UINT vertexStartVB = 0;
                        constexpr UINT MinVertexIndex = 0;
                        
                        if (FAILED(pd3dDevice->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,
                                                                    vertexStartVB, 
                                                                    MinVertexIndex,
                                                                    numVertices,
                                                                    pBufferId->indexStartIB[i],
                                                                    countTriangle)))
                        {
                            ERROR_AT(__LINE__, __FILE__, "Failed to draw indexed primitive");
                            return false;
                        }
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_STRIP:
                    {
                        const UINT countTriangle = pBufferId->indexCountIB[i] - 2;
                        if (FAILED(pd3dDevice->DrawPrimitive(D3DPT_TRIANGLESTRIP, pBufferId->indexStartIB[i], countTriangle)))
                            return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_FAN:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_FAN");
                        return false;
                    };
                    break;
                    default: 
                    {
                        ERROR_AT(__LINE__, __FILE__, "Wrong mode draw");
                        return false;
                    }
                }
            }
        }
        else // Vertex buffer
        {
            // When converting a legacy application to Direct3D 9, 
            // you must add a call to either IDirect3DDevice9::SetFVF to use the fixed function pipeline, 
            // or IDirect3DDevice9::SetVertexDeclaration to use a vertex shader before you make any Draw calls.
            // pd3dDevice->SetFVF(0);//Maybe not needed to disable
            const bool skeletal = d3dPsVs->skeletalPaletteSize > 0;
            pd3dDevice->SetVertexDeclaration(
#if USE_NORMAL_MAPPING_3D
                d3dPsVs->normalMapDeclaration ? d3dPsVs->normalMapDeclaration :
#endif
                device->getSpecificContextDevice()->getFVF(backendBuffer->FVF, skeletal, morph));
            if (FAILED(pd3dDevice->SetStreamSource(0,//Stream Se houver Multiplos Streams
                backendBuffer->pVertexBuffer,//Ponteiro De Nosso Objeto Criado
                0,		//Posicao Em Bytes Do inicio  Do Stream Atual
                backendBuffer->sizeStructVertexInBytes)))//Tamanho Da Estrutura De Nosso Vertex
                return false;
            if (skeletal && (!backendBuffer->pSkinVertexBuffer ||
                FAILED(pd3dDevice->SetStreamSource(1, backendBuffer->pSkinVertexBuffer, 0,
                                                   sizeof(skeletal::GPU_LBS_VERTEX)))))
                return false;
            if (morph)
            {
                pd3dDevice->SetTexture(6, backendBuffer->morphTexture);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MINFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MAGFILTER, D3DTEXF_POINT);
                pd3dDevice->SetSamplerState(6, D3DSAMP_MIPFILTER, D3DTEXF_NONE);
                pd3dDevice->SetSamplerState(6, D3DSAMP_ADDRESSU, D3DTADDRESS_CLAMP);
                pd3dDevice->SetSamplerState(6, D3DSAMP_ADDRESSV, D3DTADDRESS_CLAMP);
            }

            // TextureAnimationEffect stays shared across subsets by design.
            bindTextureRoleD3D(pd3dDevice, pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT);

            const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
            const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
            if (lastSubset > pBufferId->totalSubset)
                return false;
            for (uint32_t i = firstSubset; i < lastSubset; ++i)
            {
                if (morph)
                {
                    if (i >= backendBuffer->morphVertexIdBufferVB.size() ||
                        !backendBuffer->morphVertexIdBufferVB[i] ||
                        FAILED(pd3dDevice->SetStreamSource(2, backendBuffer->morphVertexIdBufferVB[i], 0,
                                                           sizeof(float))))
                        return false;
                }
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_DIFFUSE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_NORMAL);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_SPECULAR);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_EMISSIVE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_MASK);
#if defined(USE_MESH_MORPH_TRANSITION)
                if (morphTextureBlend && !bindMorphTextureBlendD3D9(pd3dDevice, pBufferId, i)) return false;
#endif
                uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTablePS, pBufferId, i);
                uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTableVS, pBufferId, i);

#if USE_NORMAL_MAPPING_3D
                const int normalDraw = drawNormalMappedSubsetD3D9(pd3dDevice,d3dPsVs,pBufferId,i,usingNormalMapBuffers);
                if (normalDraw < 0) return false;
                if (normalDraw > 0) continue;
#endif

                switch (pBufferId->mode_draw)
                {
                    case util::MODE_DRAW_POINTS:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_POINTS");
                    };
                    break;
                    case util::MODE_DRAW_LINES:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINES");
                    };
                    break;
                    case util::MODE_DRAW_LINE_LOOP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_LOOP");
                    };
                    break;
                    case util::MODE_DRAW_LINE_STRIP:
                    {
                        const UINT countLine = pBufferId->vertexCountVB[i] - 1;
                        if (FAILED(pd3dDevice->DrawPrimitive(D3DPT_LINESTRIP, 0, countLine)))
                            return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLES:
                    {
                        const UINT countTriangle = pBufferId->vertexCountVB[i] / 3;
                        if (FAILED(pd3dDevice->DrawPrimitive(D3DPT_TRIANGLELIST, pBufferId->vertexStartVB[i], countTriangle)))
                            return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_STRIP:
                    {
                        const UINT countTriangle = pBufferId->vertexCountVB[i] - 2;
                        if (FAILED(pd3dDevice->DrawPrimitive(D3DPT_TRIANGLESTRIP, pBufferId->vertexStartVB[i], countTriangle)))
                            return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_FAN:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_FAN");
                    };
                    break;
                    default: 
                    {
                        ERROR_AT(__LINE__, __FILE__, "Wrong mode draw");
                        return false;
                    }
                }
            }
        }
        return true;
    }

    bool SHADER::renderDynamic(const BUFFER_GL *pBufferId,const VEC3 *vertex,const VEC3 *normal,const VEC2 *uv,
                               const RENDERIZABLE *renderizableOwner) const
    {
        const ScopedRenderizableContextD3D scopedRenderizableContext(renderizableOwner);
        BUFFER_SPECIFIC *backendBuffer = pBufferId ? pBufferId->getBackendBuffer() : nullptr;
        if (pBufferId && vertex && backendBuffer && backendBuffer->pVertexBuffer && pBufferId->sizeOfArrayVertex > 0)
        {
            const D3D_VERTEX_CONVERTER d3d_converter(vertex, normal, uv, pBufferId->sizeOfArrayVertex);
            void* pvertex = nullptr;
            // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
            // If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
            if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
            {
                ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
                return false;
            }
            d3d_converter.copyTod3dVertexBuffer(pvertex);
            backendBuffer->pVertexBuffer->Unlock();

            return render(pBufferId, renderizableOwner);
        }
        return false;
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const PARTICLE_CONTROL* particleControl) const
    {
        BUFFER_SPECIFIC *backendBuffer = pBufferId ? pBufferId->getBackendBuffer() : nullptr;
        if (!backendBuffer)
            return false;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        DWORD depthTestEnabled = FALSE;

        pd3dDevice->GetRenderState(D3DRS_ZENABLE, &depthTestEnabled);
        pd3dDevice->SetRenderState(D3DRS_ZENABLE, D3DZB_FALSE);

        const D3DMATRIX* modelView = reinterpret_cast<const D3DMATRIX*>(&SHADER::modelView);
        if (FAILED(pd3dDevice->SetTransform(D3DTS_WORLD, modelView)))
        {
            ERROR_AT(__LINE__, __FILE__, "Failed to set SetTransform D3DTS_WORLD for modelView");
            return false;
        };

        void *backendShaderSpecific = getBackendShaderSpecific();
        D3D_PS_VS* d3dPsVs = static_cast<D3D_PS_VS*>(backendShaderSpecific);

        if (d3dPsVs->pd3dPixelShader)
        {
            if (FAILED(pd3dDevice->SetPixelShader(d3dPsVs->pd3dPixelShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader");
                return false;
            }
        }
        else
        {
            if (FAILED(pd3dDevice->SetPixelShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader to null");
                return false;
            }
        }

        if (d3dPsVs->pd3dVertexShader)
        {
            if (FAILED(pd3dDevice->SetVertexShader(d3dPsVs->pd3dVertexShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader");
                return false;
            }
            const D3DXMATRIX* pMvpMatrix    = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvpMatrix);
            const D3DXMATRIX* pMatrixHandle = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvMatrixLightSpace);

            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvpMatrixHandle, pMvpMatrix);
            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvMatrixHandle,  pMatrixHandle);
        }
        else
        {
            if (FAILED(pd3dDevice->SetVertexShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader to null");
                return false;
            }
        }
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTablePS, pBufferId, 0);
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTableVS, pBufferId, 0);
        #if defined DEBUG_SHADER_D3D_MINIMIZE_ERROR
        // You might have problem with shader, untill now the flow works fine, but in case suspicios if the constants are lost..
        // Re-apply PS/VS constants after shaders are bound (D3D9 can lose constants otherwise, e.g. pie.ps)
        if (this->pShader)
            this->pShader->update(backendShaderSpecific);
        if (this->vShader)
            this->vShader->update(backendShaderSpecific);
        #endif
        // There is no direct equivalent to the OpenGL constant GL_FRONT in DirectX 9, as the two APIs handle face culling and rendering differently.
        // In OpenGL, GL_FRONT is used to specify the front - facing polygons for operations like culling or lighting, 
        // but DirectX 9 does not use this specific constant or naming convention.

        // Instead, DirectX 9 uses the D3DCULL enumeration to define which polygon faces to cull during rendering.
        // The equivalent behavior to OpenGL's GL_FRONT culling can be achieved by setting the culling mode to D3DCULL_NONE (to render both front and back faces), 
        // D3DCULL_CCW (counter-clockwise, typically front-facing), or D3DCULL_CW (clockwise, typically back-facing), depending on the desired rendering behavior.
        // TODO: use the correct CULLMODE

        switch (pBufferId->mode_cull_face)
        {
            case util::CULL_MODE::CULL_FRONT:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_CW);
            }
            break;
            case util::CULL_MODE::CULL_BACK:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
            }
            break;
            case util::CULL_MODE::CULL_FRONT_AND_BACK:
            {
                pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
            }
            break;
        }

        if (pBufferId->isIndexBuffer()) // Index buffer
        {
            // When converting a legacy application to Direct3D 9, 
            // you must add a call to either IDirect3DDevice9::SetFVF to use the fixed function pipeline, 
            // or IDirect3DDevice9::SetVertexDeclaration to use a vertex shader before you make any Draw calls.
            // pd3dDevice->SetFVF(0);//Maybe not needed to disable
            if (FAILED(pd3dDevice->SetVertexDeclaration(device->getSpecificContextDevice()->getFVF(backendBuffer->FVF))))
            {
                ERROR_AT(__LINE__, __FILE__, "SetVertexDeclaration failed");
                return false;
            };

            if (FAILED(pd3dDevice->SetStreamSource(0,//Stream if have multiples
                backendBuffer->pVertexBuffer,//Pointer from IDirect3DVertexBuffer9 created
                0,		//Position in bytes of start stream
                backendBuffer->sizeStructVertexInBytes)))//Size of structure vertex
            {
                ERROR_AT(__LINE__, __FILE__, "SetStreamSource failed");
                return false;
            };

            if (FAILED(pd3dDevice->SetIndices(backendBuffer->pIndexBuffer)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set index vertex");
                return false;
            }

            VAR_SHADER* varColor = this->pShader
                ? this->pShader->getVarByName("color")
                : nullptr;

            const uint32_t totalAlive = particleControl->getTotalAlive();
            const VERTEX_UV* buffer = particleControl->getVertexBuffer();

            // TextureAnimationEffect stays shared across subsets by design.
            bindTextureRoleD3D(pd3dDevice, pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT);

            for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
            {
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_DIFFUSE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_NORMAL);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_SPECULAR);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_EMISSIVE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_MASK);

                //https://learn.microsoft.com/en-us/windows/win32/direct3d9/rendering-from-vertex-and-index-buffers

                switch (pBufferId->mode_draw)
                {
                    case util::MODE_DRAW_POINTS:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_POINTS for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINES:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINES for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_LOOP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_LOOP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_STRIP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_STRIP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLES:
                    {
                        
                        const UINT countTriangle      = pBufferId->indexCountIB[i] / 3;
                        const UINT numVertices        = pBufferId->sizeOfArrayVertex;
                        const UINT vertexStartVB      = 0;
                        constexpr UINT MinVertexIndex = 0;
                        const ATT_PARTICLE* particles = particleControl->getAttParticle();

                        if (varColor)
                        {
                            const D3DXHANDLE handleVarColor = *static_cast<const D3DXHANDLE*>(varColor->ptrHandleVar);

                            for (unsigned int j = 0; j < totalAlive; ++j)
                            {
                                const VERTEX_UV* vertex = &buffer[j * 4];
                                const ATT_PARTICLE*  particle = &particles[j];
                                void* pvertex = nullptr;
                                // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
                                //•	If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
                                if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
                                    return false;
                                }
                                memcpy(pvertex, vertex, sizeof(VERTEX_UV) * 4);
                                backendBuffer->pVertexBuffer->Unlock();

                                d3dPsVs->constantTablePS->SetFloatArray(pd3dDevice, handleVarColor, particle->color, 4);

                                if (FAILED(pd3dDevice->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,
                                    vertexStartVB,
                                    MinVertexIndex,
                                    numVertices,
                                    pBufferId->indexStartIB[i],
                                    countTriangle)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "Failed to draw indexed primitive");
                                    return false;
                                }
                            }
                        }
                        else
                        {
                            for (unsigned int j = 0; j < totalAlive; ++j)
                            {
                                const VERTEX_UV* vertex = &buffer[j * 4];
                                const ATT_PARTICLE* particle  = &particles[j];
                                void* pvertex = nullptr;
                                // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
                                //•	If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
                                if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
                                    return false;
                                }
                                memcpy(pvertex, vertex, sizeof(VERTEX_UV) * 4);
                                backendBuffer->pVertexBuffer->Unlock();

                                if (FAILED(pd3dDevice->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,
                                    vertexStartVB,
                                    MinVertexIndex,
                                    numVertices,
                                    pBufferId->indexStartIB[i],
                                    countTriangle)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "Failed to draw indexed primitive");
                                    return false;
                                }
                            }
                        }
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_STRIP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_STRIP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_FAN:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_FAN for particles");
                        return false;
                    };
                    break;
                    default:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Wrong mode draw for particles");
                        return false;
                    }
                }
            }
        }
        else // Vertex buffer
        {
            ERROR_AT(__LINE__, __FILE__, "Not implemented vertex buffer for particle");
            return false;
        }

        if (depthTestEnabled)
        {
            pd3dDevice->SetRenderState(D3DRS_ZENABLE, D3DZB_TRUE);
        }
        return true;
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const FLUID_GROUP* pGroup) const
    {
        return renderParticle(pBufferId, pGroup, false);
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId, const FLUID_GROUP* pGroup, const bool is3d) const
    {
        BUFFER_SPECIFIC *backendBuffer = pBufferId ? pBufferId->getBackendBuffer() : nullptr;
        if (!backendBuffer)
            return false;
        mbm::DEVICE* device = mbm::DEVICE::getInstance();
        IDirect3DDevice9* pd3dDevice = device->getSpecificContextDevice()->pd3dDevice;
        DWORD depthTestEnabled = FALSE;

        pd3dDevice->GetRenderState(D3DRS_ZENABLE, &depthTestEnabled);
        struct FluidDepthScope
        {
            IDirect3DDevice9* device;
            DWORD enabled, write;
            ~FluidDepthScope()
            {
                device->SetRenderState(D3DRS_ZENABLE, enabled);
                device->SetRenderState(D3DRS_ZWRITEENABLE, write);
            }
        } depthScope{pd3dDevice, depthTestEnabled, TRUE};
        pd3dDevice->GetRenderState(D3DRS_ZWRITEENABLE, &depthScope.write);
        pd3dDevice->SetRenderState(D3DRS_ZENABLE, is3d ? D3DZB_TRUE : D3DZB_FALSE);
        if (is3d) pd3dDevice->SetRenderState(D3DRS_ZWRITEENABLE, FALSE);

        const D3DMATRIX* modelView = reinterpret_cast<const D3DMATRIX*>(&SHADER::modelView);
        if (FAILED(pd3dDevice->SetTransform(D3DTS_WORLD, modelView)))
        {
            ERROR_AT(__LINE__, __FILE__, "Failed to set SetTransform D3DTS_WORLD for modelView");
            return false;
        };

        void *backendShaderSpecific = getBackendShaderSpecific();
        D3D_PS_VS* d3dPsVs = static_cast<D3D_PS_VS*>(backendShaderSpecific);

        if (d3dPsVs->pd3dPixelShader)
        {
            if (FAILED(pd3dDevice->SetPixelShader(d3dPsVs->pd3dPixelShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader");
                return false;
            }
        }
        else
        {
            if (FAILED(pd3dDevice->SetPixelShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Pixel Shader to null");
                return false;
            }
        }

        if (d3dPsVs->pd3dVertexShader)
        {
            if (FAILED(pd3dDevice->SetVertexShader(d3dPsVs->pd3dVertexShader)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader");
                return false;
            }
            const D3DXMATRIX* pMvpMatrix    = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvpMatrix);
            const D3DXMATRIX* pMatrixHandle = reinterpret_cast<const D3DXMATRIX*>(&SHADER::mvMatrixLightSpace);

            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvpMatrixHandle, pMvpMatrix);
            d3dPsVs->constantTableVS->SetMatrix(pd3dDevice, d3dPsVs->mvMatrixHandle, pMatrixHandle);
        }
        else
        {
            if (FAILED(pd3dDevice->SetVertexShader(nullptr)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set Vertex Shader to null");
                return false;
            }
        }
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTablePS, pBufferId, 0);
        uploadReservedLightConstantsD3D(pd3dDevice, d3dPsVs->constantTableVS, pBufferId, 0);
        #if defined DEBUG_SHADER_D3D_MINIMIZE_ERROR
        // You might have problem with shader, untill now the flow works fine, but in case suspicios if the constants are lost..
        // Re-apply PS/VS constants after shaders are bound (D3D9 can lose constants otherwise, e.g. pie.ps)
        if (this->pShader)
            this->pShader->update(backendShaderSpecific);
        if (this->vShader)
            this->vShader->update(backendShaderSpecific);
        #endif
        // Fluid quads are visible from both sides, matching the GLES particle path.
        pd3dDevice->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

        if (pBufferId->isIndexBuffer()) // Index buffer
        {
            // When converting a legacy application to Direct3D 9, 
            // you must add a call to either IDirect3DDevice9::SetFVF to use the fixed function pipeline, 
            // or IDirect3DDevice9::SetVertexDeclaration to use a vertex shader before you make any Draw calls.
            // pd3dDevice->SetFVF(0);//Maybe not needed to disable
            if (FAILED(pd3dDevice->SetVertexDeclaration(device->getSpecificContextDevice()->getFVF(backendBuffer->FVF))))
            {
                ERROR_AT(__LINE__, __FILE__, "SetVertexDeclaration failed");
                return false;
            };

            if (FAILED(pd3dDevice->SetStreamSource(0,//Stream if have multiples
                backendBuffer->pVertexBuffer,//Pointer from IDirect3DVertexBuffer9 created
                0,		//Position in bytes of start stream
                backendBuffer->sizeStructVertexInBytes)))//Size of structure vertex
            {
                ERROR_AT(__LINE__, __FILE__, "SetStreamSource failed");
                return false;
            };

            if (FAILED(pd3dDevice->SetIndices(backendBuffer->pIndexBuffer)))
            {
                ERROR_AT(__LINE__, __FILE__, "Failed to set index vertex");
                return false;
            }

            VAR_SHADER* varColor = this->pShader
                ? this->pShader->getVarByName("color")
                : nullptr;

            // TextureAnimationEffect stays shared across subsets by design.
            bindTextureRoleD3D(pd3dDevice, pBufferId, 0, TEXTURE_ROLE_ANIMATION_EFFECT);

            for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
            {
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_DIFFUSE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_NORMAL);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_SPECULAR);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_EMISSIVE);
                bindTextureRoleD3D(pd3dDevice, pBufferId, i, TEXTURE_ROLE_MASK);

                //https://learn.microsoft.com/en-us/windows/win32/direct3d9/rendering-from-vertex-and-index-buffers

                switch (pBufferId->mode_draw)
                {
                    case util::MODE_DRAW_POINTS:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_POINTS for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINES:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINES for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_LOOP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_LOOP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_LINE_STRIP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_LINE_STRIP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLES:
                    {
                        const UINT countTriangle      = pBufferId->indexCountIB[i] / 3;
                        const UINT numVertices        = pBufferId->sizeOfArrayVertex;
                        constexpr UINT vertexStartVB  = 0;
                        constexpr UINT MinVertexIndex = 0;

                        if (varColor && pGroup->color)
                        {
                            const D3DXHANDLE handleVarColor = *static_cast<const D3DXHANDLE*>(varColor->ptrHandleVar);
                            d3dPsVs->constantTablePS->SetFloatArray(pd3dDevice, handleVarColor, *pGroup->color, 4);
                        }
                        if (pGroup->segmented)
                        {
                            for (unsigned int j = 0; j < pGroup->totalParticleToRender; ++j)
                            {
                                const VEC3* pParticle = &pGroup->vertex_particle[j * 4];
                                const VEC2* uv = &pGroup->uv[j * 4];
                                VERTEX_UV vertex[4];
                                vertex[0].x = pParticle[0].x;
                                vertex[0].y = pParticle[0].y;
                                vertex[0].z = pParticle[0].z;
                                vertex[0].u = uv[0].x;
                                vertex[0].v = uv[0].y;

                                vertex[1].x = pParticle[1].x;
                                vertex[1].y = pParticle[1].y;
                                vertex[1].z = pParticle[1].z;
                                vertex[1].u = uv[1].x;
                                vertex[1].v = uv[1].y;

                                vertex[2].x = pParticle[2].x;
                                vertex[2].y = pParticle[2].y;
                                vertex[2].z = pParticle[2].z;
                                vertex[2].u = uv[2].x;
                                vertex[2].v = uv[2].y;

                                vertex[3].x = pParticle[3].x;
                                vertex[3].y = pParticle[3].y;
                                vertex[3].z = pParticle[3].z;
                                vertex[3].u = uv[3].x;
                                vertex[3].v = uv[3].y;

                                void* pvertex = nullptr;
                                // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
                                //	If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
                                if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
                                    return false;
                                }
                                memcpy(pvertex, vertex, sizeof(vertex));
                                backendBuffer->pVertexBuffer->Unlock();


                                if (FAILED(pd3dDevice->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,
                                    vertexStartVB,
                                    MinVertexIndex,
                                    numVertices,
                                    pBufferId->indexStartIB[i],
                                    countTriangle)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "Failed to draw indexed primitive");
                                    return false;
                                }
                            }
                        }
                        else
                        {
                            for (unsigned int j = 0; j < pGroup->totalParticleToRender; ++j)
                            {
                                const VEC3* pParticle = &pGroup->vertex_particle[j * 4];
                                const VEC2* uv = pGroup->uv; // when not segemented we always use the same uv
                                VERTEX_UV vertex[4];
                                vertex[0].x = pParticle[0].x;
                                vertex[0].y = pParticle[0].y;
                                vertex[0].z = pParticle[0].z;
                                vertex[0].u = uv[0].x;
                                vertex[0].v = uv[0].y;

                                vertex[1].x = pParticle[1].x;
                                vertex[1].y = pParticle[1].y;
                                vertex[1].z = pParticle[1].z;
                                vertex[1].u = uv[1].x;
                                vertex[1].v = uv[1].y;

                                vertex[2].x = pParticle[2].x;
                                vertex[2].y = pParticle[2].y;
                                vertex[2].z = pParticle[2].z;
                                vertex[2].u = uv[2].x;
                                vertex[2].v = uv[2].y;

                                vertex[3].x = pParticle[3].x;
                                vertex[3].y = pParticle[3].y;
                                vertex[3].z = pParticle[3].z;
                                vertex[3].u = uv[3].x;
                                vertex[3].v = uv[3].y;

                                void* pvertex = nullptr;
                                // Dynamic buffers must be created in D3DPOOL_DEFAULT (not MANAGED) and typically with WRITEONLY.
                                //	If you later need to update parts of the dynamic buffer, use D3DLOCK_NOOVERWRITE for partial updates and D3DLOCK_DISCARD when rewriting whole buffer.
                                if (FAILED(backendBuffer->pVertexBuffer->Lock(0, 0, (void**)&pvertex, D3DLOCK_DISCARD)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "failed to lock VERTEX BUFFER");
                                    return false;
                                }
                                memcpy(pvertex, vertex, sizeof(vertex));
                                backendBuffer->pVertexBuffer->Unlock();


                                if (FAILED(pd3dDevice->DrawIndexedPrimitive(D3DPT_TRIANGLELIST,
                                    vertexStartVB,
                                    MinVertexIndex,
                                    numVertices,
                                    pBufferId->indexStartIB[i],
                                    countTriangle)))
                                {
                                    ERROR_AT(__LINE__, __FILE__, "Failed to draw indexed primitive");
                                    return false;
                                }
                            }
                        }
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_STRIP:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_STRIP for particles");
                        return false;
                    };
                    break;
                    case util::MODE_DRAW_TRIANGLE_FAN:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Not implemented mode draw for render MODE_DRAW_TRIANGLE_FAN for particles");
                        return false;
                    };
                    break;
                    default:
                    {
                        ERROR_AT(__LINE__, __FILE__, "Wrong mode draw for particles");
                        return false;
                    }
                }
            }
        }
        else // Vertex buffer
        {
            ERROR_AT(__LINE__, __FILE__, "Not implemented vertex buffer for particle");
            return false;
        }

        if (depthTestEnabled)
        {
            pd3dDevice->SetRenderState(D3DRS_ZENABLE, D3DZB_TRUE);
        }
        return true;
    }
}

#endif // USE_DIRECTX9
