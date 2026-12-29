#ifndef MESH_MANAGER_IMPL_H
#define MESH_MANAGER_IMPL_H

// Private implementation storage for MESH_MBM / MESH_MBM_DEBUG.
// include/core_mbm/mesh-manager.h only forward-declares `struct Impl` on both classes - this header
// is the one place their actual fields are defined, mirroring how MESH_MANAGER::Impl already works
// (struct MESH_MANAGER::Impl, defined directly in mesh-manager.cpp). Included by every .cpp file in
// core_mbm that constructs or directly touches these classes' fields; everything else uses the public
// getter/setter methods declared in mesh-manager.h and never needs to see this header.

#include <mesh-manager.h>
#include <header-mesh.h>
#include <physics.h>
#include <skeletal-animation-foundation.h>
#include <skeletal-gpu-lbs.h>
#include "private/normal-map-asset.h"
#include "private/morph-animation.h"
#include <atomic>
#include <memory>
#include <string>
#include <thread>
#include <vector>

namespace mbm
{
#if defined(USE_MESH_MORPH_TRANSITION)
    struct MORPH_TRANSITION_INFO_V11
    {
        bool pairedMeshMode = false;
        std::string name;
        std::string forwardCarrierPath;
        std::string reverseCarrierPath;
        std::string destinationPath;
        std::string forwardTargetName;
        std::string reverseTargetName;
        std::string forwardTextureAtlasPath;
        std::string reverseTextureAtlasPath;
        std::string sourceAnimationName;
        std::string destinationAnimationName;
        float crossoverProgress = 0.5f;
        float defaultDuration = 2.0f;
        float sourceHandoffTime = 0.0f;
        float destinationStartTime = 0.0f;
    };
#endif

    struct ARTICULATED_TRACK_DATA
    {
        util::ARTICULATED_TRACK_V11 header;
        std::vector<util::ARTICULATED_KEY_V11> keys;
    };

    struct ARTICULATED_CLIP_DATA
    {
        util::ARTICULATED_CLIP_V11 header;
        std::vector<ARTICULATED_TRACK_DATA> tracks;
    };

    struct ACTIVE_ARTICULATED_CLIP
    {
        uint32_t clipIndex = 0;
        float time = 0.0f;
        int priority = 0;
        uint64_t sequence = 0;
        float blendDuration = 0.0f;
        float blendElapsed = 0.0f;
        float weight = 1.0f;
        bool paused = false;
        bool ended = false;
    };

    struct ARTICULATED_ANIMATION_PLAYER::Impl
    {
        std::vector<ACTIVE_ARTICULATED_CLIP> activeClips;
        uint64_t sequence = 0;
    };

    struct SKELETAL_ANIMATION_PLAYER::Impl
    {
        uint32_t clipIndex = UINT32_MAX;
        float time = 0.0f;
        uint32_t absoluteLayerClipIndex = UINT32_MAX;
        float absoluteLayerTime = 0.0f;
        float absoluteLayerWeight = 0.0f;
        float absoluteLayerFadeStartWeight = 0.0f;
        float absoluteLayerFadeTargetWeight = 0.0f;
        float absoluteLayerFadeDuration = 0.0f;
        float absoluteLayerFadeElapsed = 0.0f;
        bool absoluteLayerFadeActive = false;
        bool absoluteLayerActive = false;
        bool additiveLayer = false;
        bool crossFadeActive = false;
        bool layerPaused = false;
        std::unordered_map<uint64_t, float> layerBoneMask;
        float playbackSpeed = 1.0f;
        bool active = false;
        bool paused = false;
        bool baseCompletionNotified = false;
        bool layerCompletionNotified = false;
        SKELETAL_SHADER_METHOD requestedSkinningMethod = SKELETAL_SHADER_METHOD::LBS;
        SKELETAL_SHADER_METHOD resolvedSkinningMethod = SKELETAL_SHADER_METHOD::LBS;
        const char *skinningResolutionReason = "explicit-lbs";
        std::vector<float> paletteRows;
        std::vector<MATRIX> evaluatedGlobalTransforms;
        std::vector<MATRIX> previousEvaluatedGlobalTransforms;
        std::vector<MATRIX> rawEvaluatedGlobalTransforms;
        std::vector<MATRIX> previousRawEvaluatedGlobalTransforms;
        bool evaluatedMotionDeltaValid = false;
        bool authoringPose = false;
        bool automaticRootMotionEnabled = false;
        bool automaticRootMotionApplyRotation = false;
        std::string automaticRootMotionBoneName;
        uint64_t automaticRootMotionBoneId = 0;
    };

    struct MESH_MBM::Impl
    {
        // Deprecated: no longer applied to a loaded renderizable's position/angle at load time
        // (previously "Default position"/"Default angle" -- confusing, unused in practice, editing
        // it back to 0 visibly misaligned meshes that silently depended on a nonzero value). Field
        // kept only so existing .msh files' SECTION_MATERIAL_TRANSFORM payload still round-trips
        // byte-for-byte; there is no public getter/setter left, deliberately, so nothing new can
        // start relying on it again.
        VEC3 positionOffset_deprecated;
        VEC3 angleDefault_deprecated;
        util::MATERIAL material;
        PHYSICS_COLLIDERS physicsColliders;
        bool hasPhysicsColliders = false;
        VEC3 renderBoundsMin;
        VEC3 renderBoundsMax;
        bool hasRenderBounds;
        util::PHYSICS_RIG_V11 physicsRig;
        bool hasPhysicsRig = false;
        util::INFO_ANIMATION infoAnimation;
        util::AUTOPLAY_ANIMATION_V11 autoplayAnimation;
        util::INFO_DRAW_MODE info_mode;
        BUFFER_MESH *buffer;
        std::string fileName;
        VEC2 zoomEditorSprite;
        util::TYPE_MESH typeMe;
        int16_t hasNormTex[2];
        uint8_t depthUberImage;
        int sizeCoordTexFrame_0;
        VEC2 *coordTexFrame_0;
        uint32_t totalFramesMesh;
        void *extraInfo;
        std::vector<util::ARTICULATED_PART_V11> articulatedParts;
        std::vector<ARTICULATED_CLIP_DATA> articulatedClips;
        skeletal::CANONICAL_SKELETON canonicalSkeleton;
        skeletal::CANONICAL_WEIGHTS canonicalWeights;
        std::vector<skeletal::CANONICAL_WEIGHT_PROFILE> skeletalWeightProfiles;
        skeletal::CANONICAL_ANIMATIONS canonicalAnimations;
        skeletal::CANONICAL_ANIMATIONS editorPreviewOriginalAnimations;
        bool editorPreviewAnimationsActive = false;
        skeletal::CANONICAL_SOCKETS canonicalSockets;
        morph::ASSET morphAsset;
#if defined(USE_MESH_MORPH_TRANSITION)
        MORPH_TRANSITION_INFO_V11 morphTransitionInfo;
        bool hasMorphTransitionInfo = false;
#endif
        // Immutable runtime preparation; pending uploads share its lifetime.
        std::shared_ptr<const normal_map::ASSET_FRAMES> normalMapFrames;
        normal_map::MATERIAL_SETTINGS_MAP normalMapMaterials;
        skeletal::GPU_SKINNING_INPUT gpuSkinningInput;
        std::vector<skeletal::GPU_SKINNING_INPUT> gpuWeightProfileInputs;
        std::vector<VEC3> skeletalBindPositions;
        std::vector<VEC3> skeletalBindNormals;
        std::vector<VEC2> skeletalBindUvs;
        std::vector<uint16_t> skeletalBindIndices;
        uint32_t skeletalBindFrameIndex = UINT32_MAX;
        bool skeletalBindHasNormals = false;
        bool skeletalBindHasUvs = false;
        bool skeletalBindHasIndices = false;
    };

    struct MESH_MBM_DEBUG::Impl
    {
        int32_t  backBufferWidth  = 0;
        int32_t  backBufferHeight = 0;
        uint16_t formatVersion    = MBM_V11_FORMAT_VERSION; // default for not-yet-saved/in-memory meshes
        util::HEADER_MESH headerMesh;
        PHYSICS_COLLIDERS physicsColliders;
        PHYSICS_COLLIDERS legacyPhysicsColliders;
        bool hasPhysicsColliders = false;
        bool hasLegacyPhysics = false;
        util::INFO_ANIMATION infoAnimation;
        util::AUTOPLAY_ANIMATION_V11 autoplayAnimation;
        util::INFO_DRAW_MODE info_mode;
        VEC3 renderBoundsMin = VEC3(0, 0, 0);
        VEC3 renderBoundsMax = VEC3(0, 0, 0);
        bool hasRenderBounds = false;
        bool renderBoundsExplicit = false;
        util::PHYSICS_RIG_V11 physicsRig;
        bool hasPhysicsRig = false;
        VEC2 zoomEditorSprite;
        util::TYPE_MESH typeMe;
        int sizeCoordTexFrame_0;
        VEC2 *coordTexFrame_0;
        // Deprecated: see MESH_MBM::Impl's positionOffset_deprecated/angleDefault_deprecated above
        // for the full rationale. Kept only for SECTION_MATERIAL_TRANSFORM round-trip fidelity;
        // no public getter/setter exists anymore.
        VEC3 positionOffset_deprecated;
        VEC3 angleDefault_deprecated;
        std::vector<util::BUFFER_MESH_DEBUG *> buffer;
        std::string fileName;
        std::vector<int> lsBlendOperation;
        void *extraInfo;
        skeletal::CANONICAL_SKELETON canonicalSkeleton;
        skeletal::CANONICAL_WEIGHTS canonicalWeights;
        std::vector<skeletal::CANONICAL_WEIGHT_PROFILE> skeletalWeightProfiles;
        skeletal::CANONICAL_ANIMATIONS canonicalAnimations;
        skeletal::CANONICAL_SOCKETS canonicalSockets;
        morph::ASSET morphAsset;
#if defined(USE_MESH_MORPH_TRANSITION)
        MORPH_TRANSITION_INFO_V11 morphTransitionInfo;
        bool hasMorphTransitionInfo = false;
#endif
        normal_map::ASSET_FRAMES normalMapFrames;
        normal_map::MATERIAL_SETTINGS_MAP normalMapMaterials;
        skeletal::SKELETAL_POSE authoringPose;
        std::vector<float> authoringPaletteRows;
        bool authoringPoseValid = false;
        std::vector<util::ARTICULATED_PART_V11> articulatedParts;
        std::vector<ARTICULATED_CLIP_DATA> articulatedClips;
        std::thread simplifyWorker;
        std::atomic<MESH_SIMPLIFY_STATE> simplifyState{MESH_SIMPLIFY_STATE::IDLE};
        std::atomic<float> simplifyProgress{0.0f};
        // 0 accepts cancellation, 1 cancelled, 2 commit/terminal result owns the operation.
        std::atomic<int> simplifyCommitGate{0};
        MESH_SIMPLIFY_REPORT simplifyReport;
        std::string simplifyError;
    };
}

#endif
