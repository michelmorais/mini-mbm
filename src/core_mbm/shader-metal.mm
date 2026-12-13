/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.                                    |
|-----------------------------------------------------------------------------------------------------------------------*/

// Metal shader compilation, buffer ownership and draw submission.

#if defined(USE_METAL)

#include <core_mbm/render-features.h>
#include <shader.h>
#include "private/normal-map-upload.h"
#include "private/normal-map-preparation.h"
#include "private/normal-map-metal.h"
#include <shader-var-cfg.h>
#include <light.h>
#include <texture-manager.h>
#include "specific-metal-context.h"
#include "specific-metal-buffer.h"
#include "skeletal-metal-shader-source.h"
#include "morph-metal-shader-source.h"
#include <device.h>
#include <util-interface.h>
#include <particle-control.h>
#include <header-mesh.h>
#include <algorithm>

// ---- file-scope Metal helpers -----------------------------------------------

static mbm::SPECIFIC_AUX_CONTEXT_DEVICE* getMetalCtx()
{
    mbm::DEVICE* dev = mbm::DEVICE::getInstance();
    return dev ? dev->getSpecificContextDevice() : nullptr;
}

// Vertex-buffer slots 4-18 are owned by uploadReservedLightBuffersMetal().
// Keep the skeletal palette outside that range: setVertexBytes/setVertexBuffer
// replaces an earlier binding at the same stage/index without reporting an error.
static constexpr uint32_t METAL_RESERVED_LIGHT_LAST_VERTEX_BUFFER_INDEX = 18u;
static constexpr uint32_t METAL_SKINNING_PALETTE_BUFFER_INDEX = 19u;
static_assert(METAL_SKINNING_PALETTE_BUFFER_INDEX > METAL_RESERVED_LIGHT_LAST_VERTEX_BUFFER_INDEX,
              "Metal skeletal palette must not overlap reserved lighting vertex buffers");

static void packMetalShaderVar(float *buffer, const mbm::VAR_SHADER *var, const int32_t offset)
{
    if (!buffer || !var || offset < 0)
        return;
    if (var->typeVar == mbm::VAR_INT)
    {
        buffer[offset] = static_cast<float>(var->getCurrentInt());
        return;
    }
    memcpy(buffer + offset, var->current, static_cast<size_t>(var->sizeVar) * sizeof(float));
}

static const mbm::MATRIX &getViewMatrixForLightTargetMetal(const mbm::LIGHT_TARGET target)
{
    const mbm::CAMERA &camera = mbm::DEVICE::getInstance()->getCamera();
    return target == mbm::LIGHT_TARGET_2DW ? camera.matrixView2d : camera.matrixView;
}

static mbm::VEC3 getLightDirectionViewMetal(const mbm::LIGHT_STATE &lightState, const mbm::LIGHT_TARGET target)
{
    const mbm::MATRIX &view = getViewMatrixForLightTargetMetal(target);
    mbm::VEC3 directionView(
        (lightState.directionalDirection.x * view._11) +
        (lightState.directionalDirection.y * view._21) +
        (lightState.directionalDirection.z * view._31),
        (lightState.directionalDirection.x * view._12) +
        (lightState.directionalDirection.y * view._22) +
        (lightState.directionalDirection.z * view._32),
        (lightState.directionalDirection.x * view._13) +
        (lightState.directionalDirection.y * view._23) +
        (lightState.directionalDirection.z * view._33));
    mbm::Vec3Normalize(&directionView, &directionView);
    return directionView;
}

static mbm::VEC3 getLightPositionViewMetal(const mbm::LIGHT_STATE &lightState, const mbm::LIGHT_TARGET target)
{
    const mbm::MATRIX &view = getViewMatrixForLightTargetMetal(target);
    return mbm::VEC3(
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

static mbm::VEC3 getPointLightPositionViewMetal(const mbm::VEC3 &pointPosition, const mbm::LIGHT_TARGET target)
{
    const mbm::MATRIX &view = getViewMatrixForLightTargetMetal(target);
    return mbm::VEC3(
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

static bool bufferHasUvMetal(const mbm::BUFFER_GL *pBufferId) noexcept
{
    if (pBufferId == nullptr)
        return false;
    return pBufferId->fvf == mbm::FVF_PROVIDE_BY_ENGINE::FVF_POS_UV ||
           pBufferId->fvf == mbm::FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
}

static bool bufferHasNormalMetal(const mbm::BUFFER_GL *pBufferId) noexcept
{
    if (pBufferId == nullptr)
        return false;
    return pBufferId->fvf == mbm::FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR ||
           pBufferId->fvf == mbm::FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
}

static int getReservedLightModeMetal(const mbm::LIGHT_STATE &lightState, const mbm::LIGHT_TARGET target,
                                     const mbm::BUFFER_GL *pBufferId) noexcept
{
    if (lightState.enabled == false)
        return 0;
    if (target == mbm::LIGHT_TARGET_2DW)
        return bufferHasUvMetal(pBufferId) ? 2 : 0;
    return bufferHasNormalMetal(pBufferId) ? 1 : 0;
}

static util::MATERIAL getReservedMaterialForCurrentRenderMetal()
{
    util::MATERIAL material;
    if (mbm::DEVICE::getInstance()->getMaterialForCurrentRender(material))
        return material;
    material.Diffuse = mbm::COLOR(1.0f, 1.0f, 1.0f, 1.0f);
    material.Ambient = mbm::COLOR(1.0f, 1.0f, 1.0f, 1.0f);
    material.Specular = mbm::COLOR(0.0f, 0.0f, 0.0f, 1.0f);
    material.Emissive = mbm::COLOR(0.0f, 0.0f, 0.0f, 1.0f);
    material.Power = 0.0f;
    return material;
}

struct ScopedRenderizableContextMetal
{
    mbm::DEVICE *device;

    ScopedRenderizableContextMetal(const mbm::RENDERIZABLE *renderizableOwner) noexcept
        : device(mbm::DEVICE::getInstance())
    {
        device->setRenderizableForCurrentRender(renderizableOwner);
    }

    ~ScopedRenderizableContextMetal() noexcept
    {
        device->clearRenderizableForCurrentRender();
    }
};

static void uploadReservedLightBuffersMetal(id<MTLRenderCommandEncoder> enc, const mbm::BUFFER_GL *pBufferId,
                                            const uint32_t subsetIndex)
{
    if (!enc)
        return;
    mbm::LIGHT_STATE lightState;
    mbm::LIGHT_TARGET lightTarget = mbm::LIGHT_TARGET_3D;
    const bool hasRenderLight = mbm::DEVICE::getInstance()->getLightStateForCurrentRender(lightState);
    mbm::DEVICE::getInstance()->getLightTargetForCurrentRender(lightTarget);
    if (hasRenderLight == false)
        lightState = mbm::LIGHT_STATE();
    int32_t lightMode = getReservedLightModeMetal(lightState, lightTarget, pBufferId);
    int32_t lightEnabled = lightMode != 0 ? 1 : 0;
    int32_t hasNormalMap = (lightMode == 2 && pBufferId && pBufferId->getTextureByStage(2, subsetIndex)) ? 1 : 0;
    float ambientColor[4] = {lightState.ambientColor.r, lightState.ambientColor.g,
                             lightState.ambientColor.b, lightState.ambientColor.a};
    const mbm::VEC3 directionView = getLightDirectionViewMetal(lightState, lightTarget);
    mbm::VEC3 positionView = getLightPositionViewMetal(lightState, lightTarget);
    float lightDirectionView[4] = {directionView.x, directionView.y, directionView.z, 0.0f};
    mbm::COLOR currentLightColor = lightTarget == mbm::LIGHT_TARGET_2DW ? lightState.pointColor
                                                                         : lightState.directionalColor;
    float lightRadius = lightState.pointRadius;
    float lightPositionView[4] = {positionView.x, positionView.y, positionView.z, 0.0f};
    float lightPositionViewArray[mbm::DEFAULT_SUPPORTED_MAX_LIGHTS * 4] = {};
    float lightRadiusArray[mbm::DEFAULT_SUPPORTED_MAX_LIGHTS] = {};
    float lightColorArray[mbm::DEFAULT_SUPPORTED_MAX_LIGHTS * 4] = {};
    uint32_t selectedPointLightCount = 0u;
    // Point-light selection now runs for LightMode 1 (3D, combined with directional) too, not just
    // 2 (2D, point-only) - see docs/light.md. The legacy scalar-fallback override (used only by
    // shader variants without an array-based point-light loop) stays scoped to LightMode 2, as before.
    if (lightMode == 1 || lightMode == 2)
    {
        mbm::LIGHT_POINT_SELECTION pointLightSelections[mbm::DEFAULT_SUPPORTED_MAX_LIGHTS];
        selectedPointLightCount = mbm::DEVICE::getInstance()->getSelectedPointLightsForCurrentRender(
            pointLightSelections, mbm::DEFAULT_SUPPORTED_MAX_LIGHTS);
        for (uint32_t i = 0; i < selectedPointLightCount; ++i)
        {
            const mbm::VEC3 selectedPositionView =
                getPointLightPositionViewMetal(pointLightSelections[i].pointLight.position, lightTarget);
            lightPositionViewArray[(i * 4u) + 0u] = selectedPositionView.x;
            lightPositionViewArray[(i * 4u) + 1u] = selectedPositionView.y;
            lightPositionViewArray[(i * 4u) + 2u] = selectedPositionView.z;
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
            lightPositionView[0] = positionView.x;
            lightPositionView[1] = positionView.y;
            lightPositionView[2] = positionView.z;
            lightRadius = lightRadiusArray[0];
            currentLightColor = mbm::COLOR(lightColorArray[0], lightColorArray[1], lightColorArray[2], lightColorArray[3]);
        }
    }
    else
    {
        lightPositionViewArray[0] = positionView.x;
        lightPositionViewArray[1] = positionView.y;
        lightPositionViewArray[2] = positionView.z;
        lightRadiusArray[0] = lightRadius;
        lightColorArray[0] = currentLightColor.r;
        lightColorArray[1] = currentLightColor.g;
        lightColorArray[2] = currentLightColor.b;
        lightColorArray[3] = currentLightColor.a;
    }
    int32_t lightCount = (lightMode == 1 || lightMode == 2) ? static_cast<int32_t>(selectedPointLightCount) : (lightEnabled != 0 ? 1 : 0);
    [enc setVertexBytes:&lightEnabled length:sizeof(lightEnabled) atIndex:4];
    [enc setFragmentBytes:&lightEnabled length:sizeof(lightEnabled) atIndex:4];
    [enc setVertexBytes:&lightCount length:sizeof(lightCount) atIndex:5];
    [enc setFragmentBytes:&lightCount length:sizeof(lightCount) atIndex:5];
    [enc setVertexBytes:ambientColor length:sizeof(ambientColor) atIndex:6];
    [enc setFragmentBytes:ambientColor length:sizeof(ambientColor) atIndex:6];
    [enc setVertexBytes:lightDirectionView length:sizeof(lightDirectionView) atIndex:7];
    [enc setFragmentBytes:lightDirectionView length:sizeof(lightDirectionView) atIndex:7];
    [enc setVertexBytes:lightColorArray length:sizeof(lightColorArray) atIndex:8];
    [enc setFragmentBytes:lightColorArray length:sizeof(lightColorArray) atIndex:8];

    const util::MATERIAL material = getReservedMaterialForCurrentRenderMetal();
    float materialDiffuse[4] = {material.Diffuse.r, material.Diffuse.g, material.Diffuse.b, material.Diffuse.a};
    float materialAmbient[4] = {material.Ambient.r, material.Ambient.g, material.Ambient.b, material.Ambient.a};
    float materialSpecular[4] = {material.Specular.r, material.Specular.g, material.Specular.b, material.Specular.a};
    float materialEmissive[4] = {material.Emissive.r, material.Emissive.g, material.Emissive.b, material.Emissive.a};
    float materialPower = material.Power;
    [enc setVertexBytes:materialDiffuse length:sizeof(materialDiffuse) atIndex:9];
    [enc setFragmentBytes:materialDiffuse length:sizeof(materialDiffuse) atIndex:9];
    [enc setVertexBytes:materialAmbient length:sizeof(materialAmbient) atIndex:10];
    [enc setFragmentBytes:materialAmbient length:sizeof(materialAmbient) atIndex:10];
    [enc setVertexBytes:materialSpecular length:sizeof(materialSpecular) atIndex:11];
    [enc setFragmentBytes:materialSpecular length:sizeof(materialSpecular) atIndex:11];
    [enc setVertexBytes:materialEmissive length:sizeof(materialEmissive) atIndex:12];
    [enc setFragmentBytes:materialEmissive length:sizeof(materialEmissive) atIndex:12];
    [enc setVertexBytes:&materialPower length:sizeof(materialPower) atIndex:13];
    [enc setFragmentBytes:&materialPower length:sizeof(materialPower) atIndex:13];
    [enc setVertexBytes:&lightMode length:sizeof(lightMode) atIndex:14];
    [enc setFragmentBytes:&lightMode length:sizeof(lightMode) atIndex:14];
    [enc setVertexBytes:lightPositionViewArray length:sizeof(lightPositionViewArray) atIndex:15];
    [enc setFragmentBytes:lightPositionViewArray length:sizeof(lightPositionViewArray) atIndex:15];
    [enc setVertexBytes:lightRadiusArray length:sizeof(lightRadiusArray) atIndex:16];
    [enc setFragmentBytes:lightRadiusArray length:sizeof(lightRadiusArray) atIndex:16];
    [enc setVertexBytes:&hasNormalMap length:sizeof(hasNormalMap) atIndex:17];
    [enc setFragmentBytes:&hasNormalMap length:sizeof(hasNormalMap) atIndex:17];
    float directionalColor[4] = {lightState.directionalColor.r, lightState.directionalColor.g,
                                  lightState.directionalColor.b, lightState.directionalColor.a};
    [enc setVertexBytes:directionalColor length:sizeof(directionalColor) atIndex:18];
    [enc setFragmentBytes:directionalColor length:sizeof(directionalColor) atIndex:18];
}

static const mbm::TEXTURE *getBoundTextureForRoleMetal(const mbm::BUFFER_GL *pBufferId,
                                                       const uint32_t subsetIndex,
                                                       const mbm::TEXTURE_ROLE role)
{
    if (pBufferId == nullptr)
        return nullptr;
    const uint32_t stageIndex = static_cast<uint32_t>(mbm::getTextureRoleBackendSlot(role));
    const mbm::TEXTURE *texture = pBufferId->getTextureByStage(stageIndex, subsetIndex);
    if (texture)
        return texture;
    return mbm::TEXTURE_MANAGER::getInstance()->getFallbackTexture(role);
}

static id<MTLTexture> getMetalTextureForRole(const mbm::BUFFER_GL *pBufferId,
                                             const uint32_t subsetIndex,
                                             const mbm::TEXTURE_ROLE role)
{
    const mbm::TEXTURE *texture = getBoundTextureForRoleMetal(pBufferId, subsetIndex, role);
    void *texturePointer = texture ? texture->getBackendTexturePointer() : nullptr;
    return texturePointer ? (__bridge id<MTLTexture>)texturePointer : nil;
}

static NSUInteger strideForFVF(mbm::FVF_PROVIDE_BY_ENGINE fvf)
{
    using F = mbm::FVF_PROVIDE_BY_ENGINE;
    switch (fvf)
    {
        case F::FVF_POS:        return 12;
        case F::FVF_POS_UV:     return 20;
        case F::FVF_POS_NOR:    return 24;
        case F::FVF_POS_NOR_UV: return 32;
        default:                return 12;
    }
}

static MTLPrimitiveType metalPrimitive(const uint32_t m)
{
    // Engine MODE_DRAW values: 0=points 1=lines 2=line_loop 3=line_strip
    //                          4=triangles 5=triangle_strip 6=triangle_fan
    switch (m)
    {
        case 0:  return MTLPrimitiveTypePoint;
        case 1:  return MTLPrimitiveTypeLine;
        case 2:  return MTLPrimitiveTypeLine;           // LINE_LOOP → Line (approx.)
        case 3:  return MTLPrimitiveTypeLineStrip;
        case 4:  return MTLPrimitiveTypeTriangle;
        case 5:  return MTLPrimitiveTypeTriangleStrip;
        default: return MTLPrimitiveTypeTriangle;
    }
}

static id<MTLSamplerState> getOrCreateSampler(mbm::SPECIFIC_AUX_CONTEXT_DEVICE* ctx)
{
    if (ctx->useNearestSampler)
    {
        if (!ctx->nearestSampler)
        {
            MTLSamplerDescriptor* sd = [MTLSamplerDescriptor new];
            sd.minFilter    = MTLSamplerMinMagFilterNearest;
            sd.magFilter    = MTLSamplerMinMagFilterNearest;
            sd.sAddressMode = MTLSamplerAddressModeRepeat;
            sd.tAddressMode = MTLSamplerAddressModeRepeat;
            ctx->nearestSampler = [ctx->mtlDevice newSamplerStateWithDescriptor:sd];
        }
        return ctx->nearestSampler;
    }
    if (!ctx->defaultSampler)
    {
        MTLSamplerDescriptor* sd = [MTLSamplerDescriptor new];
        sd.minFilter    = MTLSamplerMinMagFilterLinear;
        sd.magFilter    = MTLSamplerMinMagFilterLinear;
        sd.sAddressMode = MTLSamplerAddressModeClampToEdge;
        sd.tAddressMode = MTLSamplerAddressModeClampToEdge;
        ctx->defaultSampler = [ctx->mtlDevice newSamplerStateWithDescriptor:sd];
    }
    return ctx->defaultSampler;
}

// Maps engine CULL_MODE values (== GL constants) to MTLCullMode.
static MTLCullMode metalCullMode(uint32_t mode_cull_face)
{
    switch (mode_cull_face)
    {
        case 0x0404: return MTLCullModeFront;  // CULL_FRONT
        case 0x0405: return MTLCullModeBack;   // CULL_BACK
        case 0x0408: return MTLCullModeNone;   // CULL_FRONT_AND_BACK means render both sides
        default:     return MTLCullModeNone;   // 0 / unknown = no culling
    }
}

// Maps engine FACE_DIRECTION values (== GL constants) to MTLWinding.
static MTLWinding metalWinding(uint32_t mode_front_face_direction)
{
    // GL_CCW = 0x0901 → CCW front faces; GL_CW = 0x0900 → CW front faces.
    return (mode_front_face_direction == 0x0901)
        ? MTLWindingCounterClockwise
        : MTLWindingClockwise;
}

// Lazily creates a depth-stencil state: less-or-equal comparison, depth writes enabled.
// LessEqual (not Less) mirrors GLDepthFunc(GL_LEQUAL) used by all OpenGL ES platforms.
// This allows same-Z tiles in the same layer to overwrite each other so that transparent
// bricks do not block subsequently rendered bricks at the identical depth value.
static id<MTLDepthStencilState> getOrCreateDepthStencilState(mbm::SPECIFIC_AUX_CONTEXT_DEVICE* ctx)
{
    if (!ctx->defaultDepthStencilState)
    {
        MTLDepthStencilDescriptor* dsd = [MTLDepthStencilDescriptor new];
        dsd.depthCompareFunction = MTLCompareFunctionLessEqual;
        dsd.depthWriteEnabled    = YES;
        ctx->defaultDepthStencilState =
            [ctx->mtlDevice newDepthStencilStateWithDescriptor:dsd];
    }
    return ctx->defaultDepthStencilState;
}

// Lazily creates a depth-stencil state with depth test disabled (for particles).
// Mirrors OpenGL's glDisable(GL_DEPTH_TEST) used in renderParticle.
static id<MTLDepthStencilState> getOrCreateNoDepthState(mbm::SPECIFIC_AUX_CONTEXT_DEVICE* ctx)
{
    if (!ctx->noDepthStencilState)
    {
        MTLDepthStencilDescriptor* dsd = [MTLDepthStencilDescriptor new];
        dsd.depthCompareFunction = MTLCompareFunctionAlways;
        dsd.depthWriteEnabled    = NO;
        ctx->noDepthStencilState =
            [ctx->mtlDevice newDepthStencilStateWithDescriptor:dsd];
    }
    return ctx->noDepthStencilState;
}

static id<MTLDepthStencilState> getOrCreateFluidDepthReadState(mbm::SPECIFIC_AUX_CONTEXT_DEVICE* ctx)
{
    if (!ctx->fluidDepthReadState)
    {
        MTLDepthStencilDescriptor* dsd = [MTLDepthStencilDescriptor new];
        dsd.depthCompareFunction = MTLCompareFunctionLessEqual;
        dsd.depthWriteEnabled = NO;
        ctx->fluidDepthReadState = [ctx->mtlDevice newDepthStencilStateWithDescriptor:dsd];
    }
    return ctx->fluidDepthReadState;
}

// Thin ObjC wrapper that stores two PSOs for one compiled program:
//   standardPSO  — standard alpha blend (src_alpha * src + (1-src_alpha) * dst)
//   additivePSO  — additive blend       (src_alpha * src + 1 * dst)
// Both are immutable MTLRenderPipelineState objects.
// 'ptrShaderSpecific' on SHADER holds a CF-retained reference to one of these.
@interface MBMPSOPair : NSObject
@property (nonatomic, strong) id<MTLRenderPipelineState> standardPSO;
@property (nonatomic, strong) id<MTLRenderPipelineState> additivePSO;
#if USE_NORMAL_MAPPING_3D
@property (nonatomic, assign) bool normalMapping;
#endif
@property (nonatomic, assign) uint32_t skeletalPaletteSize;
@property (nonatomic, assign) uint32_t morphTargetCount;
@property (nonatomic, assign) bool morphTextureBlend;
@property (nonatomic, assign) mbm::SKELETAL_SHADER_METHOD skeletalMethod;
@end
@implementation MBMPSOPair
@end

static id<MTLBuffer> makeMetalSkeletalPalette(mbm::SPECIFIC_AUX_CONTEXT_DEVICE *context,
                                               MBMPSOPair *pair, const float *rows,
                                               const uint32_t floatCount)
{
    if (!pair || pair.skeletalPaletteSize == 0)
        return nil;
    const uint32_t floatsPerBone = pair.skeletalMethod == mbm::SKELETAL_SHADER_METHOD::DQS_RIGID ? 8u : 12u;
    const uint32_t expected = pair.skeletalPaletteSize * floatsPerBone;
    if (rows && floatCount != expected)
        return nil;
    if (rows)
        return [context->mtlDevice newBufferWithBytes:rows length:expected * sizeof(float)
                                               options:MTLResourceStorageModeShared];
    std::vector<float> identity(expected, 0.0f);
    for (uint32_t bone = 0; bone < pair.skeletalPaletteSize; ++bone)
    {
        if (pair.skeletalMethod == mbm::SKELETAL_SHADER_METHOD::DQS_RIGID)
            identity[(bone * 8u) + 3u] = 1.0f;
        else
        {
            identity[(bone * 12u) + 0u] = 1.0f;
            identity[(bone * 12u) + 5u] = 1.0f;
            identity[(bone * 12u) + 10u] = 1.0f;
        }
    }
    return [context->mtlDevice newBufferWithBytes:identity.data() length:expected * sizeof(float)
                                           options:MTLResourceStorageModeShared];
}

// Compile one MTLRenderPipelineState.  When additive==true the destination blend
// factor for both RGB and alpha is MTLBlendFactorOne, matching OpenGL BLEND_ONE:
//   glBlendFunc(GL_SRC_ALPHA, GL_ONE).
static id<MTLRenderPipelineState> compileSinglePSO(
    id<MTLDevice> device,
    id<MTLFunction> vertFn,
    id<MTLFunction> fragFn,
    MTLVertexDescriptor* vtxDesc,
    MTLPixelFormat colorFmt,
    bool additive)
{
    MTLRenderPipelineDescriptor* psd = [[MTLRenderPipelineDescriptor alloc] init];
    psd.label            = @"MBM";
    psd.vertexFunction   = vertFn;
    psd.fragmentFunction = fragFn;
    psd.vertexDescriptor = vtxDesc;
    psd.colorAttachments[0].pixelFormat          = colorFmt;
    psd.colorAttachments[0].blendingEnabled      = YES;
    psd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    if (additive)
    {
        psd.colorAttachments[0].destinationRGBBlendFactor   = MTLBlendFactorOne;
        psd.colorAttachments[0].sourceAlphaBlendFactor      = MTLBlendFactorSourceAlpha;
        psd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    }
    else
    {
        psd.colorAttachments[0].destinationRGBBlendFactor   = MTLBlendFactorOneMinusSourceAlpha;
        psd.colorAttachments[0].sourceAlphaBlendFactor      = MTLBlendFactorOne;
        psd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    }
    psd.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    NSError* err = nil;
    id<MTLRenderPipelineState> pso =
        [device newRenderPipelineStateWithDescriptor:psd error:&err];
    if (!pso)
        ERROR_LOG("Metal: pipeline state error: %s", [[err localizedDescription] UTF8String]);
    return pso;
}

// Builds only the vertex preamble (header + vert_main) for a given FVF.
// Returns the MSL 'struct VIn { ... };' declaration matching the given FVF.
// Prewritten VS programs (scale.vs, simple texture.vs) hardcode attribute(1)=uv
// which is wrong for FVF_POS_NOR_UV where attribute(1) is the normal and
// attribute(2) is the UV in the interleaved vertex buffer.
static NSString* vinStructForFVF(mbm::FVF_PROVIDE_BY_ENGINE fvf)
{
    using F = mbm::FVF_PROVIDE_BY_ENGINE;
    const bool hasNor = (fvf == F::FVF_POS_NOR || fvf == F::FVF_POS_NOR_UV);
    const bool hasUV  = (fvf == F::FVF_POS_UV  || fvf == F::FVF_POS_NOR_UV);
    NSMutableString* s = [NSMutableString stringWithString:@"struct VIn { float3 pos [[attribute(0)]];"];
    if (hasNor) [s appendString:@" float3 nor [[attribute(1)]];"];
    if (hasNor && hasUV) [s appendString:@" float2 uv [[attribute(2)]];"];
    else if (hasUV)      [s appendString:@" float2 uv [[attribute(1)]];"];
    [s appendString:@" };"];
    return s;
}

// Replaces the 'struct VIn { ... };' block in 'vsStr' with the FVF-correct version.
// This fixes prewritten VS programs whose VIn has hardcoded attribute indices.
static NSString* patchVInStruct(NSString* vsStr, mbm::FVF_PROVIDE_BY_ENGINE fvf)
{
    NSRange vinBegin = [vsStr rangeOfString:@"struct VIn"];
    if (vinBegin.location == NSNotFound) return vsStr;
    NSRange searchFrom = NSMakeRange(vinBegin.location, vsStr.length - vinBegin.location);
    NSRange vinClose = [vsStr rangeOfString:@"};" options:0 range:searchFrom];
    if (vinClose.location == NSNotFound) return vsStr;
    NSUInteger endPos = vinClose.location + vinClose.length;
    NSRange vinFullRange = NSMakeRange(vinBegin.location, endPos - vinBegin.location);
    return [vsStr stringByReplacingCharactersInRange:vinFullRange withString:vinStructForFVF(fvf)];
}

// Builds the MSL source for the default shader matching the given FVF.
static NSString* defaultMSLSource(mbm::FVF_PROVIDE_BY_ENGINE fvf, const bool useReservedLightScaffolding,
                                  const uint32_t skeletalPaletteSize,
                                  const mbm::SKELETAL_SHADER_METHOD skeletalMethod, const bool normalMapping,
                                  const uint32_t morphTargets = 0, const uint32_t morphWidth = 0,
                                  const uint32_t morphRows = 0, const bool morphNormals = false,
                                  const bool morphTextureBlend = false)
{
    using F = mbm::FVF_PROVIDE_BY_ENGINE;
    const bool hasNor = (fvf == F::FVF_POS_NOR || fvf == F::FVF_POS_NOR_UV);
    const bool hasUV  = (fvf == F::FVF_POS_UV  || fvf == F::FVF_POS_NOR_UV);
    if (morphTextureBlend && !hasUV)
        return nil;

#if USE_NORMAL_MAPPING_3D
    const char *normalExpression = normalMapping
        ? "mbmMappedNormal(in.nor,in.tangentView,in.uv,TextureNormal,samp,NormalMapSettings)"
        : "normalize(in.nor)";
#else
    (void)normalMapping;
    const char *normalExpression = "normalize(in.nor)";
#endif
    NSMutableString* src = [NSMutableString stringWithString:
        @"#include <metal_stdlib>\n"
         "using namespace metal;\n"
         "struct Uniforms { float4x4 mvpMatrix; float4x4 mvMatrix; float4 color; };\n"];

#if USE_NORMAL_MAPPING_3D
    if (normalMapping) [src appendString:[NSString stringWithUTF8String:mbm::normal_map::functionsMetal()]];
#endif

    // vertex input struct
    [src appendString:@"struct VIn { float3 pos [[attribute(0)]];"];
    if (hasNor) [src appendString:@" float3 nor [[attribute(1)]];"];
    if (hasNor && hasUV) [src appendString:@" float2 uv [[attribute(2)]];"];
    else if (hasUV)      [src appendString:@" float2 uv [[attribute(1)]];"];
    if (skeletalPaletteSize > 0)
        [src appendString:@" float4 boneIndices [[attribute(3)]]; float4 boneWeights [[attribute(4)]];"];
    [src appendString:@" };\n"];

    if (skeletalPaletteSize > 0)
    {
        std::string skeletalFunctions;
        mbm::skeletal::appendMetalSkeletalFunctions(skeletalFunctions, skeletalMethod);
        [src appendString:[NSString stringWithUTF8String:skeletalFunctions.c_str()]];
    }

    // vertex output struct
    [src appendString:@"struct VOut { float4 pos [[position]];"];
#if USE_NORMAL_MAPPING_3D
    if (normalMapping) [src appendString:@" float4 tangentView;"];
#endif
    if (hasNor && useReservedLightScaffolding) [src appendString:@" float3 nor;"];
    if (hasUV)  [src appendString:@" float2 uv;"];
    if (useReservedLightScaffolding && (hasUV || hasNor)) [src appendString:@" float3 positionView;"];
    [src appendString:@" };\n"];

    // vertex function
    [src appendString:
        @"vertex VOut vert_main(VIn in [[stage_in]], constant Uniforms& u [[buffer(1)]]"];
#if USE_NORMAL_MAPPING_3D
    if (normalMapping) [src appendString:@", uint vertexId [[vertex_id]], device const float4* tangents [[buffer(20)]], constant float4& NormalMapSettings [[buffer(21)]]"];
#endif
    if (skeletalPaletteSize > 0)
        [src appendFormat:@", device const float4* bonePalette [[buffer(%u)]]",
                          METAL_SKINNING_PALETTE_BUFFER_INDEX];
    if (morphTargets)
        [src appendString:@", uint morphVertexId [[vertex_id]], texture2d<float, access::read> morphDeltas [[texture(6)]], constant float* morphWeights [[buffer(22)]], constant uint& morphVertexOffset [[buffer(23)]]"];
    [src appendString:@") {\n  VOut out;\n"];
    if (morphTargets)
    {
        std::string deformation;
        mbm::morph::appendMetalMorphDeformation(deformation, morphTargets, morphWidth,
                                                 morphRows, morphNormals && hasNor);
        [src appendString:[NSString stringWithUTF8String:deformation.c_str()]];
    }
    if (skeletalPaletteSize == 0)
        [src appendString:@"  float4 skinnedPosition=float4(in.pos,1.0f);\n"];
    else
    {
        std::string skeletalDeformation;
        mbm::skeletal::appendMetalSkeletalDeformation(skeletalDeformation, skeletalMethod,
                                                       hasNor && useReservedLightScaffolding);
        [src appendString:[NSString stringWithUTF8String:skeletalDeformation.c_str()]];
    }
    [src appendString:@"  out.pos = u.mvpMatrix * skinnedPosition;\n"];
    if (hasNor && useReservedLightScaffolding)
    {
        if (skeletalPaletteSize == 0)
            [src appendString:@"  float3 skinnedNormal=in.nor;\n"];
        [src appendString:@"  out.nor = (u.mvMatrix * float4(skinnedNormal,0.0f)).xyz;\n"];
    }
#if USE_NORMAL_MAPPING_3D
    if (normalMapping)
        [src appendString:@"  out.tangentView = float4(0);\n"
                          "  {\n"
                          "    float3x3 m = float3x3(u.mvMatrix[0].xyz,u.mvMatrix[1].xyz,u.mvMatrix[2].xyz);\n"
                          "    float3 a=cross(m[1],m[2]), b=cross(m[2],m[0]), c=cross(m[0],m[1]);\n"
                          "    float det=dot(m[0],a);\n"
                          "    if (abs(det)>0.00000001f) {\n"
                          "      out.nor = (float3x3(a,b,c)*in.nor)/det;\n"
                          "      float4 t=NormalMapSettings.w != 0 ? tangents[vertexId] : float4(0);\n"
                          "      out.tangentView=float4(m*t.xyz,t.w*sign(det));\n"
                          "    }\n"
                          "  }\n"];
#endif
#if USE_NORMAL_MAPPING_3D
    if (!normalMapping && hasNor && hasUV && useReservedLightScaffolding && skeletalPaletteSize == 0)
        [src appendString:@" {float3x3 m=float3x3(u.mvMatrix[0].xyz,u.mvMatrix[1].xyz,u.mvMatrix[2].xyz);"
                          "float3 a=cross(m[1],m[2]), b=cross(m[2],m[0]), c=cross(m[0],m[1]);"
                          "float det=dot(m[0],a);if(abs(det)>0.00000001f)out.nor=(float3x3(a,b,c)*in.nor)/det;}\n"];
#endif
    if (hasUV)  [src appendString:@"  out.uv = in.uv;\n"];
    if (useReservedLightScaffolding && (hasUV || hasNor)) [src appendString:@"  out.positionView = (u.mvMatrix * skinnedPosition).xyz;\n"];
    [src appendString:@"  return out;\n}\n"];

    // fragment function
    if (hasUV)
    {
        const char *textureDiffuseName =
            mbm::getTextureRoleShaderName(mbm::TEXTURE_ROLE_DIFFUSE, mbm::SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);
        [src appendString:
            @"fragment float4 frag_main(VOut in [[stage_in]],"
             " sampler samp [[sampler(0)]],"
             " constant Uniforms& u [[buffer(1)]]"];
        [src appendFormat:@", texture2d<float> %s [[texture(0)]]", textureDiffuseName];
        if (morphTextureBlend)
            [src appendString:@", texture2d<float> MorphTextureTarget [[texture(7)]],"
                              " sampler MorphTextureSampler [[sampler(7)]],"
                              " constant float& MorphTextureBlendWeight [[buffer(24)]]"];
        if (useReservedLightScaffolding == false)
        {
            if (morphTextureBlend)
                [src appendFormat:@") {\n  float4 sourceColor=%s.sample(samp,in.uv);"
                                  "float4 targetColor=MorphTextureTarget.sample(MorphTextureSampler,in.uv);"
                                  "return mix(sourceColor,targetColor,clamp(MorphTextureBlendWeight,0.0f,1.0f))*u.color;\n}\n",
                                  textureDiffuseName];
            else
                [src appendFormat:@") {\n  return %s.sample(samp, in.uv) * u.color;\n}\n", textureDiffuseName];
        }
        else
        {
            const char *textureNormalName =
                mbm::getTextureRoleShaderName(mbm::TEXTURE_ROLE_NORMAL, mbm::SHADER_TEXTURE_NAMING_SEMANTIC_ROLE);
            [src appendFormat:@", texture2d<float> %s [[texture(2)]]", textureNormalName];
            [src appendString:@", constant int& LightEnabled [[buffer(4)]],"
                              " constant float4& AmbientColor [[buffer(6)]],"
                              " constant float3& LightDirectionView [[buffer(7)]],"
                              " constant float4& MaterialDiffuse [[buffer(9)]],"
                              " constant float4& MaterialAmbient [[buffer(10)]],"
                              " constant float4& MaterialSpecular [[buffer(11)]],"
                              " constant float4& MaterialEmissive [[buffer(12)]],"
                              " constant float& MaterialPower [[buffer(13)]],"
                              " constant int& LightMode [[buffer(14)]],"
                              " constant int& HasNormalMap [[buffer(17)]]"];
            [src appendString:@", constant float4* LightColor [[buffer(8)]],"
                              " constant float3* LightPositionView [[buffer(15)]],"
                              " constant float* LightRadius [[buffer(16)]],"
                              " constant int& LightCount [[buffer(5)]]"];
            if (hasNor)
                [src appendString:@", constant float4& DirectionalColor [[buffer(18)]]"];
#if USE_NORMAL_MAPPING_3D
            if (normalMapping) [src appendString:@", constant float4& NormalMapSettings [[buffer(21)]]"];
#endif
            [src appendFormat:@") {\n  float4 texColor = %s.sample(samp, in.uv) * u.color;\n",
                              textureDiffuseName];
            if (morphTextureBlend)
                [src appendString:@"  texColor = mix(texColor,MorphTextureTarget.sample(MorphTextureSampler,in.uv)*u.color,clamp(MorphTextureBlendWeight,0.0f,1.0f));\n"];
            [src appendString:@"  if (LightEnabled == 0 || LightMode == 0) return texColor;\n"
                              "  float3 base = texColor.rgb * MaterialDiffuse.rgb;\n"
                              "  float3 light = AmbientColor.rgb * MaterialAmbient.rgb;\n"
                              "  float3 specular = float3(0.0f);\n"];
            if (hasNor)
            {
                // LightMode == 1 (3D): directional (DirectionalColor, independent of the point-light
                // array below so the two don't clobber each other) combined with any selected point
                // lights, in one pass. LightMode == 2 (2D) falls through to the pre-existing,
                // untouched point-only block below via the "else".
                [src appendFormat:@"  if (LightMode == 1) {\n"
                                  "    float3 normalView = %s;\n"
                                  "    float3 viewDir = normalize(-in.positionView);\n"
                                  "    float3 lightTravel = normalize(LightDirectionView);\n"
                                  "    float diffuse = max(dot(normalView, -lightTravel), 0.0);\n"
                                  "    light += DirectionalColor.rgb * diffuse;\n"
                                  "    if (diffuse > 0.0f && MaterialPower > 0.0f) {\n"
                                  "      float3 lightDir = normalize(-lightTravel);\n"
                                  "      float3 halfDir = normalize(lightDir + viewDir);\n"
                                  "      float spec = pow(max(dot(normalView, halfDir), 0.0f), MaterialPower);\n"
                                  "      specular += DirectionalColor.rgb * MaterialSpecular.rgb * spec;\n"
                                  "    }\n"
                                  "    for (int i = 0; i < %u; ++i) {\n"
                                  "      if (i >= LightCount) break;\n"
                                  "      float3 toLight = LightPositionView[i] - in.positionView;\n"
                                  "      float dist = length(toLight);\n"
                                  "      if (LightRadius[i] > 0.0001f) {\n"
                                  "        float3 pLightDir = toLight / max(dist, 0.0001f);\n"
                                  "        float pDiffuse = max(dot(normalView, pLightDir), 0.0f);\n"
                                  "        float attenuation = 1.0f - clamp(dist / LightRadius[i], 0.0f, 1.0f);\n"
                                  "        attenuation *= attenuation;\n"
                                  "        light += LightColor[i].rgb * pDiffuse * attenuation;\n"
                                  "        if (pDiffuse > 0.0f && MaterialPower > 0.0f) {\n"
                                  "          float3 pHalfDir = normalize(pLightDir + viewDir);\n"
                                  "          float pSpec = pow(max(dot(normalView, pHalfDir), 0.0f), MaterialPower);\n"
                                  "          specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;\n"
                                  "        }\n"
                                  "      }\n"
                                  "    }\n"
                                  "  } else {\n", normalExpression, static_cast<unsigned int>(mbm::DEFAULT_SUPPORTED_MAX_LIGHTS)];
            }
            else
            {
                [src appendString:@"  if (LightMode == 2) {\n"];
            }
            [src appendFormat:@"    float3 normalView = float3(0.0, 0.0, 1.0);\n"
                              "    if (HasNormalMap != 0) normalView = normalize((%s.sample(samp, in.uv).xyz * 2.0f) - 1.0f);\n"
                              "    for (int i = 0; i < %u; ++i) {\n"
                              "      if (i >= LightCount) break;\n"
                              "      float3 toLight = LightPositionView[i] - in.positionView;\n"
                              "      float dist = length(toLight);\n"
                              "      if (LightRadius[i] > 0.0001f) {\n"
                              "        float3 lightDir = toLight / max(dist, 0.0001f);\n"
                              "        float diffuse = HasNormalMap != 0 ? max(dot(normalView, lightDir), 0.0f) : 1.0f;\n"
                              "        float attenuation = 1.0f - clamp(dist / LightRadius[i], 0.0f, 1.0f);\n"
                              "        attenuation *= attenuation;\n"
                              "        light += LightColor[i].rgb * diffuse * attenuation;\n"
                              "        if (diffuse > 0.0f && MaterialPower > 0.0f) {\n"
                              "          float3 viewDir = normalize(-in.positionView);\n"
                              "          float3 halfDir = normalize(lightDir + viewDir);\n"
                              "          float spec = pow(max(dot(normalView, halfDir), 0.0f), MaterialPower);\n"
                              "          specular += LightColor[i].rgb * MaterialSpecular.rgb * spec * attenuation;\n"
                              "        }\n"
                              "      }\n"
                              "    }\n"
                              "  }\n"
                              "  float3 litColor = clamp((base * clamp(light, 0.0f, 1.0f)) + MaterialEmissive.rgb + specular, 0.0f, 1.0f);\n"
                              "  return float4(litColor, texColor.a * MaterialDiffuse.a);\n}\n",
                              textureNormalName, static_cast<unsigned int>(mbm::DEFAULT_SUPPORTED_MAX_LIGHTS)];
        }
    }
    else
    {
        [src appendString:
            @"fragment float4 frag_main(VOut in [[stage_in]],"
             " constant Uniforms& u [[buffer(1)]]"];
        if (hasNor && useReservedLightScaffolding)
        {
            [src appendString:@", constant int& LightEnabled [[buffer(4)]],"
                              " constant float4& AmbientColor [[buffer(6)]],"
                              " constant float3& LightDirectionView [[buffer(7)]],"
                              " constant float4& DirectionalColor [[buffer(18)]],"
                              " constant float4* LightColor [[buffer(8)]],"
                              " constant float3* LightPositionView [[buffer(15)]],"
                              " constant float* LightRadius [[buffer(16)]],"
                              " constant int& LightCount [[buffer(5)]],"
                              " constant float4& MaterialDiffuse [[buffer(9)]],"
                              " constant float4& MaterialAmbient [[buffer(10)]],"
                              " constant float4& MaterialSpecular [[buffer(11)]],"
                              " constant float4& MaterialEmissive [[buffer(12)]],"
                              " constant float& MaterialPower [[buffer(13)]],"
                              " constant int& LightMode [[buffer(14)]]"];
        }
        [src appendString:@") {\n"];
        if (hasNor && useReservedLightScaffolding)
        {
            [src appendFormat:@"  if (LightEnabled == 0 || LightMode == 0) return u.color;\n"
                              "  float3 normalView = normalize(in.nor);\n"
                              "  float3 viewDir = normalize(-in.positionView);\n"
                              "  float3 lightTravel = normalize(LightDirectionView);\n"
                              "  float diffuse = max(dot(normalView, -lightTravel), 0.0);\n"
                              "  float3 base = MaterialDiffuse.rgb;\n"
                              "  float3 light = (AmbientColor.rgb * MaterialAmbient.rgb) + (DirectionalColor.rgb * diffuse);\n"
                              "  float3 specular = float3(0.0f);\n"
                              "  if (diffuse > 0.0f && MaterialPower > 0.0f) {\n"
                              "    float3 lightDir = normalize(-lightTravel);\n"
                              "    float3 halfDir = normalize(lightDir + viewDir);\n"
                              "    float spec = pow(max(dot(normalView, halfDir), 0.0f), MaterialPower);\n"
                              "    specular = DirectionalColor.rgb * MaterialSpecular.rgb * spec;\n"
                              "  }\n"
                              "  for (int i = 0; i < %u; ++i) {\n"
                              "    if (i >= LightCount) break;\n"
                              "    float3 toLight = LightPositionView[i] - in.positionView;\n"
                              "    float dist = length(toLight);\n"
                              "    if (LightRadius[i] > 0.0001f) {\n"
                              "      float3 pLightDir = toLight / max(dist, 0.0001f);\n"
                              "      float pDiffuse = max(dot(normalView, pLightDir), 0.0f);\n"
                              "      float attenuation = 1.0f - clamp(dist / LightRadius[i], 0.0f, 1.0f);\n"
                              "      attenuation *= attenuation;\n"
                              "      light += LightColor[i].rgb * pDiffuse * attenuation;\n"
                              "      if (pDiffuse > 0.0f && MaterialPower > 0.0f) {\n"
                              "        float3 pHalfDir = normalize(pLightDir + viewDir);\n"
                              "        float pSpec = pow(max(dot(normalView, pHalfDir), 0.0f), MaterialPower);\n"
                              "        specular += LightColor[i].rgb * MaterialSpecular.rgb * pSpec * attenuation;\n"
                              "      }\n"
                              "    }\n"
                              "  }\n"
                              "  float3 litColor = clamp((base * clamp(light, 0.0f, 1.0f)) + MaterialEmissive.rgb + specular, 0.0f, 1.0f);\n"
                              "  return float4(litColor, MaterialDiffuse.a);\n}\n",
                              static_cast<unsigned int>(mbm::DEFAULT_SUPPORTED_MAX_LIGHTS)];
        }
        else
        {
            [src appendString:@"  return u.color;\n}\n"];
        }
    }
    return src;
}

#if USE_NORMAL_MAPPING_3D
// Slots 20/21 are private and do not overlap lighting (4-18) or skinning (19).
static void resetNormalMapMetal(id<MTLRenderCommandEncoder> enc)
{
    const float zero[4] = {};
    [enc setVertexBytes:zero length:sizeof(zero) atIndex:20];
    [enc setVertexBytes:zero length:sizeof(zero) atIndex:21];
    [enc setFragmentBytes:zero length:sizeof(zero) atIndex:21];
}

static bool drawNormalMapMetal(id<MTLRenderCommandEncoder> enc, const mbm::BUFFER_GL *buffer,
                               const uint32_t subset)
{
    auto *backend = buffer->getBackendBuffer();
    mbm::LIGHT_STATE light;
    mbm::LIGHT_TARGET target = mbm::LIGHT_TARGET_3D;
    auto *device = mbm::DEVICE::getInstance();
    const bool lit = device->getLightStateForCurrentRender(light) && light.enabled;
    device->getLightTargetForCurrentRender(target);
    if (!lit || target != mbm::LIGHT_TARGET_3D || !buffer->getTextureByStage(2, subset) ||
        subset >= backend->normalMapSubsets.size())
    {
        resetNormalMapMetal(enc);
        return false;
    }
    const auto &prepared = backend->normalMapSubsets[subset];
    if (prepared.strength <= 0 || prepared.batches.empty())
    {
        resetNormalMapMetal(enc);
        return false;
    }
    const float scale = std::max(1.0f, prepared.strength);
    const float settings[4] = {static_cast<float>(prepared.greenSign), prepared.strength/scale, 1.0f/scale, 1.0f};
    [enc setVertexBytes:settings length:sizeof(settings) atIndex:21];
    [enc setFragmentBytes:settings length:sizeof(settings) atIndex:21];
    for (const auto &batch : prepared.batches)
    {
        [enc setVertexBuffer:batch.vertices offset:0 atIndex:0];
        [enc setVertexBuffer:batch.tangents offset:0 atIndex:20];
        [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:batch.indexCount
                         indexType:MTLIndexTypeUInt16 indexBuffer:batch.indices indexBufferOffset:0];
    }
    return true;
}

#endif
// MTLVertexDescriptor for the interleaved vertex layout used by loadBuffer().
static MTLVertexDescriptor* buildVtxDesc(mbm::FVF_PROVIDE_BY_ENGINE fvf,
                                         const bool skeletal)
{
    using F = mbm::FVF_PROVIDE_BY_ENGINE;
    const bool hasNor = (fvf == F::FVF_POS_NOR || fvf == F::FVF_POS_NOR_UV);
    const bool hasUV  = (fvf == F::FVF_POS_UV  || fvf == F::FVF_POS_NOR_UV);

    MTLVertexDescriptor* vd = [MTLVertexDescriptor new];
    vd.attributes[0].format      = MTLVertexFormatFloat3;
    vd.attributes[0].offset      = 0;
    vd.attributes[0].bufferIndex = 0;

    NSUInteger off     = 12;
    uint32_t   attrIdx = 1;
    if (hasNor)
    {
        vd.attributes[attrIdx].format      = MTLVertexFormatFloat3;
        vd.attributes[attrIdx].offset      = off;
        vd.attributes[attrIdx].bufferIndex = 0;
        ++attrIdx; off += 12;
    }
    if (hasUV)
    {
        vd.attributes[attrIdx].format      = MTLVertexFormatFloat2;
        vd.attributes[attrIdx].offset      = off;
        vd.attributes[attrIdx].bufferIndex = 0;
    }
    vd.layouts[0].stride       = strideForFVF(fvf);
    vd.layouts[0].stepFunction = MTLVertexStepFunctionPerVertex;
    if (skeletal)
    {
        vd.attributes[3].format = MTLVertexFormatFloat4;
        vd.attributes[3].offset = 0;
        vd.attributes[3].bufferIndex = 2;
        vd.attributes[4].format = MTLVertexFormatFloat4;
        vd.attributes[4].offset = 4 * sizeof(float);
        vd.attributes[4].bufferIndex = 2;
        vd.layouts[2].stride = 8 * sizeof(float);
        vd.layouts[2].stepFunction = MTLVertexStepFunctionPerVertex;
    }
    return vd;
}

// Fills 'out' with an interleaved vertex buffer for 'count' vertices.
// Layout: [pos(3f)] [nor(3f)?] [uv(2f)?]
static void buildInterleavedVB(uint8_t* out, const NSUInteger stride,
                               const mbm::VEC3* pos, const mbm::VEC3* nor, const mbm::VEC2* uv,
                               const uint32_t count)
{
    for (uint32_t i = 0; i < count; ++i)
    {
        auto* p = reinterpret_cast<float*>(out + (NSUInteger)i * stride);
        p[0] = pos[i].x; p[1] = pos[i].y; p[2] = pos[i].z;
        if (nor) { p[3] = nor[i].x; p[4] = nor[i].y; p[5] = nor[i].z;
                   if (uv) { p[6] = uv[i].x; p[7] = uv[i].y; } }
        else if (uv) { p[3] = uv[i].x; p[4] = uv[i].y; }
    }
}

// -----------------------------------------------------------------------------

namespace mbm
{
#if USE_NORMAL_MAPPING_3D
    bool normal_map::uploadBackend(BUFFER_GL *buffer, const VEC3 *positions, const VEC3 *normals,
                                 const VEC2 *uv, const PREPARED &prepared)
    {
        auto *ctx = getMetalCtx();
        auto *backend = buffer ? buffer->getBackendBuffer() : nullptr;
        if (!ctx || !ctx->mtlDevice || !backend || !positions || !normals || !uv) return false;
        std::vector<BUFFER_SPECIFIC::NORMAL_SUBSET> pending(buffer->totalSubset);
        struct VERTEX { VEC3 position; VEC3 normal; VEC2 uv; };
        static_assert(sizeof(VERTEX) == 32, "Metal source vertex layout");
        for (const auto &source : prepared.batches)
        {
            if (source.subset >= pending.size() || source.sourceVertices.empty() || source.indices.empty() ||
                source.sourceVertices.size() != source.tangents.size()) return false;
            std::vector<VERTEX> vertices(source.sourceVertices.size());
            for (size_t i = 0; i < vertices.size(); ++i)
            {
                const uint32_t index = source.sourceVertices[i];
                if (index >= buffer->sizeOfArrayVertex) return false;
                vertices[i] = {positions[index], normals[index], uv[index]};
            }
            for (const auto index : source.indices)
                if (index >= vertices.size()) return false;
            auto &batch = pending[source.subset].batches.emplace_back();
            batch.vertices = [ctx->mtlDevice newBufferWithBytes:vertices.data() length:vertices.size()*sizeof(VERTEX) options:MTLResourceStorageModeShared];
            batch.tangents = [ctx->mtlDevice newBufferWithBytes:source.tangents.data() length:source.tangents.size()*sizeof(TANGENT) options:MTLResourceStorageModeShared];
            batch.indices = [ctx->mtlDevice newBufferWithBytes:source.indices.data() length:source.indices.size()*sizeof(uint16_t) options:MTLResourceStorageModeShared];
            batch.indexCount = source.indices.size();
            if (!batch.vertices || !batch.tangents || !batch.indices) return false;
        }
        backend->normalMapSubsets.swap(pending);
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
    // ---- BUFFER_GL constructor / destructor ----

    BUFFER_GL::BUFFER_GL() :
        indexStartIB(nullptr),
        indexCountIB(nullptr),
        vertexStartVB(nullptr),
        vertexCountVB(nullptr),
        sizeOfArrayVertex(0),
        fvf(FVF_PROVIDE_BY_ENGINE::FVF_POS_UV),
        mode_draw(0),              // MTLPrimitiveTypeTriangle will be set per-draw
        mode_cull_face(0),
        mode_front_face_direction(0),
        totalSubset(0),
        initializedIndexBuffer(false)
    {
        setBackendBuffer(new BUFFER_SPECIFIC());
    }

    BUFFER_GL::~BUFFER_GL()
    {
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        if (backendBuffer)
        {
            delete static_cast<BUFFER_SPECIFIC*>(backendBuffer);
        }
        setBackendBuffer(nullptr);
        texturesByStage.clear();
    }

    // ---- BUFFER_GL backend methods ---- (Must be provided by each backend)

    void BUFFER_GL::release()
    {
#if USE_NORMAL_MAPPING_3D
        normal_map::discardSource(this);
#endif
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        if (backendBuffer) backendBuffer->release();
        totalSubset = 0;
    }

    bool BUFFER_GL::loadBuffer(const VEC3* vertex, const VEC3* normal, const VEC2* uv,
                               const uint32_t sizeOfArrayVertex, const uint32_t totalSubsets,
                               const int* vertexStartSubset, const int* vertexCountSubset,
                               const util::INFO_DRAW_MODE* info_draw_mode, const bool isDynamic)
    {
        release();
        if (!vertex || !sizeOfArrayVertex || !totalSubsets || !vertexStartSubset || !vertexCountSubset)
            return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->mtlDevice) return false;

        this->totalSubset = totalSubsets;
        this->initializeVertexBufferControl(totalSubsets, sizeOfArrayVertex,
                                            vertexStartSubset, vertexCountSubset, info_draw_mode);
        this->fvf = normal && uv ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV
                  : normal       ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR
                  : uv           ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV
                                 : FVF_PROVIDE_BY_ENGINE::FVF_POS;

        const NSUInteger stride  = strideForFVF(this->fvf);
        const NSUInteger bufSize = (NSUInteger)sizeOfArrayVertex * stride;
        auto* data = new uint8_t[bufSize];
        buildInterleavedVB(data, stride, vertex, normal, uv, sizeOfArrayVertex);

        const MTLResourceOptions opts = isDynamic
            ? MTLResourceStorageModeShared
            : MTLResourceStorageModeShared; // shared is fine for both on Apple Silicon
        id<MTLBuffer> vbuf = [ctx->mtlDevice newBufferWithBytes:data length:bufSize options:opts];
        delete[] data;
        if (!vbuf) return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->vertexBuffer = vbuf;
        backendBuffer->vertexCount  = sizeOfArrayVertex;
        return true;
    }

    bool BUFFER_GL::loadBuffer(const VEC3* vertex, const VEC3* normal, const VEC2* uv,
                               const uint32_t sizeOfArrayVertex, const uint16_t* arrayIndices,
                               const unsigned int totalSubsets, const int* indexStartSubset,
                               const int* indexCountSubset, const util::INFO_DRAW_MODE* info_draw_mode)
    {
        release();
        if (!vertex || !sizeOfArrayVertex || !arrayIndices || !totalSubsets ||
            !indexStartSubset || !indexCountSubset)
            return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->mtlDevice) return false;

        this->totalSubset = totalSubsets;
        this->initializeIndexBufferControl(totalSubsets, sizeOfArrayVertex,
                                           indexStartSubset, indexCountSubset, info_draw_mode);
        this->fvf = normal && uv ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV
                  : normal       ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR
                  : uv           ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV
                                 : FVF_PROVIDE_BY_ENGINE::FVF_POS;

        // Build interleaved vertex buffer
        const NSUInteger stride  = strideForFVF(this->fvf);
        const NSUInteger vbufSz  = (NSUInteger)sizeOfArrayVertex * stride;
        auto* vdata = new uint8_t[vbufSz];
        buildInterleavedVB(vdata, stride, vertex, normal, uv, sizeOfArrayVertex);
        id<MTLBuffer> vbuf = [ctx->mtlDevice newBufferWithBytes:vdata length:vbufSz
                                                        options:MTLResourceStorageModeShared];
        delete[] vdata;
        if (!vbuf) return false;

        // Total index elements = max(start[i] + count[i]) across all subsets
        NSUInteger maxEnd = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            NSUInteger e = (NSUInteger)indexStartSubset[i] + (NSUInteger)indexCountSubset[i];
            if (e > maxEnd) maxEnd = e;
        }
        id<MTLBuffer> ibuf = [ctx->mtlDevice newBufferWithBytes:arrayIndices
                                                         length:maxEnd * sizeof(uint16_t)
                                                        options:MTLResourceStorageModeShared];
        if (!ibuf) return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->vertexBuffer = vbuf;
        backendBuffer->indexBuffer  = ibuf;
        backendBuffer->vertexCount  = sizeOfArrayVertex;
        backendBuffer->indexCount   = maxEnd;
        return true;
    }

    bool BUFFER_GL::loadBufferDynamic(const uint16_t* arrayIndices, const unsigned int totalSubsets,
                                      const int* indexStartSubset, const int* indexCountSubset,
                                      const bool hasNormal, const bool hasUv,
                                      const util::INFO_DRAW_MODE* info_draw_mode)
    {
        release();
        if (!arrayIndices || !totalSubsets || !indexStartSubset || !indexCountSubset)
            return false;

        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->mtlDevice) return false;

        this->totalSubset = totalSubsets;
        this->fvf = (hasNormal && hasUv) ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV
                  : hasNormal            ? FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR
                  : hasUv                ? FVF_PROVIDE_BY_ENGINE::FVF_POS_UV
                                         : FVF_PROVIDE_BY_ENGINE::FVF_POS;

        // Scan indices to determine how many unique vertices are needed.
        NSUInteger maxIdx = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            const int start = indexStartSubset[i];
            const int count = indexCountSubset[i];
            for (int j = 0; j < count; ++j)
            {
                const uint16_t idx = arrayIndices[start + j];
                if ((NSUInteger)idx > maxIdx) maxIdx = (NSUInteger)idx;
            }
        }
        this->sizeOfArrayVertex = static_cast<uint32_t>(maxIdx) + 1; // indices are zero-based

        this->initializeIndexBufferControl(totalSubsets, this->sizeOfArrayVertex,
                                           indexStartSubset, indexCountSubset, info_draw_mode);

        // Find the end of the flat index array (handles sparse indexStartSubset offsets).
        NSUInteger maxEnd = 0;
        for (uint32_t i = 0; i < totalSubsets; ++i)
        {
            NSUInteger end = (NSUInteger)indexStartSubset[i] + (NSUInteger)indexCountSubset[i];
            if (end > maxEnd) maxEnd = end;
        }

        // Create static index buffer.
        id<MTLBuffer> ibuf = [ctx->mtlDevice newBufferWithBytes:arrayIndices
                                                         length:maxEnd * sizeof(uint16_t)
                                                        options:MTLResourceStorageModeShared];
        if (!ibuf) return false;

        // Create dynamic (CPU-writable) vertex buffer – zero-initialised, filled by updateDynamic.
        const NSUInteger stride  = strideForFVF(this->fvf);
        const NSUInteger vbufSz  = (NSUInteger)this->sizeOfArrayVertex * stride;
        id<MTLBuffer> vbuf = [ctx->mtlDevice newBufferWithLength:vbufSz
                                                         options:MTLResourceStorageModeShared];
        if (!vbuf) return false;

        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->vertexBuffer = vbuf;
        backendBuffer->indexBuffer  = ibuf;
        backendBuffer->indexCount   = maxEnd;
        backendBuffer->vertexCount  = this->sizeOfArrayVertex;
        return true;
    }

    bool BUFFER_GL::updateDynamic(const VEC3* vertex, const VEC3* normal, const VEC2* uv,
                                  const int* vertexStartSubset, const int* vertexCountSubset)
    {
        if (!vertex || !vertexStartSubset || !vertexCountSubset) return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        if (!backendBuffer || !backendBuffer->vertexBuffer) return false;

#if USE_NORMAL_MAPPING_3D
        normal_map::discardSource(this);
        backendBuffer->normalMapSubsets.clear();
#endif
        const NSUInteger stride = strideForFVF(this->fvf);
        uint8_t* dst = reinterpret_cast<uint8_t*>(backendBuffer->vertexBuffer.contents);
        if (!dst) return false; // buffer not CPU-accessible

        if (this->initializedIndexBuffer)
        {
            buildInterleavedVB(dst, stride, vertex, normal, uv, this->sizeOfArrayVertex);
            return true;
        }

        for (uint32_t i = 0; i < this->totalSubset; ++i)
        {
            const uint32_t vertexStart = (uint32_t)vertexStartSubset[i];
            const uint32_t vertexCount = (uint32_t)vertexCountSubset[i];
            if (vertexCount > this->sizeOfArrayVertex) return false;
            if ((vertexStart + vertexCount) > this->sizeOfArrayVertex) return false;

            buildInterleavedVB(dst + (NSUInteger)vertexStart * stride, stride,
                               &vertex[vertexStart],
                               normal ? &normal[vertexStart] : nullptr,
                               uv     ? &uv[vertexStart]     : nullptr,
                               vertexCount);
        }
        return true;
    }

    bool BUFFER_GL::loadParticleBuffer()
    {
        release();
        // One static quad index buffer: {0,1,2, 2,1,3} — reused every particle draw.
        constexpr uint16_t indices[6]  = { 0, 1, 2, 2, 1, 3 };
        constexpr int      is          = 0;
        constexpr int      ic          = 6;
        constexpr uint32_t siz         = 0;
        this->totalSubset = 1;
        this->initializeIndexBufferControl(1, siz, &is, &ic, nullptr);

        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->mtlDevice) return false;
        id<MTLBuffer> ibuf = [ctx->mtlDevice newBufferWithBytes:indices
                                                         length:sizeof(indices)
                                                        options:MTLResourceStorageModeShared];
        if (!ibuf) return false;
        BUFFER_SPECIFIC *backendBuffer = getBackendBuffer();
        backendBuffer->indexBuffer = ibuf;
        backendBuffer->indexCount  = 6;
        return true;
    }

    // ---- BASE_SHADER ----

    bool BASE_SHADER::addVar(const char* nameVar, const TYPE_VAR_SHADER typeVar,
                             const float* defaultValue, void* /*ptrShaderSpecific*/, const bool isPS)
    {
        if (!nameVar) return false;
        if (isThereVarIntoLsVars(nameVar)) return false;
        auto* var = new VAR_SHADER(std::string(nameVar), typeVar, isPS);
        // Compute the sequential float offset in buffer(2) [PS] or buffer(3) [VS].
        // Vars in each stage are packed in CFG declaration order.
        int32_t floatOffset = 0;
        for (const auto* existing : lsVar)
            if (existing->isPS == isPS)
                floatOffset += existing->sizeVar;
        *static_cast<int32_t*>(var->ptrHandleVar) = floatOffset;
        if (defaultValue)
            memcpy(var->current, defaultValue, var->sizeVar * sizeof(float));
        lsVar.push_back(var);
        return true;
    }

    void BASE_SHADER::update(void* /*ptrShaderSpecific*/) const
    {
        // In the Metal backend all per-draw uniforms (MVP matrices, color, etc.) are
        // pushed inline inside render() / renderDynamic() / renderParticle().
        // Custom VAR_SHADER values are read at draw-call time via getVarByName(), so
        // there is nothing extra to do here.
    }

    // ---- GLES_PS_VS — not used for Metal ----
    // (GLES_PS_VS is private to the OpenGL ES backend. Metal keeps its own
    // Obj-C pipeline holder in MetalShaderObjects.)

    // Process-lifetime cache of compiled "pure default shader pair" Metal pipeline states (no
    // custom .cfg effect), keyed by the flags that fully determine defaultMSLSource's output
    // (fvf, useReservedLightScaffolding -- Metal has no canUsePointLight2D concept, same as
    // DirectX9). Mirrors the caches in shader-opengl_es.cpp / shader-directx9.cpp and fixes the
    // same symptom: every placed instance of the same mesh type otherwise recompiles+relinks
    // byte-identical MSL from scratch.
    //
    // backendShaderSpecific here IS the compiled object (an MBMPSOPair*, toll-free bridged via
    // __bridge_retained/CFRelease -- see SHADER::~SHADER() below), so the cache just stores one
    // extra owned reference to that same object per key, taken right after a successful compile,
    // separate from whichever instance happened to trigger it. Every instance that shares a cached
    // entry -- including the one that originally compiled it -- takes its own __bridge_retained
    // reference and releases it normally via the existing, unmodified CFRelease in
    // SHADER::~SHADER()/releaseShader(). No new field or flag needed, same as the DirectX9 (COM
    // refcounted) case and unlike the OpenGL ES backend's raw, non-refcounted GLuint.
    static uint64_t makeDefaultProgramCacheKeyMetal(const FVF_PROVIDE_BY_ENGINE fvf,
                                                     const bool useReservedLightScaffolding,
                                                     const uint32_t skeletalPaletteSize,
                                                     const SKELETAL_SHADER_METHOD skeletalMethod, const bool normalMapping)
    {
        return (static_cast<uint64_t>(normalMapping) << 63u) | static_cast<uint64_t>(fvf) |
            (static_cast<uint64_t>(useReservedLightScaffolding ? 1u : 0u) << 8u) |
            (static_cast<uint64_t>(skeletalMethod) << 16u) |
            (static_cast<uint64_t>(skeletalPaletteSize) << 24u);
    }

    static std::unordered_map<uint64_t, void*> &getDefaultProgramCacheMetal()
    {
        static std::unordered_map<uint64_t, void*> cache;
        return cache;
    }

    // ---- SHADER ----

    SHADER::SHADER() :
        pShader(nullptr),
        vShader(nullptr)
    {
    }

    SHADER::~SHADER()
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (backendShaderSpecific)
        {
            // Release the retained MTLRenderPipelineState CFBridging object.
            CFRelease(backendShaderSpecific);
            setBackendShaderSpecific(nullptr);
        }
    }

    void SHADER::onRestore()
    {
        resetNormalMappingVariant();
        releaseShader();
    }

    void SHADER::clearDefaultProgramCache() noexcept
    {
        auto &cache = getDefaultProgramCacheMetal();
        for (auto &kv : cache)
        {
            if (kv.second)
                CFRelease(kv.second);
        }
        cache.clear();
    }

    void SHADER::releaseShader()
    {
        resetNormalMappingVariant();
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (backendShaderSpecific)
        {
            CFRelease(backendShaderSpecific);
            setBackendShaderSpecific(nullptr);
        }
        pShader = nullptr;
        vShader = nullptr;
    }

    bool SHADER::isLoad() const noexcept
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        return backendShaderSpecific != nullptr;
    }

    bool SHADER::compileBackend(BASE_SHADER* ptrPshader, BASE_SHADER* ptrVshader,
                               FVF_PROVIDE_BY_ENGINE fvf, const uint32_t skeletalPaletteSize,
                               const SKELETAL_SHADER_METHOD skeletalMethod,
                               const uint32_t morphTargets, const uint32_t morphWidth, const uint32_t morphHeight,
                               const uint32_t morphRows, const bool morphNormals,
                               const bool morphTextureBlend)
    {
        if (fvf == FVF_PROVIDE_BY_ENGINE::FVF_NONE) return false;
        const bool hasUV = fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_UV ||
                           fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV;
        if (morphTargets && (!morphWidth || !morphHeight || !morphRows || morphTargets > 256u ||
            ptrVshader || usesNormalMappingVariant())) return false;
        if (morphTextureBlend && (!hasUV || ptrPshader || ptrVshader || usesNormalMappingVariant())) return false;
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (backendShaderSpecific) return true;  // already compiled

        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->mtlDevice || !ctx->metalLayer) return false;

        this->pShader = ptrPshader;
        this->vShader = ptrVshader;
        if (skeletalPaletteSize > 0 && ptrVshader != nullptr)
        {
            ERROR_AT(__LINE__, __FILE__, "canonical Metal skinning does not yet support a custom vertex shader");
            return false;
        }

        // Fast path: an earlier instance already compiled+linked this exact (fvf,
        // useReservedLightScaffolding) combination -- every placement of the same mesh type after
        // the first hits this branch, skipping MSL source generation and the real
        // newLibraryWithSource:/PSO-compile calls entirely.
        if (!morphTargets && !morphTextureBlend && this->usesPureDefaultShaderPair())
        {
            const uint64_t key = makeDefaultProgramCacheKeyMetal(
                fvf, this->shouldCompileReservedLightDefault(), skeletalPaletteSize,
                skeletalPaletteSize > 0 ? skeletalMethod : SKELETAL_SHADER_METHOD::NONE, usesNormalMappingVariant());
            auto &cache = getDefaultProgramCacheMetal();
            const auto found = cache.find(key);
            if (found != cache.end())
            {
                id cachedObj = (__bridge id)found->second;      // borrow, does not consume the cache's own reference
                setBackendShaderSpecific((__bridge_retained void*)cachedObj); // this instance's own +1 share
                return true;
            }
        }

        const bool reservedLighting = this->shouldCompileReservedLightDefault() ||
            (ptrPshader && ptrPshader->fileName == "lit textured.ps");
        const bool normalMapping = USE_NORMAL_MAPPING_3D && usesNormalMappingVariant() && !ptrVshader && skeletalPaletteSize == 0 &&
            fvf == FVF_PROVIDE_BY_ENGINE::FVF_POS_NOR_UV &&
            reservedLighting &&
            (!ptrPshader || ptrPshader->fileName == "lit textured.ps");
        @autoreleasepool
        {
            // Choose MSL source: complete VS program, PS fragment + auto vertex, or default.
            NSString* mslSrc = nil;
            {
                const bool hasPshader = (ptrPshader && ptrPshader->getCode() && ptrPshader->getCode()[0] != '\0');
                const bool hasVshader = (ptrVshader && ptrVshader->getCode() && ptrVshader->getCode()[0] != '\0');
                if (hasVshader && hasPshader)
                {
                    // Both: VS holds a complete MSL program (vert_main + default frag_main);
                    // PS holds a custom fragment-only function.
                    // Build: VS structs + vert_main, then replace the VS default frag_main
                    // with the PS entry's frag_main so that, e.g., scale.vs + blend.ps works.
                    NSString* vsStr = [NSString stringWithUTF8String:ptrVshader->getCode()];
                    NSString* psStr = [NSString stringWithUTF8String:ptrPshader->getCode()];
                    // Fix VIn attribute indices to match the interleaved mesh FVF layout
                    // (e.g. FVF_POS_NOR_UV puts normal at attr(1) and uv at attr(2)).
                    vsStr = patchVInStruct(vsStr, fvf);
                    // Strip the VS default fragment function (everything from the last
                    // "\nfragment " onwards) and append the PS fragment code.
                    NSRange fragRange = [vsStr rangeOfString:@"\nfragment "
                                                    options:NSBackwardsSearch];
                    if (fragRange.location != NSNotFound)
                        vsStr = [vsStr substringToIndex:fragRange.location];
                    mslSrc = [vsStr stringByAppendingString:psStr];
                }
                else if (hasVshader)
                {
                    // Complete MSL program stored in the VS entry (e.g. scale.vs standalone).
                    // Fix VIn attribute indices to match the interleaved mesh FVF layout.
                    NSString* vsStr = [NSString stringWithUTF8String:ptrVshader->getCode()];
                    mslSrc = patchVInStruct(vsStr, fvf);
                }
                else if (hasPshader)
                {
                    // Fragment-only PS entry: keep the generated default vertex stage, including
                    // canonical skinning when requested, and replace only its fragment stage.
                    NSString *generated = defaultMSLSource(
                        fvf, reservedLighting, skeletalPaletteSize,
                        skeletalMethod, normalMapping, morphTargets, morphWidth, morphRows, morphNormals,
                        morphTextureBlend);
                    NSRange fragRange = [generated rangeOfString:@"\nfragment "
                                                         options:NSBackwardsSearch];
                    if (fragRange.location != NSNotFound)
                        generated = [generated substringToIndex:fragRange.location];
                    mslSrc = [generated stringByAppendingString:
                        [NSString stringWithUTF8String:ptrPshader->getCode()]];
                }
                else
                    mslSrc = defaultMSLSource(fvf, this->shouldCompileReservedLightDefault(),
                                              skeletalPaletteSize, skeletalMethod, normalMapping, morphTargets,
                                              morphWidth, morphRows, morphNormals, morphTextureBlend);
            }
#if USE_NORMAL_MAPPING_3D
            if (normalMapping && ptrPshader)
                mslSrc = [@"#define MBM_STATIC_NORMAL_MAP 1\n" stringByAppendingString:mslSrc];
#endif
            NSError* err = nil;
            id<MTLLibrary> lib = [ctx->mtlDevice newLibraryWithSource:mslSrc options:nil error:&err];
            if (!lib)
            {
                ERROR_LOG("Metal: shader compile error: %s",
                          [[err localizedDescription] UTF8String]);
                return false;
            }
            id<MTLFunction> vertFn = [lib newFunctionWithName:@"vert_main"];
            id<MTLFunction> fragFn = [lib newFunctionWithName:@"frag_main"];
            if (!vertFn || !fragFn)
            {
                ERROR_LOG("Metal: missing vert_main / frag_main.");
                return false;
            }
            MTLVertexDescriptor* vtxDesc    = buildVtxDesc(fvf, skeletalPaletteSize > 0);
            MTLPixelFormat      colorFmt    = ctx->metalLayer.pixelFormat;

            // Compile both blend-mode variants.  renderParticle() selects additivePSO;
            // render() / renderDynamic() select standardPSO.
            MBMPSOPair* pair = [MBMPSOPair new];
#if USE_NORMAL_MAPPING_3D
            pair.normalMapping = normalMapping;
#endif
            pair.skeletalPaletteSize = skeletalPaletteSize;
            pair.morphTargetCount = morphTargets;
            pair.morphTextureBlend = morphTextureBlend;
            pair.skeletalMethod = skeletalPaletteSize > 0 ? skeletalMethod : SKELETAL_SHADER_METHOD::NONE;
            pair.standardPSO = compileSinglePSO(ctx->mtlDevice, vertFn, fragFn,
                                                vtxDesc, colorFmt, /*additive=*/false);
            pair.additivePSO = compileSinglePSO(ctx->mtlDevice, vertFn, fragFn,
                                                vtxDesc, colorFmt, /*additive=*/true);
            if (!pair.standardPSO || !pair.additivePSO)
                return false;
            setBackendShaderSpecific((__bridge_retained void*)pair);

            if (!morphTargets && !morphTextureBlend && this->usesPureDefaultShaderPair())
            {
                // The cache takes its own independent +1 reference (separate from the one this
                // instance just took above) so `pair` survives for the rest of the process lifetime
                // regardless of which instances come and go; every future placement borrows it and
                // takes its own +1 share on a cache hit (see the fast path near the top of this
                // function).
                const uint64_t key = makeDefaultProgramCacheKeyMetal(
                    fvf, this->shouldCompileReservedLightDefault(), skeletalPaletteSize,
                    pair.skeletalMethod, usesNormalMappingVariant());
                getDefaultProgramCacheMetal()[key] = (__bridge_retained void*)pair;
            }
        }
        return true;
    }

    bool SHADER::hasNormalMappingInterface() const noexcept
    {
#if USE_NORMAL_MAPPING_3D
        MBMPSOPair *pair = (__bridge MBMPSOPair *)getBackendShaderSpecific();
        return pair && pair.normalMapping;
#else
        return false;
#endif
    }

    bool SHADER::renderBackend(const BUFFER_GL* pBufferId, const RENDERIZABLE *renderizableOwner,
                        const int32_t subsetIndex, const float *skeletalPaletteRows,
                        const uint32_t skeletalPaletteFloatCount,
                        const float *morphWeights, const uint32_t morphWeightCount,
                        const float morphTextureBlendWeight) const
    {
#if !defined(USE_MESH_MORPH_TRANSITION)
        (void)morphTextureBlendWeight;
#endif
        const ScopedRenderizableContextMetal scopedRenderizableContext(renderizableOwner);
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (!backendShaderSpecific || !pBufferId) return false;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer) return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->currentEncoder) return false;

        @autoreleasepool
        {
            struct MetalUniforms { float mvp[16]; float mv[16]; float color[4]; };
            MetalUniforms uni;
            memcpy(uni.mvp, SHADER::mvpMatrix.p, sizeof(uni.mvp));
            memcpy(uni.mv,  SHADER::mvMatrixLightSpace.p,  sizeof(uni.mv));
            uni.color[0] = uni.color[1] = uni.color[2] = uni.color[3] = 1.0f;
            if (pShader)
            {
                const VAR_SHADER* cv = pShader->getVarByName("color");
                if (cv) memcpy(uni.color, cv->current, sizeof(uni.color));
            }

            id<MTLRenderCommandEncoder> enc = ctx->currentEncoder;
            MBMPSOPair* pair = (__bridge MBMPSOPair*)backendShaderSpecific;
            // Slots 20-21 belong to normal mapping; 22-23 are morph-only.
            if (pair.morphTargetCount)
            {
                if (!backendBuffer->morphTexture || !morphWeights ||
                    morphWeightCount != pair.morphTargetCount) return false;
                [enc setVertexTexture:backendBuffer->morphTexture atIndex:6];
                [enc setVertexBytes:morphWeights length:morphWeightCount * sizeof(float) atIndex:22];
                const uint32_t offset = 0;
                [enc setVertexBytes:&offset length:sizeof(offset) atIndex:23];
            }
            id<MTLBuffer> paletteBuffer = nil;
            if (pair.skeletalPaletteSize > 0)
            {
                if (!backendBuffer->skinVertexBuffer)
                    return false;
                paletteBuffer = makeMetalSkeletalPalette(ctx, pair, skeletalPaletteRows,
                                                         skeletalPaletteFloatCount);
                if (!paletteBuffer)
                    return false;
                [enc setVertexBuffer:paletteBuffer offset:0
                              atIndex:METAL_SKINNING_PALETTE_BUFFER_INDEX];
            }

            // Select PSO based on blend state set by RENDER_STATE::set().
            // BLEND_ONE (2) = additive (src_alpha*src + 1*dst); all others = standard alpha.
            [enc setRenderPipelineState:(ctx->currentBlendState == 2)
                ? pair.additivePSO : pair.standardPSO];
            [enc setFrontFacingWinding:metalWinding(pBufferId->mode_front_face_direction)];
            [enc setCullMode:metalCullMode(pBufferId->mode_cull_face)];
            [enc setDepthStencilState: ctx->depthTestEnabled
                ? getOrCreateDepthStencilState(ctx)
                : getOrCreateNoDepthState(ctx)];
            [enc setVertexBytes:&uni   length:sizeof(uni) atIndex:1];
            [enc setFragmentBytes:&uni length:sizeof(uni) atIndex:1];
            [enc setFragmentSamplerState:getOrCreateSampler(ctx) atIndex:0];
#if defined(USE_MESH_MORPH_TRANSITION)
            if (pair.morphTextureBlend)
            {
                const float blendWeight = std::max(0.0f, std::min(1.0f, morphTextureBlendWeight));
                [enc setFragmentSamplerState:getOrCreateSampler(ctx) atIndex:7];
                [enc setFragmentBytes:&blendWeight length:sizeof(blendWeight) atIndex:24];
            }
#endif
            uploadReservedLightBuffersMetal(enc, pBufferId, 0);

            // Bind stage-1 texture (constant across all subsets).
            [enc setFragmentTexture:getMetalTextureForRole(pBufferId, 0, mbm::TEXTURE_ROLE_ANIMATION_EFFECT)
                            atIndex:1];

            // Upload custom fragment uniforms to [[buffer(2)]].
            if (pShader && !pShader->lsVar.empty())
            {
                int32_t totalF = 0;
                for (const auto* v : pShader->lsVar) totalF += v->sizeVar;
                if (totalF > 0)
                {
                    float fbuf[64] = {};
                    for (const auto* v : pShader->lsVar)
                    {
                        const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                        packMetalShaderVar(fbuf, v, off);
                    }
                    [enc setFragmentBytes:fbuf length:(NSUInteger)totalF * sizeof(float) atIndex:2];
                }
            }

            // Upload custom vertex uniforms to [[buffer(3)]].
            if (vShader && !vShader->lsVar.empty())
            {
                int32_t totalF = 0;
                for (const auto* v : vShader->lsVar) totalF += v->sizeVar;
                if (totalF > 0)
                {
                    float vbuf[64] = {};
                    for (const auto* v : vShader->lsVar)
                    {
                        const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                        packMetalShaderVar(vbuf, v, off);
                    }
                    [enc setVertexBytes:vbuf length:(NSUInteger)totalF * sizeof(float) atIndex:3];
                }
            }

            const MTLPrimitiveType prim   = metalPrimitive(pBufferId->mode_draw);
            const NSUInteger       stride = strideForFVF(pBufferId->fvf);

            if (pBufferId->isIndexBuffer())
            {
                if (!backendBuffer->vertexBuffer || !backendBuffer->indexBuffer) return false;
                [enc setVertexBuffer:backendBuffer->vertexBuffer offset:0 atIndex:0];
                if (pair.skeletalPaletteSize > 0)
                    [enc setVertexBuffer:backendBuffer->skinVertexBuffer offset:0 atIndex:2];
                const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
                const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
                if (lastSubset > pBufferId->totalSubset) return false;
                for (uint32_t i = firstSubset; i < lastSubset; ++i)
                {
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_DIFFUSE)
                                    atIndex:0];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_NORMAL)
                                    atIndex:2];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_SPECULAR)
                                    atIndex:3];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_EMISSIVE)
                                    atIndex:4];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_MASK)
                                    atIndex:5];
#if defined(USE_MESH_MORPH_TRANSITION)
                    if (pair.morphTextureBlend)
                    {
                        const mbm::TEXTURE *target = pBufferId->getTextureByStage(6, i);
                        void *targetPointer = target ? target->getBackendTexturePointer() : nullptr;
                        id<MTLTexture> targetTexture = targetPointer ?
                            (__bridge id<MTLTexture>)targetPointer : nil;
                        if (!targetTexture) return false;
                        [enc setFragmentTexture:targetTexture atIndex:7];
                    }
#endif
                    uploadReservedLightBuffersMetal(enc, pBufferId, i);
#if USE_NORMAL_MAPPING_3D
                    if (pair.normalMapping && drawNormalMapMetal(enc, pBufferId, i)) continue;
#endif
                    [enc setVertexBuffer:backendBuffer->vertexBuffer offset:0 atIndex:0];
                    const NSUInteger off =
                        (NSUInteger)pBufferId->indexStartIB[i] * sizeof(uint16_t);
                    [enc drawIndexedPrimitives:prim
                                    indexCount:(NSUInteger)pBufferId->indexCountIB[i]
                                     indexType:MTLIndexTypeUInt16
                                   indexBuffer:backendBuffer->indexBuffer
                             indexBufferOffset:off];
                }
            }
            else
            {
                if (!backendBuffer->vertexBuffer) return false;
                const uint32_t firstSubset = subsetIndex >= 0 ? static_cast<uint32_t>(subsetIndex) : 0u;
                const uint32_t lastSubset = subsetIndex >= 0 ? firstSubset + 1u : pBufferId->totalSubset;
                if (lastSubset > pBufferId->totalSubset) return false;
                for (uint32_t i = firstSubset; i < lastSubset; ++i)
                {
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_DIFFUSE)
                                    atIndex:0];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_NORMAL)
                                    atIndex:2];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_SPECULAR)
                                    atIndex:3];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_EMISSIVE)
                                    atIndex:4];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_MASK)
                                    atIndex:5];
#if defined(USE_MESH_MORPH_TRANSITION)
                    if (pair.morphTextureBlend)
                    {
                        const mbm::TEXTURE *target = pBufferId->getTextureByStage(6, i);
                        void *targetPointer = target ? target->getBackendTexturePointer() : nullptr;
                        id<MTLTexture> targetTexture = targetPointer ?
                            (__bridge id<MTLTexture>)targetPointer : nil;
                        if (!targetTexture) return false;
                        [enc setFragmentTexture:targetTexture atIndex:7];
                    }
#endif
                    uploadReservedLightBuffersMetal(enc, pBufferId, i);
#if USE_NORMAL_MAPPING_3D
                    if (pair.normalMapping && drawNormalMapMetal(enc, pBufferId, i)) continue;
#endif
                    [enc setVertexBuffer:backendBuffer->vertexBuffer offset:0 atIndex:0];
                    const NSUInteger off =
                        (NSUInteger)pBufferId->vertexStartVB[i] * stride;
                    [enc setVertexBuffer:backendBuffer->vertexBuffer offset:off atIndex:0];
                    if (pair.skeletalPaletteSize > 0)
                    {
                        const NSUInteger skinOffset =
                            (NSUInteger)pBufferId->vertexStartVB[i] * 8u * sizeof(float);
                        [enc setVertexBuffer:backendBuffer->skinVertexBuffer offset:skinOffset atIndex:2];
                    }
                    if (pair.morphTargetCount)
                    {
                        const uint32_t offset = pBufferId->vertexStartVB[i];
                        [enc setVertexBytes:&offset length:sizeof(offset) atIndex:23];
                    }
                    [enc drawPrimitives:prim
                            vertexStart:0
                            vertexCount:(NSUInteger)pBufferId->vertexCountVB[i]];
                }
            }
        }
        return true;
    }

    bool SHADER::renderDynamic(const BUFFER_GL* pBufferId, const VEC3* vertex,
                               const VEC3* normal, const VEC2* uv,
                               const RENDERIZABLE *renderizableOwner) const
    {
        const ScopedRenderizableContextMetal scopedRenderizableContext(renderizableOwner);
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (!backendShaderSpecific || !pBufferId || !vertex) return false;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer) return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->currentEncoder) return false;

        const NSUInteger stride = strideForFVF(pBufferId->fvf);
        const uint32_t   totalV = pBufferId->sizeOfArrayVertex;
        if (!totalV) return false;

        @autoreleasepool
        {
            // Build CPU-side interleaved vertex data and upload as a one-shot buffer.
            auto* data = new uint8_t[(NSUInteger)totalV * stride];
            buildInterleavedVB(data, stride, vertex, normal, uv, totalV);
            id<MTLBuffer> vbuf =
                [ctx->mtlDevice newBufferWithBytes:data
                                           length:(NSUInteger)totalV * stride
                                          options:MTLResourceStorageModeShared];
            delete[] data;
            if (!vbuf) return false;

            struct MetalUniforms { float mvp[16]; float mv[16]; float color[4]; };
            MetalUniforms uni;
            memcpy(uni.mvp, SHADER::mvpMatrix.p, sizeof(uni.mvp));
            memcpy(uni.mv,  SHADER::mvMatrixLightSpace.p,  sizeof(uni.mv));
            uni.color[0] = uni.color[1] = uni.color[2] = uni.color[3] = 1.0f;

            id<MTLRenderCommandEncoder> enc = ctx->currentEncoder;
            MBMPSOPair* pairD = (__bridge MBMPSOPair*)backendShaderSpecific;
#if USE_NORMAL_MAPPING_3D
            if (pairD.normalMapping) resetNormalMapMetal(enc);
#endif

            // Select PSO based on blend state set by RENDER_STATE::set().
            // BLEND_ONE (2) = additive (src_alpha*src + 1*dst); all others = standard alpha.
            [enc setRenderPipelineState:(ctx->currentBlendState == 2)
                ? pairD.additivePSO : pairD.standardPSO];
            [enc setFrontFacingWinding:metalWinding(pBufferId->mode_front_face_direction)];
            [enc setCullMode:metalCullMode(pBufferId->mode_cull_face)];
            [enc setDepthStencilState: ctx->depthTestEnabled
                ? getOrCreateDepthStencilState(ctx)
                : getOrCreateNoDepthState(ctx)];
            [enc setVertexBytes:&uni   length:sizeof(uni) atIndex:1];
            [enc setFragmentBytes:&uni length:sizeof(uni) atIndex:1];
            [enc setFragmentSamplerState:getOrCreateSampler(ctx) atIndex:0];
            uploadReservedLightBuffersMetal(enc, pBufferId, 0);

            // Bind stage-1 texture (constant across all subsets).
            [enc setFragmentTexture:getMetalTextureForRole(pBufferId, 0, mbm::TEXTURE_ROLE_ANIMATION_EFFECT)
                            atIndex:1];

            // Upload custom fragment uniforms to [[buffer(2)]].
            if (pShader && !pShader->lsVar.empty())
            {
                int32_t totalF = 0;
                for (const auto* v : pShader->lsVar) totalF += v->sizeVar;
                if (totalF > 0)
                {
                    float fbuf2[64] = {};
                    for (const auto* v : pShader->lsVar)
                    {
                        const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                        packMetalShaderVar(fbuf2, v, off);
                    }
                    [enc setFragmentBytes:fbuf2 length:(NSUInteger)totalF * sizeof(float) atIndex:2];
                }
            }

            // Upload custom vertex uniforms to [[buffer(3)]].
            if (vShader && !vShader->lsVar.empty())
            {
                int32_t totalF = 0;
                for (const auto* v : vShader->lsVar) totalF += v->sizeVar;
                if (totalF > 0)
                {
                    float vbuf2[64] = {};
                    for (const auto* v : vShader->lsVar)
                    {
                        const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                        packMetalShaderVar(vbuf2, v, off);
                    }
                    [enc setVertexBytes:vbuf2 length:(NSUInteger)totalF * sizeof(float) atIndex:3];
                }
            }

            [enc setVertexBuffer:vbuf offset:0 atIndex:0];

            const MTLPrimitiveType prim = metalPrimitive(pBufferId->mode_draw);

            if (pBufferId->isIndexBuffer())
            {
                if (!backendBuffer->indexBuffer) return false;
                for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
                {
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_DIFFUSE)
                                    atIndex:0];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_NORMAL)
                                    atIndex:2];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_SPECULAR)
                                    atIndex:3];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_EMISSIVE)
                                    atIndex:4];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_MASK)
                                    atIndex:5];
                    const NSUInteger off =
                        (NSUInteger)pBufferId->indexStartIB[i] * sizeof(uint16_t);
                    [enc drawIndexedPrimitives:prim
                                    indexCount:(NSUInteger)pBufferId->indexCountIB[i]
                                     indexType:MTLIndexTypeUInt16
                                   indexBuffer:backendBuffer->indexBuffer
                             indexBufferOffset:off];
                }
            }
            else
            {
                for (uint32_t i = 0; i < pBufferId->totalSubset; ++i)
                {
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_DIFFUSE)
                                    atIndex:0];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_NORMAL)
                                    atIndex:2];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_SPECULAR)
                                    atIndex:3];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_EMISSIVE)
                                    atIndex:4];
                    [enc setFragmentTexture:getMetalTextureForRole(pBufferId, i, mbm::TEXTURE_ROLE_MASK)
                                    atIndex:5];
                    const NSUInteger off =
                        (NSUInteger)pBufferId->vertexStartVB[i] * stride;
                    [enc setVertexBuffer:vbuf offset:off atIndex:0];
                    [enc drawPrimitives:prim
                            vertexStart:0
                            vertexCount:(NSUInteger)pBufferId->vertexCountVB[i]];
                }
            }
        }
        return true;
    }

    bool SHADER::renderParticle(const BUFFER_GL* pBufferId,
                                const PARTICLE_CONTROL* particleControl) const
    {
        void *backendShaderSpecific = getBackendShaderSpecific();
        if (!backendShaderSpecific || !pBufferId || !particleControl) return false;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer || !backendBuffer->indexBuffer) return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->currentEncoder) return false;

        const uint32_t totalAlive = particleControl->getTotalAlive();
        if (!totalAlive) return true;

        @autoreleasepool
        {
            id<MTLRenderCommandEncoder> enc = ctx->currentEncoder;
            MBMPSOPair* pairP = (__bridge MBMPSOPair*)backendShaderSpecific;

            // Match OpenGL: renderParticle() does not force additive blend — respect the
            // blend state last set by RENDER_STATE::set() so that particles such as the
            // black-hole timer (which need standard src-alpha blending to darken the
            // background) behave consistently with the OpenGL backend.
            [enc setRenderPipelineState:(ctx->currentBlendState == 2)
                ? pairP.additivePSO : pairP.standardPSO];
            [enc setFrontFacingWinding:metalWinding(pBufferId->mode_front_face_direction)];
            [enc setCullMode:MTLCullModeNone]; // match OpenGL: disable face culling for particles
            [enc setDepthStencilState:getOrCreateNoDepthState(ctx)]; // match OpenGL: no depth test
            [enc setFragmentSamplerState:getOrCreateSampler(ctx) atIndex:0];
            uploadReservedLightBuffersMetal(enc, pBufferId, 0);

            [enc setFragmentTexture:getMetalTextureForRole(pBufferId, 0, mbm::TEXTURE_ROLE_DIFFUSE)
                            atIndex:0];

            const VERTEX_UV*    vbuf      = particleControl->getVertexBuffer();
            const ATT_PARTICLE* particles = particleControl->getAttParticle();

            // Build the base fragment uniform buffer from pShader vars.
            // The particle PS reads color from [[buffer(2)]] f[0..3],
            // and enableAlphaFromColor from f[4]; per-particle color overrides f[0..3].
            const VAR_SHADER* colorVar = pShader ? pShader->getVarByName("color") : nullptr;
            const int32_t colorOff = colorVar
                ? *static_cast<const int32_t*>(colorVar->ptrHandleVar) : -1;
            const bool hasColor = (colorVar != nullptr);

            float fragBuf[64] = {};
            int32_t totalFragF = 0;
            if (pShader)
            {
                for (const auto* v : pShader->lsVar) totalFragF += v->sizeVar;
                for (const auto* v : pShader->lsVar)
                {
                    const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                    if (off >= 0 && off + v->sizeVar <= 64)
                        packMetalShaderVar(fragBuf, v, off);
                }
            }

            struct MetalUniforms { float mvp[16]; float mv[16]; float color[4]; };
            MetalUniforms uni;
            memcpy(uni.mvp, SHADER::mvpMatrix.p, sizeof(uni.mvp));
            memcpy(uni.mv,  SHADER::mvMatrixLightSpace.p,  sizeof(uni.mv));
            uni.color[0] = uni.color[1] = uni.color[2] = uni.color[3] = 1.0f;

            for (uint32_t i = 0; i < totalAlive; ++i)
            {
                if (hasColor && colorOff >= 0 && colorOff + 4 <= 64)
                {
                    const ATT_PARTICLE& p = particles[i];
                    fragBuf[colorOff + 0] = p.r; fragBuf[colorOff + 1] = p.g;
                    fragBuf[colorOff + 2] = p.b; fragBuf[colorOff + 3] = p.a;
                    uni.color[0] = p.r; uni.color[1] = p.g;
                    uni.color[2] = p.b; uni.color[3] = p.a;
                }
                [enc setVertexBytes:&vbuf[i * 4]  length:sizeof(VERTEX_UV) * 4 atIndex:0];
                [enc setVertexBytes:&uni           length:sizeof(uni)          atIndex:1];
                [enc setFragmentBytes:&uni         length:sizeof(uni)          atIndex:1];
                if (totalFragF > 0)
                    [enc setFragmentBytes:fragBuf
                                  length:(NSUInteger)totalFragF * sizeof(float)
                                 atIndex:2];
                [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                                indexCount:6
                                 indexType:MTLIndexTypeUInt16
                               indexBuffer:backendBuffer->indexBuffer
                         indexBufferOffset:0];
            }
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
        if (!backendShaderSpecific || !pBufferId || !pGroup) return false;
        BUFFER_SPECIFIC *backendBuffer = pBufferId->getBackendBuffer();
        if (!backendBuffer || !backendBuffer->indexBuffer) return false;
        auto* ctx = getMetalCtx();
        if (!ctx || !ctx->currentEncoder) return false;

        const uint32_t totalToRender = pGroup->totalParticleToRender;
        if (!totalToRender) return true;

        @autoreleasepool
        {
            id<MTLRenderCommandEncoder> enc = ctx->currentEncoder;
            MBMPSOPair* pairF = (__bridge MBMPSOPair*)backendShaderSpecific;

            [enc setRenderPipelineState:(!is3d || ctx->currentBlendState == 2) ? pairF.additivePSO : pairF.standardPSO];
            [enc setFrontFacingWinding:MTLWindingCounterClockwise];
            [enc setCullMode:MTLCullModeNone]; // no culling for particles
            [enc setDepthStencilState:is3d ? getOrCreateFluidDepthReadState(ctx) : getOrCreateNoDepthState(ctx)];
            [enc setFragmentSamplerState:getOrCreateSampler(ctx) atIndex:0];
            uploadReservedLightBuffersMetal(enc, pBufferId, 0);

            [enc setFragmentTexture:getMetalTextureForRole(pBufferId, 0, mbm::TEXTURE_ROLE_DIFFUSE)
                            atIndex:0];

            struct MetalUniforms { float mvp[16]; float mv[16]; float color[4]; };
            MetalUniforms uni;
            memcpy(uni.mvp, SHADER::mvpMatrix.p, sizeof(uni.mvp));
            memcpy(uni.mv,  SHADER::mvMatrixLightSpace.p,  sizeof(uni.mv));
            uni.color[0] = uni.color[1] = uni.color[2] = uni.color[3] = 1.0f;

            // Build fragment uniform buffer from pShader vars; override color with pGroup->color.
            const VAR_SHADER* colorVar = pShader ? pShader->getVarByName("color") : nullptr;
            const int32_t colorOff = colorVar
                ? *static_cast<const int32_t*>(colorVar->ptrHandleVar) : -1;

            float fragBuf[64] = {};
            int32_t totalFragF = 0;
            if (pShader)
            {
                for (const auto* v : pShader->lsVar) totalFragF += v->sizeVar;
                for (const auto* v : pShader->lsVar)
                {
                    const int32_t off = *static_cast<const int32_t*>(v->ptrHandleVar);
                    if (off >= 0 && off + v->sizeVar <= 64)
                        packMetalShaderVar(fragBuf, v, off);
                }
            }
            if (pGroup->color && colorOff >= 0 && colorOff + 4 <= 64)
            {
                fragBuf[colorOff + 0] = pGroup->color->r;
                fragBuf[colorOff + 1] = pGroup->color->g;
                fragBuf[colorOff + 2] = pGroup->color->b;
                fragBuf[colorOff + 3] = pGroup->color->a;
                uni.color[0] = pGroup->color->r; uni.color[1] = pGroup->color->g;
                uni.color[2] = pGroup->color->b; uni.color[3] = pGroup->color->a;
            }

            // Color is constant per group — set uniforms once before the particle loop.
            [enc setVertexBytes:&uni length:sizeof(uni) atIndex:1];
            [enc setFragmentBytes:&uni length:sizeof(uni) atIndex:1];
            if (totalFragF > 0)
                [enc setFragmentBytes:fragBuf
                              length:(NSUInteger)totalFragF * sizeof(float)
                             atIndex:2];

            // Interleaved pos+uv layout that matches buildVtxDesc(FVF_POS_UV): stride 20.
            struct PVert { float x, y, z, u, v; };
            PVert quad[4];

            const VEC3* vpos = pGroup->vertex_particle;
            const VEC2* uvs  = pGroup->uv;

            for (uint32_t i = 0; i < totalToRender; ++i)
            {
                const VEC3* p4  = &vpos[i * 4];
                const VEC2* uv4 = pGroup->segmented ? &uvs[i * 4] : uvs;
                for (int v = 0; v < 4; ++v)
                {
                    quad[v].x = p4[v].x;  quad[v].y = p4[v].y;  quad[v].z = p4[v].z;
                    quad[v].u = uv4[v].x; quad[v].v = uv4[v].y;
                }
                [enc setVertexBytes:quad length:sizeof(quad) atIndex:0];
                [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                                indexCount:6
                                 indexType:MTLIndexTypeUInt16
                               indexBuffer:backendBuffer->indexBuffer
                         indexBufferOffset:0];
            }
            // Following draws must not inherit the fluid's read-only depth state.
            if (is3d)
                [enc setDepthStencilState:ctx->depthTestEnabled
                    ? getOrCreateDepthStencilState(ctx) : getOrCreateNoDepthState(ctx)];
        }
        return true;
    }

} // namespace mbm

#endif // USE_METAL
