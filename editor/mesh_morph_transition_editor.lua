--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to     |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Offline authoring tool for mapping a destination surface onto a source MSH carrier.
]]--

tImGui = require 'ImGui'
tUtil = require 'editor_utils'
tLang = require 'lang.language'

local tTopology = require 'morph_surface_topology'
local tCorrespondence = require 'mesh_morph_correspondence'
local tSurfaceNormals = require 'morph_surface_normals'
local tRegionEditor = require 'mesh_morph_transition_regions'
local tWeightTransfer = require 'mesh_morph_weight_transfer'
local tTextureTransfer = require 'mesh_morph_texture_transfer'
local tVolumes = require 'mesh_morph_transition_volumes'
local tGuides = require 'mesh_morph_transition_guides'
local tVolumeGizmo = require 'mesh_morph_transition_box_gizmo'
local tAssetPaths = require 'editor_asset_paths'
local tProject = require 'mesh_morph_transition_project'
local tRuntimePreview = require 'mesh_morph_transition_preview'

local function dpCall(fn, ...)
    local result = table.pack(pcall(fn, ...))
    if not result[1] then
        print('[mesh_morph_transition] ' .. tostring(result[2]))
    end
    return table.unpack(result, 1, result.n)
end

local E = {
    source = nil,
    destination = nil,
    mappingJob = nil,
    mapping = nil,
    mappingStats = nil,
    surfaceIndex = nil,
    reverseMappingJob = nil,
    reverseMapping = nil,
    reverseMappingStats = nil,
    reverseSurfaceIndex = nil,
    mappingVolumeSurfaceIndices = nil,
    mappingVolumePointFilters = nil,
    reverseMappingVolumeSurfaceIndices = nil,
    reverseMappingVolumePointFilters = nil,
    previewMesh = nil,
    previewTempPath = nil,
    previewTargetName = nil,
    carrierApproxMesh = nil,
    carrierApproxTempPath = nil,
    exactEndpointMesh = nil,
    exactEndpointTempPath = nil,
    reversePreviewMesh = nil,
    reversePreviewTempPath = nil,
    reversePreviewTargetName = nil,
    previewAnimationPlaying = false,
    carrierApproxAnimationPlaying = false,
    exactEndpointAnimationPlaying = false,
    reverseAnimationPlaying = false,
    midpointPosesFrozen = false,
    weightTransferJob = nil,
    weightTransferSourceWeights = nil,
    weightTransferMap = nil,
    weightTransferStats = nil,
    weightTransferEdits = nil,
    textureTransferJob = nil,
    textureTransferPreviewInfo = nil,
    textureTransferPreviewPath = nil,
    textureTransferSavedPath = nil,
    textureTransferPendingSavePath = nil,
    textureTransferBytes = nil,
    textureTransferSourcePath = nil,
    textureTransferDestinationPath = nil,
    sourceTexturePath = '',
    destinationTexturePath = '',
    textureTransferStats = nil,
    textureTransferWidth = 0,
    textureTransferHeight = 0,
    reverseTextureTransferJob = nil,
    reverseTextureTransferPreviewInfo = nil,
    reverseTextureTransferPreviewPath = nil,
    reverseTextureTransferSavedPath = nil,
    reverseTextureTransferPendingSavePath = nil,
    reverseTextureTransferBytes = nil,
    reverseTextureTransferCarrierPath = nil,
    reverseTextureTransferTargetPath = nil,
    reverseTextureTransferStats = nil,
    reverseTextureTransferWidth = 0,
    reverseTextureTransferHeight = 0,
    workspace = 1,
    workspaces = {source = 1, destination = 2, atlas = 3, morph = 4, compare = 5},
    poseComparison = {active = false},
    projectPath = nil,
    projectRestorePending = nil,
    bakeAtlasesOnSave = false,
    timelinePlaying = false,
    timelineDuration = 2,
    timelineElapsed = 0,
    useAnimationPose = true,
    timelineAnimateClips = false,
    timelineHeight = 250,
    panelRight = 410,
    controlDown = false,
    uiFlags = {},
    animationSampleStates = {},
    sourceMorphPreviewProgress = 0,
    destinationMorphPreviewProgress = 1,
    skeletalAnimationIndex = 1,
    destinationSkeletalAnimationIndex = 1,
    pairedAnimationNames = {},
    pairedSourceAnimationIndices = {},
    pairedDestinationAnimationIndices = {},
    pairedDestinationBySource = {},
    sourceHandoffTime = 0,
    destinationStartTime = 0,
    status = '',
    lastOverlayStatus = '',
    targetName = 'morph_to_destination',
    reverseTargetName = 'morph_to_source',
    sourceSubset = 1,
    destinationSubset = 1,
    mappingOptionMode = 1,
    useRegions = false,
    regionSide = 1,
    regionEditing = false,
    regions = tRegionEditor.new(),
    volumePairs = {},
    volumePairLabels = {},
    activeVolumePair = 1,
    volumeConstraintsEnabled = true,
    guidePairs = {},
    guidePairLabels = {},
    activeGuidePair = 1,
    guideArrowDrag = nil,
    volumeOverlayLines = {source = nil, destination = nil},
    volumeOverlayFaces = {source = nil, destination = nil},
    guideOverlayLines = {source = nil, destination = nil},
    guideArrowHandleLines = {source = nil, destination = nil},
    volumeOverlayDirty = true,
    volumeGizmo = tVolumeGizmo.new(),
    distancePreview = {side = nil, vertexIndex = nil, point = nil, lines = {}, picking = false},
    sourceRegionWeights = nil,
    destinationRegionWeights = nil,
    limitDistance = false,
    maxDistance = 1,
    morphWeight = 0,
    reverseMorphWeight = 0.5,
    transitionProgress = 0.5,
    view = 1,
    camera = {fx = 0, fy = 0, fz = 0, distance = 10, azimuth = 0.45, elevation = 0.22},
    light = {
        enabled = true,
        ambientColor = {r = 0.2, g = 0.2, b = 0.2, a = 1},
        directionalColor = {r = 1, g = 1, b = 1, a = 1},
        directionalDirection = {x = -0.373, y = -0.635, z = -0.677},
        orbit = {azimuth = 0.504, elevation = 0.690}
    },
    cameraDrag = nil,
    cameraPan = nil,
    sourceCarrierExported = false,
    destinationCarrierExported = false,
    sourceCarrierPath = '',
    destinationCarrierPath = '',
    runtimeTransitionExported = false,
    runtimeTransitionDirty = true,
    runtimeTransitionOutputPath = nil,
    runtimeTransitionDestinationOutputPath = nil,
    sourceAtlasExported = false,
    destinationAtlasExported = false,
    actionDirty = {
        sourceMapping = true,
        destinationMapping = true,
        sourceCarrierPreview = false,
        destinationCarrierPreview = false,
        sourceCarrierExport = false,
        destinationCarrierExport = false,
        sourceAtlas = false,
        destinationAtlas = false,
        sourceAtlasExport = false,
        destinationAtlasExport = false
    }
}

local setWorkspace
local setView
local applyWorkspaceAnimationSamples
local stopPoseSample
local refreshVolumeOverlay
local refreshDistancePreview
local clearCorrespondence
local textureAtlasBatch

local function L(key)
    return tLang.L('mmt_' .. key)
end

local function updateStatusOverlay(force)
    local message=E.status
    if type(message)~='string' then return end
    if message=='' then E.lastOverlayStatus='';return end
    if not force and message==E.lastOverlayStatus then return end
    E.lastOverlayStatus=message
    -- Progress is already visible in the workspace; keep the overlay for
    -- discrete actions and their results instead of updating it every frame.
    if message:match('%d+%%') then return end
    tUtil.showMessage(message,6)
end

local function drawActionButton(label,id,needsAction)
    if needsAction then
        tImGui.PushStyleColor('ImGuiCol_Text',{r=1,g=1,b=1,a=1})
        tImGui.PushStyleColor('ImGuiCol_Button',{r=0.85,g=0.45,b=0.05,a=1})
        tImGui.PushStyleColor('ImGuiCol_ButtonHovered',{r=1,g=0.60,b=0.10,a=1})
    end
    local pressed=tImGui.Button(label..id)
    if needsAction then tImGui.PopStyleColor(3) end
    return pressed
end

local function markCorrespondenceActionsDirty(preserveRuntimeTransition)
    if not preserveRuntimeTransition then E.runtimeTransitionDirty=true end
    E.actionDirty.sourceMapping=true
    E.actionDirty.destinationMapping=true
    E.actionDirty.sourceCarrierPreview=E.actionDirty.sourceCarrierPreview or
        E.mapping~=nil or E.previewMesh~=nil
    E.actionDirty.destinationCarrierPreview=E.actionDirty.destinationCarrierPreview or
        E.reverseMapping~=nil or E.reversePreviewMesh~=nil
    if E.sourceCarrierExported then E.actionDirty.sourceCarrierExport=true end
    if E.destinationCarrierExported then E.actionDirty.destinationCarrierExport=true end
    if E.sourceAtlasExported or E.textureTransferSavedPath~=nil then
        E.actionDirty.sourceAtlasExport=true
    end
    if E.destinationAtlasExported or E.reverseTextureTransferSavedPath~=nil then
        E.actionDirty.destinationAtlasExport=true
    end
    E.actionDirty.sourceAtlas=E.actionDirty.sourceAtlas or
        E.textureTransferPreviewInfo~=nil or E.textureTransferBytes~=nil or
        E.textureTransferSavedPath~=nil or E.textureTransferJob~=nil or E.bakeAtlasesOnSave
    E.actionDirty.destinationAtlas=E.actionDirty.destinationAtlas or
        E.reverseTextureTransferPreviewInfo~=nil or E.reverseTextureTransferBytes~=nil or
        E.reverseTextureTransferSavedPath~=nil or E.reverseTextureTransferJob~=nil or
        E.bakeAtlasesOnSave
end

local function releaseRuntimeMesh(object)
    if not object then return end
    object.alwaysRender = false
    dpCall(function() object:destroy() end)
end

local function createRuntimeMeshWithMorphLighting(path)
    local restoreEnabled = E.light and E.light.enabled == true
    if not restoreEnabled then
        dpCall(function() mbm.setLightEnabled('3d', true) end)
    end
    local createOk, object = dpCall(function() return mesh:new('3d') end)
    if not createOk then object = nil end
    local loadOk, loaded = false, false
    if createOk and object then
        loadOk, loaded = dpCall(function() return object:load(path) end)
    end
    if not restoreEnabled then
        dpCall(function() mbm.setLightEnabled('3d', false) end)
    end
    return createOk and loadOk, object, loaded
end

local function refreshMorphLightState()
    local ok, state = dpCall(function() return mbm.getLightState('3d') end)
    if not ok or type(state) ~= 'table' then
        state = {
            enabled = true,
            ambientColor = {r = 0.2, g = 0.2, b = 0.2, a = 1},
            directionalColor = {r = 1, g = 1, b = 1, a = 1},
            directionalDirection = {x = -0.373, y = -0.635, z = -0.677}
        }
    end
    local ambient = state.ambientColor or {}
    state.ambientColor = {r = ambient.r or 0.2, g = ambient.g or 0.2,
        b = ambient.b or 0.2, a = ambient.a or 1}
    local directionalColor = state.directionalColor or {}
    state.directionalColor = {r = directionalColor.r or 1, g = directionalColor.g or 1,
        b = directionalColor.b or 1, a = directionalColor.a or 1}
    local direction = state.directionalDirection or {}
    local directionLength = (direction.x or 0)^2 + (direction.y or 0)^2 + (direction.z or 0)^2
    if directionLength < 0.000001 then
        direction = {x = -0.373, y = -0.635, z = -0.677}
    end
    state.directionalDirection = {x = direction.x, y = direction.y, z = direction.z}
    state.enabled = state.enabled == true
    state.orbit = tUtil.orbitFromDir(state.directionalDirection)
    E.light = state
end

local function applyMorphLightState(state)
    E.light = {
        enabled = state.enabled == true,
        ambientColor = {r = state.ambientColor.r, g = state.ambientColor.g,
            b = state.ambientColor.b, a = state.ambientColor.a or 1},
        directionalColor = {r = state.directionalColor.r, g = state.directionalColor.g,
            b = state.directionalColor.b, a = state.directionalColor.a or 1},
        directionalDirection = {x = state.directionalDirection.x,
            y = state.directionalDirection.y, z = state.directionalDirection.z}
    }
    E.light.orbit = tUtil.orbitFromDir(E.light.directionalDirection)
    dpCall(function() mbm.setAmbientLight('3d', E.light.ambientColor) end)
    dpCall(function() mbm.setDirectionalLightColor('3d', E.light.directionalColor) end)
    dpCall(function()
        local direction = E.light.directionalDirection
        mbm.setDirectionalLightDirection('3d', direction.x, direction.y, direction.z)
    end)
    dpCall(function() mbm.setLightEnabled('3d', E.light.enabled) end)
end

local function applyCamera()
    local camera = mbm.getCamera('3d')
    local c = E.camera
    local horizontal = math.cos(c.elevation) * c.distance
    camera:setPos(c.fx + math.sin(c.azimuth) * horizontal,
        c.fy + math.sin(c.elevation) * c.distance,
        c.fz + math.cos(c.azimuth) * horizontal)
    camera:setFocus(c.fx, c.fy, c.fz)
end

local function setPoseComparisonLayout(enabled, fitCamera)
    local comparison=E.poseComparison
    if enabled then
        if comparison.active then return true end
        if not E.source or not E.destination then return false end

        local function copyPosition(object)
            local ok,position=dpCall(function() return object:getPos() end)
            if not ok or not position then return {x=0,y=0,z=0} end
            return {x=tonumber(position.x) or 0,y=tonumber(position.y) or 0,
                z=tonumber(position.z) or 0}
        end
        local function copyCamera(camera)
            return {fx=camera.fx,fy=camera.fy,fz=camera.fz,distance=camera.distance,
                azimuth=camera.azimuth,elevation=camera.elevation}
        end

        local sourcePosition=copyPosition(E.source.mesh)
        local destinationPosition=copyPosition(E.destination.mesh)
        local sourceBounds=E.source.topology.bounds
        local destinationBounds=E.destination.topology.bounds
        local sourceCenter={x=(sourceBounds.minX+sourceBounds.maxX)*0.5,
            y=(sourceBounds.minY+sourceBounds.maxY)*0.5,
            z=(sourceBounds.minZ+sourceBounds.maxZ)*0.5}
        local destinationCenter={x=(destinationBounds.minX+destinationBounds.maxX)*0.5,
            y=(destinationBounds.minY+destinationBounds.maxY)*0.5,
            z=(destinationBounds.minZ+destinationBounds.maxZ)*0.5}
        local sourceWidth=math.max(0.001,sourceBounds.maxX-sourceBounds.minX)
        local destinationWidth=math.max(0.001,
            destinationBounds.maxX-destinationBounds.minX)
        local gap=math.max(0.001,math.max(sourceWidth,destinationWidth)*0.15)
        local totalWidth=sourceWidth+gap+destinationWidth
        local centerX=(sourcePosition.x+sourceCenter.x+
            destinationPosition.x+destinationCenter.x)*0.5
        local centerY=(sourcePosition.y+sourceCenter.y+
            destinationPosition.y+destinationCenter.y)*0.5
        local centerZ=(sourcePosition.z+sourceCenter.z+
            destinationPosition.z+destinationCenter.z)*0.5
        local destinationTargetX=centerX-totalWidth*0.5+destinationWidth*0.5
        local sourceTargetX=centerX+totalWidth*0.5-sourceWidth*0.5

        comparison.sourcePosition=sourcePosition
        comparison.destinationPosition=destinationPosition
        comparison.camera=copyCamera(E.camera)
        comparison.active=true
        dpCall(function()
            E.source.mesh:setPos(sourceTargetX-sourceCenter.x,centerY-sourceCenter.y,
                centerZ-sourceCenter.z)
        end)
        dpCall(function()
            E.destination.mesh:setPos(destinationTargetX-destinationCenter.x,
                centerY-destinationCenter.y,centerZ-destinationCenter.z)
        end)
        if fitCamera~=false then
            local height=math.max(sourceBounds.maxY-sourceBounds.minY,
                destinationBounds.maxY-destinationBounds.minY)
            local depth=math.max(sourceBounds.maxZ-sourceBounds.minZ,
                destinationBounds.maxZ-destinationBounds.minZ)
            E.camera.fx=centerX
            E.camera.fy=centerY
            E.camera.fz=centerZ
            E.camera.distance=math.max(1,
                math.sqrt(totalWidth*totalWidth+height*height+depth*depth)*2)
        end
        applyCamera()
        return true
    end

    if not comparison.active then return true end
    if E.source and E.source.mesh and comparison.sourcePosition then
        local position=comparison.sourcePosition
        dpCall(function() E.source.mesh:setPos(position.x,position.y,position.z) end)
    end
    if E.destination and E.destination.mesh and comparison.destinationPosition then
        local position=comparison.destinationPosition
        dpCall(function() E.destination.mesh:setPos(position.x,position.y,position.z) end)
    end
    if comparison.camera then
        E.camera.fx=comparison.camera.fx
        E.camera.fy=comparison.camera.fy
        E.camera.fz=comparison.camera.fz
        E.camera.distance=comparison.camera.distance
        E.camera.azimuth=comparison.camera.azimuth
        E.camera.elevation=comparison.camera.elevation
    end
    comparison.active=false
    comparison.sourcePosition=nil
    comparison.destinationPosition=nil
    comparison.camera=nil
    applyCamera()
    return true
end

local function stopHiddenSkeletalPreview(object,playingField)
    if not object or not E[playingField] then return end
    local ok,stopped=dpCall(function() return object:stopSkeletalAnimation() end)
    E[playingField]=false
    if not ok or stopped~=true then E.status=L('preview_animation_failed') end
end

local function detachExactEndpointPoseSharing()
    if E.exactEndpointMesh then
        dpCall(function() return E.exactEndpointMesh:disableSkeletalPoseSharing() end)
    end
end

local function applyTransitionCarrierWeights()
    local progress=math.max(0,math.min(1,E.transitionProgress))
    E.morphWeight=progress
    E.reverseMorphWeight=1-progress
    if E.previewMesh and E.previewTargetName then
        local ok,result=dpCall(function()
            return E.previewMesh:setMorphWeight(E.previewTargetName,E.morphWeight)
        end)
        if not ok or result~=true then E.status=L('preview_weight_failed') end
    end
    if E.reversePreviewMesh and E.reversePreviewTargetName then
        local ok,result=dpCall(function()
            return E.reversePreviewMesh:setMorphWeight(
                E.reversePreviewTargetName,E.reverseMorphWeight)
        end)
        if not ok or result~=true then E.status=L('preview_weight_failed') end
    end
end

local function morphPreviewReady()
    return E.source~=nil and E.destination~=nil and E.previewMesh~=nil and
        E.reversePreviewMesh~=nil
end

local function morphMappingsReady()
    return E.source~=nil and E.destination~=nil and E.mapping~=nil and
        E.reverseMapping~=nil and E.mappingJob==nil and E.reverseMappingJob==nil and
        E.mappingStats~=nil and (E.mappingStats.matched or 0)>0 and
        E.reverseMappingStats~=nil and (E.reverseMappingStats.matched or 0)>0
end

local function activeVolumeGizmoBox()
    if (E.mappingOptionMode~=3 and E.mappingOptionMode~=4) or E.useAnimationPose then
        return nil,nil
    end
    local side
    if E.workspace==E.workspaces.source and E.view==1 then
        side='source'
    elseif E.workspace==E.workspaces.destination and E.view==2 then
        side='destination'
    end
    local pair
    if E.mappingOptionMode==4 then
        pair=side and E.guidePairs[E.activeGuidePair] or nil
        return side,pair and pair[side] and pair[side].box or nil
    end
    pair=side and E.volumePairs[E.activeVolumePair] or nil
    return side,pair and pair[side] or nil
end

local function volumeGizmoBoxForDrag(drag)
    if not drag then return nil end
    if drag.kind=='guide' then
        local pair=E.guidePairs[drag.pairIndex]
        local guide=pair and pair[drag.side]
        return guide and guide.box or nil
    end
    local pair=E.volumePairs[drag.pairIndex]
    return pair and pair[drag.side] or nil
end

local function isGuideArrowEditMode()
    return E.volumeGizmo.mode=='guide-direction' or E.volumeGizmo.mode=='guide-length'
end

local function activeGuideArrow(side)
    if not side or E.mappingOptionMode~=4 or E.useAnimationPose or E.regionEditing or
            not isGuideArrowEditMode() then return nil end
    local pair=E.guidePairs[E.activeGuidePair]
    return pair and pair[side] or nil
end

local function guideArrowCameraNormal()
    local elevation,azimuth=E.camera.elevation,E.camera.azimuth
    local horizontal=math.cos(elevation)
    return {x=math.sin(azimuth)*horizontal,y=math.sin(elevation),
        z=math.cos(azimuth)*horizontal}
end

local function guideArrowRay(sx,sy)
    local ok,ox,oy,oz,dx,dy,dz=dpCall(mbm.getPickRay,sx,sy)
    if not ok or type(ox)~='number' or type(oy)~='number' or type(oz)~='number' or
            type(dx)~='number' or type(dy)~='number' or type(dz)~='number' then return nil end
    return {x=ox,y=oy,z=oz},{x=dx,y=dy,z=dz}
end

local function guideArrowRayPointDistance(sx,sy,point)
    local origin,direction=guideArrowRay(sx,sy)
    if not origin then return nil end
    local dx,dy,dz=direction.x,direction.y,direction.z
    local lengthSquared=dx*dx+dy*dy+dz*dz
    if lengthSquared<=1e-12 then return nil end
    local px,py,pz=point.x-origin.x,point.y-origin.y,point.z-origin.z
    local distance=(px*dx+py*dy+pz*dz)/lengthSquared
    if distance<0 then return nil end
    local ex,ey,ez=px-dx*distance,py-dy*distance,pz-dz*distance
    return math.sqrt(ex*ex+ey*ey+ez*ez)
end

local function guideArrowRayPlaneHit(sx,sy,point,normal)
    local origin,direction=guideArrowRay(sx,sy)
    if not origin then return nil end
    local denominator=normal.x*direction.x+normal.y*direction.y+normal.z*direction.z
    if math.abs(denominator)<1e-6 then return nil end
    local distance=((point.x-origin.x)*normal.x+(point.y-origin.y)*normal.y+
        (point.z-origin.z)*normal.z)/denominator
    if distance<0 then return nil end
    return {x=origin.x+direction.x*distance,y=origin.y+direction.y*distance,
        z=origin.z+direction.z*distance}
end

local function beginGuideArrowDrag(side,guide,sx,sy)
    local mode=E.volumeGizmo.mode
    if mode~='guide-direction' and mode~='guide-length' then return false end
    local tip,baseLength=tGuides.arrowTip(guide)
    if not tip then return false end
    local box=guide.box
    local extent=math.max(box.size.x,box.size.y,box.size.z)
    local pickRadius=math.max(extent*0.055,0.06)
    local pointDistance=guideArrowRayPointDistance(sx,sy,tip)
    if not pointDistance or pointDistance>pickRadius then return false end
    local directionLength=math.sqrt(guide.direction.x*guide.direction.x+
        guide.direction.y*guide.direction.y+guide.direction.z*guide.direction.z)
    if directionLength<=1e-8 then return false end
    local baseDirection={x=guide.direction.x/directionLength,
        y=guide.direction.y/directionLength,z=guide.direction.z/directionLength}
    local planeNormal=guideArrowCameraNormal()
    local startPlaneHit=guideArrowRayPlaneHit(sx,sy,tip,planeNormal)
    if not startPlaneHit then return false end
    local drag={mode=mode,side=side,pairIndex=E.activeGuidePair,baseLength=baseLength,
        baseDirection={x=baseDirection.x,y=baseDirection.y,z=baseDirection.z},
        baseUseDesiredDisplacement=guide.useDesiredDisplacement,
        baseDesiredDistance=guide.desiredDistance,mappingInvalidated=false,
        planePoint=tip,planeNormal=planeNormal,startPlaneHit=startPlaneHit,
        offset={x=tip.x-startPlaneHit.x,y=tip.y-startPlaneHit.y,
            z=tip.z-startPlaneHit.z}}
    if mode=='guide-length' then
        local alongView=baseDirection.x*planeNormal.x+baseDirection.y*planeNormal.y+
            baseDirection.z*planeNormal.z
        local screenAxis={x=baseDirection.x-planeNormal.x*alongView,
            y=baseDirection.y-planeNormal.y*alongView,
            z=baseDirection.z-planeNormal.z*alongView}
        local screenAxisLengthSquared=screenAxis.x*screenAxis.x+screenAxis.y*screenAxis.y+
            screenAxis.z*screenAxis.z
        if screenAxisLengthSquared<=1e-4 then
            local azimuth=E.camera.azimuth
            local right={x=math.cos(azimuth),y=0,z=-math.sin(azimuth)}
            screenAxis={x=planeNormal.y*right.z-planeNormal.z*right.y,
                y=planeNormal.z*right.x-planeNormal.x*right.z,
                z=planeNormal.x*right.y-planeNormal.y*right.x}
            screenAxisLengthSquared=screenAxis.x*screenAxis.x+screenAxis.y*screenAxis.y+
                screenAxis.z*screenAxis.z
        end
        drag.screenAxis=screenAxis
        drag.screenAxisLengthSquared=screenAxisLengthSquared
    end
    E.guideArrowDrag=drag
    return true
end

local function updateGuideArrowDrag(sx,sy)
    local drag=E.guideArrowDrag
    local pair=drag and E.guidePairs[drag.pairIndex] or nil
    local guide=pair and pair[drag.side] or nil
    if not guide then return false end
    local direction,distance
    if drag.mode=='guide-direction' then
        local hit=guideArrowRayPlaneHit(sx,sy,drag.planePoint,drag.planeNormal)
        if not hit then return false end
        local tip={x=hit.x+drag.offset.x,y=hit.y+drag.offset.y,z=hit.z+drag.offset.z}
        direction={x=tip.x-guide.box.center.x,y=tip.y-guide.box.center.y,
            z=tip.z-guide.box.center.z}
        distance=math.sqrt(direction.x*direction.x+direction.y*direction.y+
            direction.z*direction.z)
        if distance<=1e-6 then return false end
        direction.x,direction.y,direction.z=direction.x/distance,direction.y/distance,
            direction.z/distance
    else
        local hit=guideArrowRayPlaneHit(sx,sy,drag.planePoint,drag.planeNormal)
        if not hit then return false end
        local dx,dy,dz=hit.x-drag.startPlaneHit.x,hit.y-drag.startPlaneHit.y,
            hit.z-drag.startPlaneHit.z
        local delta=(dx*drag.screenAxis.x+dy*drag.screenAxis.y+dz*drag.screenAxis.z)/
            drag.screenAxisLengthSquared
        distance=math.max(0,drag.baseLength+delta)
        direction=drag.baseDirection
    end
    local changesDirection=drag.mode=='guide-direction' and
        (math.abs(guide.direction.x-direction.x)>1e-5 or
        math.abs(guide.direction.y-direction.y)>1e-5 or
        math.abs(guide.direction.z-direction.z)>1e-5)
    local changesLength=drag.mode=='guide-length' and
        (not guide.useDesiredDisplacement or math.abs(guide.desiredDistance-distance)>1e-5)
    local changed=changesDirection or changesLength
    if not changed then return false end
    guide.direction.x,guide.direction.y,guide.direction.z=
        direction.x,direction.y,direction.z
    if drag.mode=='guide-length' then
        guide.useDesiredDisplacement=true
        guide.desiredDistance=distance
    end
    E.volumeOverlayDirty=true
    if not drag.mappingInvalidated then
        drag.mappingInvalidated=true
        clearCorrespondence()
    end
    refreshVolumeOverlay()
    return true
end

local function cancelGuideArrowDrag()
    local drag=E.guideArrowDrag
    if not drag then return false end
    local pair=E.guidePairs[drag.pairIndex]
    local guide=pair and pair[drag.side] or nil
    E.guideArrowDrag=nil
    if not guide then return false end
    local changed=guide.useDesiredDisplacement~=drag.baseUseDesiredDisplacement or
        math.abs(guide.desiredDistance-drag.baseDesiredDistance)>1e-5 or
        math.abs(guide.direction.x-drag.baseDirection.x)>1e-5 or
        math.abs(guide.direction.y-drag.baseDirection.y)>1e-5 or
        math.abs(guide.direction.z-drag.baseDirection.z)>1e-5
    guide.direction.x,guide.direction.y,guide.direction.z=drag.baseDirection.x,
        drag.baseDirection.y,drag.baseDirection.z
    guide.useDesiredDisplacement=drag.baseUseDesiredDisplacement
    guide.desiredDistance=drag.baseDesiredDistance
    if changed then
        E.volumeOverlayDirty=true
        if drag.mappingInvalidated then clearCorrespondence() end
        refreshVolumeOverlay()
    end
    return changed
end

local function updateVolumeGizmo()
    local _,box=activeVolumeGizmoBox()
    local visible=box~=nil and not E.regionEditing and E.projectRestorePending==nil
    tVolumeGizmo.update(E.volumeGizmo,box,visible)
end

local function activeDistancePreviewSide()
    if E.workspace==E.workspaces.source and E.view==1 then return 'source' end
    if E.workspace==E.workspaces.destination and E.view==2 then return 'destination' end
    return nil
end

local function clearDistancePreview()
    local preview=E.distancePreview
    for _,object in pairs(preview.lines) do
        if object then object:destroy() end
    end
    preview.lines={}
    preview.side=nil
    preview.vertexIndex=nil
    preview.point=nil
    preview.picking=false
end

refreshDistancePreview=function(rebuild)
    local preview=E.distancePreview
    if rebuild and preview.point then
        local radius=math.max(0,E.maxDistance or 0)
        for plane=1,3 do
            local points={}
            for index=0,32 do
                local angle=index/32*math.pi*2
                local a,b=math.cos(angle)*radius,math.sin(angle)*radius
                local x,y,z
                if plane==1 then x,y,z=a,b,0
                elseif plane==2 then x,y,z=a,0,b
                else x,y,z=0,a,b end
                points[#points+1]=preview.point.x+x
                points[#points+1]=preview.point.y+y
                points[#points+1]=preview.point.z+z
            end
            local object=preview.lines[plane]
            if not object then
                object=line:new('3d',0,0,0)
                object:add(points)
                preview.lines[plane]=object
            else
                object:set(points,1)
            end
            object:setColor(preview.side=='source' and 0.1 or 1,
                preview.side=='source' and 0.85 or 0.62,
                preview.side=='source' and 1 or 0.15,1)
            object.alwaysOnTop=false
            object.alwaysRender=true
        end

        if radius<=1e-6 then
            local owner=E[preview.side]
            local bounds=owner and owner.topology and owner.topology.bounds
            local extent=bounds and math.max(bounds.maxX-bounds.minX,
                bounds.maxY-bounds.minY,bounds.maxZ-bounds.minZ) or 1
            local markerRadius=math.max(0.0001,extent*0.003)
            local point=preview.point
            local markerSegments={
                {point.x-markerRadius,point.y,point.z,point.x+markerRadius,point.y,point.z},
                {point.x,point.y-markerRadius,point.z,point.x,point.y+markerRadius,point.z},
                {point.x,point.y,point.z-markerRadius,point.x,point.y,point.z+markerRadius}
            }
            local marker=preview.lines[4]
            if not marker then
                marker=line:new('3d',0,0,0)
                for _,segment in ipairs(markerSegments) do marker:add(segment) end
                preview.lines[4]=marker
            else
                for index,segment in ipairs(markerSegments) do marker:set(segment,index) end
            end
            marker:setColor(preview.side=='source' and 0.1 or 1,
                preview.side=='source' and 0.85 or 0.62,
                preview.side=='source' and 1 or 0.15,1)
            marker.alwaysOnTop=false
            marker.alwaysRender=true
        end
    end

    local side=activeDistancePreviewSide()
    local visible=preview.point~=nil and preview.side==side and E.mappingOptionMode==2 and
        E.limitDistance and
        not E.useAnimationPose and not E.regionEditing
    if preview.picking and (not side or E.mappingOptionMode~=2 or not E.limitDistance or
            E.useAnimationPose) then
        preview.picking=false
    end
    for index,object in pairs(preview.lines) do
        object.visible=visible and (index~=4 or (E.maxDistance or 0)<=1e-6)
    end
end

refreshVolumeOverlay=function()
    if E.volumeOverlayDirty then
        local isGuide=E.mappingOptionMode==4
        local pair=isGuide and E.guidePairs[E.activeGuidePair] or
            E.volumePairs[E.activeVolumePair]
        for _,side in ipairs({'source','destination'}) do
            local sideData=pair and pair[side]
            local box=isGuide and sideData and sideData.box or sideData
            local segments=box and tVolumes.wireSegments(box) or {}
            local object=E.volumeOverlayLines[side]
            if #segments==0 then
                if object then object:destroy();E.volumeOverlayLines[side]=nil end
            elseif not object then
                object=line:new('3d',0,0,0)
                for _,segment in ipairs(segments) do object:add(segment) end
                E.volumeOverlayLines[side]=object
            else
                for index,segment in ipairs(segments) do object:set(segment,index) end
            end
            object=E.volumeOverlayLines[side]
            if object then
                object.alwaysOnTop=false
                object.alwaysOnTopPriority=0
                object.alwaysRender=true
                object:setColor(side=='source' and 0.1 or 1,
                    side=='source' and 0.85 or 0.62,side=='source' and 1 or 0.15,1)
            end

            local vertices=box and tVolumes.faceVertices(box) or {}
            object=E.volumeOverlayFaces[side]
            if #vertices==0 then
                if object then object:destroy();E.volumeOverlayFaces[side]=nil end
            else
                if not object then
                    object=shape:new('3d',0,0,0)
                    E.volumeOverlayFaces[side]=object
                end
                if not object:create(vertices) then
                    object:destroy()
                    E.volumeOverlayFaces[side]=nil
                else
                    object:setColor(side=='source' and 0.1 or 1,
                        side=='source' and 0.85 or 0.62,side=='source' and 1 or 0.15,0.12)
                    object.alwaysOnTop=false
                    object.alwaysOnTopPriority=0
                    object.alwaysRender=true
                end
            end

            local showArrow=isGuide and isGuideArrowEditMode()
            local guideSegments=showArrow and tGuides.arrowSegments(sideData) or nil
            object=E.guideOverlayLines[side]
            if not guideSegments then
                if object then object:destroy();E.guideOverlayLines[side]=nil end
            else
                if not object then
                    object=line:new('3d',0,0,0)
                    E.guideOverlayLines[side]=object
                    for _,segment in ipairs(guideSegments) do object:add(segment) end
                else
                    for index,segment in ipairs(guideSegments) do object:set(segment,index) end
                end
                object:setColor(side=='source' and 1 or 0.12,
                    side=='source' and 0.82 or 0.92,side=='source' and 0.05 or 1,
                    1)
                object.alwaysOnTop=true
                object.alwaysOnTopPriority=4
                object.alwaysRender=true
            end

            local handleSegments=showArrow and tGuides.arrowHandleSegments(sideData) or nil
            object=E.guideArrowHandleLines[side]
            if not handleSegments then
                if object then object:destroy();E.guideArrowHandleLines[side]=nil end
            else
                if not object then
                    object=line:new('3d',0,0,0)
                    E.guideArrowHandleLines[side]=object
                    for _,segment in ipairs(handleSegments) do object:add(segment) end
                else
                    for index,segment in ipairs(handleSegments) do object:set(segment,index) end
                end
                object:setColor(1,0.85,0.05,1)
                object.alwaysOnTop=true
                object.alwaysOnTopPriority=5
                object.alwaysRender=true
            end
        end
        E.volumeOverlayDirty=false
    end
    local showBoxes=(E.mappingOptionMode==3 or E.mappingOptionMode==4) and
        not E.useAnimationPose and not E.regionEditing
    if E.volumeOverlayLines.source then
        E.volumeOverlayLines.source.visible=showBoxes and
            E.workspace==E.workspaces.source and E.view==1
    end
    if E.volumeOverlayLines.destination then
        E.volumeOverlayLines.destination.visible=showBoxes and
            E.workspace==E.workspaces.destination and E.view==2
    end
    if E.volumeOverlayFaces.source then
        E.volumeOverlayFaces.source.visible=showBoxes and
            E.workspace==E.workspaces.source and E.view==1
    end
    if E.volumeOverlayFaces.destination then
        E.volumeOverlayFaces.destination.visible=showBoxes and
            E.workspace==E.workspaces.destination and E.view==2
    end
    if E.guideOverlayLines.source then
        E.guideOverlayLines.source.visible=E.mappingOptionMode==4 and not E.useAnimationPose and
            not E.regionEditing and isGuideArrowEditMode() and
            E.workspace==E.workspaces.source and E.view==1
    end
    if E.guideOverlayLines.destination then
        E.guideOverlayLines.destination.visible=E.mappingOptionMode==4 and not E.useAnimationPose and
            not E.regionEditing and isGuideArrowEditMode() and
            E.workspace==E.workspaces.destination and E.view==2
    end
    if E.guideArrowHandleLines.source then
        E.guideArrowHandleLines.source.visible=E.mappingOptionMode==4 and
            not E.useAnimationPose and not E.regionEditing and isGuideArrowEditMode() and
            E.workspace==E.workspaces.source and E.view==1
    end
    if E.guideArrowHandleLines.destination then
        E.guideArrowHandleLines.destination.visible=E.mappingOptionMode==4 and
            not E.useAnimationPose and not E.regionEditing and isGuideArrowEditMode() and
            E.workspace==E.workspaces.destination and E.view==2
    end
end

local function restoreWorkspaceAfterCarrierRemoval()
    E.timelinePlaying=false
    if E.workspace==E.workspaces.morph and not morphPreviewReady() then
        E.workspace=E.source and 1 or E.destination and 2 or 1
        setView(E.workspace)
    end
end

setView = function(index)
    if E.midpointPosesFrozen and index~=3 and index~=6 then
        E.midpointPosesFrozen=false
        stopHiddenSkeletalPreview(E.previewMesh,'previewAnimationPlaying')
        stopHiddenSkeletalPreview(E.reversePreviewMesh,'reverseAnimationPlaying')
    end
    if E.view~=index then
        if E.view==3 and index~=3 and not E.midpointPosesFrozen then
            stopHiddenSkeletalPreview(E.previewMesh,'previewAnimationPlaying')
        elseif E.view==4 and index~=4 then
            stopHiddenSkeletalPreview(E.carrierApproxMesh,'carrierApproxAnimationPlaying')
        elseif E.view==5 and index~=5 then
            stopHiddenSkeletalPreview(E.exactEndpointMesh,'exactEndpointAnimationPlaying')
        elseif E.view==6 and index~=6 and not E.midpointPosesFrozen then
            stopHiddenSkeletalPreview(E.reversePreviewMesh,'reverseAnimationPlaying')
        end
    end
    if index==7 then applyTransitionCarrierWeights() end
    E.view = index
    local progress=E.transitionProgress
    local transitionSource=index==7 and progress<=0
    local transitionDestination=index==7 and progress>=1
    local transitionForward=index==7 and progress>0 and
        (progress<0.5 or progress==0.5 and E.workspace~=2)
    local transitionReverse=index==7 and
        (progress>0.5 or progress==0.5 and E.workspace==2) and progress<1
    if E.source and E.source.mesh then
        E.source.mesh.visible = index == 1 or index==8 or transitionSource
    end
    if E.destination and E.destination.mesh then
        E.destination.mesh.visible = index == 2 or index==8 or transitionDestination
    end
    if E.previewMesh then E.previewMesh.visible = index == 3 or transitionForward end
    if E.carrierApproxMesh then E.carrierApproxMesh.visible = index == 4 end
    if E.exactEndpointMesh then E.exactEndpointMesh.visible = index == 5 end
    if E.reversePreviewMesh then
        E.reversePreviewMesh.visible = index == 6 or transitionReverse
    end
    local regionSide = E.mappingOptionMode==1 and E.useRegions and
        E.workspace~=E.workspaces.atlas and
        (index == 1 and 'source' or index == 2 and 'destination') or nil
    tRegionEditor.setVisible(E.regions, regionSide)
    if refreshVolumeOverlay then refreshVolumeOverlay() end
    if refreshDistancePreview then refreshDistancePreview() end
end

local function clearPreview()
    E.actionDirty.sourceCarrierPreview=true
    if E.midpointPosesFrozen and E.reversePreviewMesh then
        dpCall(function() return E.reversePreviewMesh:stopSkeletalAnimation() end)
        E.reverseAnimationPlaying=false
    end
    E.midpointPosesFrozen=false
    detachExactEndpointPoseSharing()
    releaseRuntimeMesh(E.previewMesh)
    E.previewMesh = nil
    if E.previewTempPath then
        os.remove(E.previewTempPath)
        E.previewTempPath = nil
    end
    E.previewTargetName = nil
    E.previewAnimationPlaying = false
    E.sourceMorphPreviewProgress=0
    if E.view == 3 or E.view==7 then setView(1) end
    restoreWorkspaceAfterCarrierRemoval()
end

local function clearCarrierApproxPreview()
    releaseRuntimeMesh(E.carrierApproxMesh)
    E.carrierApproxMesh=nil
    if E.carrierApproxTempPath then
        os.remove(E.carrierApproxTempPath)
        E.carrierApproxTempPath=nil
    end
    E.carrierApproxAnimationPlaying=false
    if E.view==4 then setView(E.previewMesh and 3 or 1) end
end

local function clearExactEndpointPreview()
    detachExactEndpointPoseSharing()
    releaseRuntimeMesh(E.exactEndpointMesh)
    E.exactEndpointMesh=nil
    if E.exactEndpointTempPath then
        os.remove(E.exactEndpointTempPath)
        E.exactEndpointTempPath=nil
    end
    E.exactEndpointAnimationPlaying=false
    if E.view==5 then
        setView(E.previewMesh and 3 or E.carrierApproxMesh and 4 or 1)
    end
end

local function clearReversePreview()
    E.actionDirty.destinationCarrierPreview=true
    if E.midpointPosesFrozen and E.previewMesh then
        dpCall(function() return E.previewMesh:setSkeletalAnimationPlaybackSpeed(1) end)
    end
    releaseRuntimeMesh(E.reversePreviewMesh)
    E.reversePreviewMesh=nil
    if E.reversePreviewTempPath then
        os.remove(E.reversePreviewTempPath)
        E.reversePreviewTempPath=nil
    end
    E.reversePreviewTargetName=nil
    E.reverseAnimationPlaying=false
    E.destinationMorphPreviewProgress=1
    E.midpointPosesFrozen=false
    if E.view==6 then setView(E.previewMesh and 3 or E.destination and 2 or 1)
    elseif E.view==7 then setView(E.source and 1 or E.destination and 2 or 1) end
    restoreWorkspaceAfterCarrierRemoval()
end

local function clearTextureTransfer()
    E.textureTransferJob=nil
    E.textureTransferBytes=nil
    E.textureTransferSourcePath=nil
    E.textureTransferDestinationPath=nil
    E.textureTransferStats=nil
    E.textureTransferWidth=0
    E.textureTransferHeight=0
    E.textureTransferPendingSavePath=nil
    if E.previewMesh then
        dpCall(function() return E.previewMesh:clearMorphTextureBlend() end)
    end
    if E.textureTransferPreviewInfo then
        dpCall(function() E.textureTransferPreviewInfo:release() end)
        E.textureTransferPreviewInfo=nil
    end
    if E.textureTransferPreviewPath and E.textureTransferPreviewPath ~= E.textureTransferSavedPath then
        os.remove(E.textureTransferPreviewPath)
    end
    E.textureTransferPreviewPath=nil
    E.textureTransferSavedPath=nil
end

local function clearReverseTextureTransfer()
    E.reverseTextureTransferJob=nil
    E.reverseTextureTransferBytes=nil
    E.reverseTextureTransferCarrierPath=nil
    E.reverseTextureTransferTargetPath=nil
    E.reverseTextureTransferStats=nil
    E.reverseTextureTransferWidth=0
    E.reverseTextureTransferHeight=0
    E.reverseTextureTransferPendingSavePath=nil
    if E.reversePreviewMesh then
        dpCall(function() return E.reversePreviewMesh:clearMorphTextureBlend() end)
    end
    if E.reverseTextureTransferPreviewInfo then
        dpCall(function() E.reverseTextureTransferPreviewInfo:release() end)
        E.reverseTextureTransferPreviewInfo=nil
    end
    if E.reverseTextureTransferPreviewPath and
            E.reverseTextureTransferPreviewPath ~= E.reverseTextureTransferSavedPath then
        os.remove(E.reverseTextureTransferPreviewPath)
    end
    E.reverseTextureTransferPreviewPath=nil
    E.reverseTextureTransferSavedPath=nil
end

clearCorrespondence=function(preserveRuntimeTransition)
    E.projectRestorePending=nil
    textureAtlasBatch=nil
    markCorrespondenceActionsDirty(preserveRuntimeTransition)
    if E.mappingJob and not E.mappingJob.done then
        tCorrespondence.cancelMapping(E.mappingJob)
    end
    E.mappingJob = nil
    if E.reverseMappingJob and not E.reverseMappingJob.done then
        tCorrespondence.cancelMapping(E.reverseMappingJob)
    end
    E.reverseMappingJob=nil
    E.reverseMapping=nil
    E.reverseMappingStats=nil
    E.reverseSurfaceIndex=nil
    E.mappingVolumeSurfaceIndices=nil
    E.mappingVolumePointFilters=nil
    E.reverseMappingVolumeSurfaceIndices=nil
    E.reverseMappingVolumePointFilters=nil
    if E.weightTransferJob and not E.weightTransferJob.done then
        tCorrespondence.cancelMapping(E.weightTransferJob)
    end
    E.weightTransferJob=nil
    E.weightTransferSourceWeights=nil
    E.weightTransferMap=nil
    E.weightTransferStats=nil
    E.weightTransferEdits=nil
    E.mapping = nil
    E.mappingStats = nil
    E.surfaceIndex = nil
    E.sourceRegionWeights = nil
    E.destinationRegionWeights = nil
    clearPreview()
    clearCarrierApproxPreview()
    clearExactEndpointPreview()
    clearReversePreview()
    clearTextureTransfer()
    clearReverseTextureTransfer()
end

local function subsetLabels(topology, meshDebug)
    local labels = {L('all_subsets')}
    local counts = {}
    for _, ref in ipairs(topology.refs or {}) do
        counts[ref.subset] = (counts[ref.subset] or 0) + 1
    end
    local total = meshDebug:getTotalSubset(1)
    for subset = 1, total do
        labels[#labels + 1] = string.format(L('subset_fmt'), subset, counts[subset] or 0)
    end
    return labels
end

local function skeletalAnimationNames(meshObject)
    local ok,count=dpCall(function() return meshObject:getTotalSkeletalAnimations() end)
    if not ok or type(count)~='number' or count<1 then return {} end
    local names,durations={},{}
    for index=1,count do
        local nameOk,name=dpCall(function() return meshObject:getSkeletalAnimationName(index) end)
        names[index]=nameOk and type(name)=='string' and name~='' and name or ('Clip '..index)
        local durationOk,duration=dpCall(function()
            return meshObject:getSkeletalAnimationDuration(index)
        end)
        durations[index]=durationOk and type(duration)=='number' and duration or 0
    end
    return names,durations
end

local function rebuildSkeletalAnimationPairs()
    E.pairedAnimationNames={}
    E.pairedSourceAnimationIndices={}
    E.pairedDestinationAnimationIndices={}
    E.pairedDestinationBySource={}
    local sourceNames=E.source and E.source.skeletalAnimations or {}
    local destinationNames=E.destination and E.destination.skeletalAnimations or {}
    for sourceIndex,sourceName in ipairs(sourceNames) do
        for destinationIndex,destinationName in ipairs(destinationNames) do
            if sourceName==destinationName then
                local pairIndex=#E.pairedAnimationNames+1
                E.pairedAnimationNames[pairIndex]=sourceName
                E.pairedSourceAnimationIndices[pairIndex]=sourceIndex
                E.pairedDestinationAnimationIndices[pairIndex]=destinationIndex
                E.pairedDestinationBySource[sourceIndex]=destinationIndex
                break
            end
        end
    end
end

local function setPairedAnimationFromSource(sourceIndex,resetTimes)
    E.runtimeTransitionDirty=true
    E.skeletalAnimationIndex=sourceIndex
    local source=E.source
    local sourceDuration=source and source.skeletalAnimationDurations and
        source.skeletalAnimationDurations[sourceIndex] or 0
    if resetTimes then E.sourceHandoffTime=sourceDuration*0.5 end
    local destinationIndex=E.pairedDestinationBySource[sourceIndex]
    if not destinationIndex then return false end
    E.destinationSkeletalAnimationIndex=destinationIndex
    local destination=E.destination
    local destinationDuration=destination and destination.skeletalAnimationDurations and
        destination.skeletalAnimationDurations[destinationIndex] or 0
    if resetTimes then E.destinationStartTime=destinationDuration*0.5 end
    return true
end

local function describeMesh(topology)
    if not topology then return L('not_loaded') end
    return string.format(L('mesh_info_fmt'), topology.vertexCount or #topology.vertices,
        #topology.triangles)
end

local function loadSide(side, selectedPath)
    local current = E[side]
    local path = selectedPath
    if path == nil then path = mbm.openFile(current and current.path or '', '*.msh') end
    if not path or path == '' then return false end
    local directory = path:match('^(.*)[/\\][^/\\]+$')
    if directory then mbm.addPath(directory) end

    local debugMesh = meshDebug:new()
    local debugOk, debugLoaded = dpCall(function() return debugMesh:load(path) end)
    if not debugOk or debugLoaded ~= true then
        debugMesh = nil
        E.status = L('load_failed')
        return false
    end
    local topologyOk, topology = dpCall(tTopology.inspect, debugMesh)
    if not topologyOk or not topology or not topology.bounds or #topology.triangles == 0 then
        debugMesh = nil
        E.status = L('mesh_invalid')
        return false
    end

    local loadOk, runtimeMesh, loaded = createRuntimeMeshWithMorphLighting(path)
    if not loadOk or loaded == false then
        releaseRuntimeMesh(runtimeMesh)
        debugMesh = nil
        E.status = L('load_failed')
        return false
    end
    dpCall(function() runtimeMesh:stopSkeletalAnimation() end)
    runtimeMesh.alwaysRender = true
    runtimeMesh.visible = false

    if E.poseComparison.active then setPoseComparisonLayout(false) end
    if E[side] then
        releaseRuntimeMesh(E[side].mesh)
        E[side] = nil
    end
    if E.distancePreview.side==side then clearDistancePreview() end
    E.distancePreview.picking=false
    local skeletalAnimations,skeletalAnimationDurations=skeletalAnimationNames(runtimeMesh)
    E[side] = {
        path = path,
        debug = debugMesh,
        mesh = runtimeMesh,
        topology = topology,
        subsets = subsetLabels(topology, debugMesh),
        skeletalAnimations = skeletalAnimations,
        skeletalAnimationDurations = skeletalAnimationDurations
    }
    if selectedPath==nil then
        E[side..'TexturePath']=''
        E.projectPath=nil
        E.sourceCarrierPath=''
        E.destinationCarrierPath=''
        E.sourceCarrierExported=false
        E.destinationCarrierExported=false
        E.runtimeTransitionExported=false
        E.runtimeTransitionDirty=true
        E.runtimeTransitionOutputPath=nil
        E.runtimeTransitionDestinationOutputPath=nil
        tVolumeGizmo.endDrag(E.volumeGizmo)
        E.volumePairs={}
        E.volumePairLabels={}
        E.activeVolumePair=1
        E.volumeConstraintsEnabled=true
        E.guidePairs={}
        E.guidePairLabels={}
        E.activeGuidePair=1
        E.guideArrowDrag=nil
        E.volumeGizmo.mode='move'
        E.volumeOverlayDirty=true
        refreshVolumeOverlay()
    end
    E.animationSampleStates={}
    if side == 'source' then
        E.sourceSubset = 1
        E.skeletalAnimationIndex=1
        E.sourceHandoffTime=(skeletalAnimationDurations[1] or 0)*0.5
    else
        E.destinationSubset = 1
        E.destinationSkeletalAnimationIndex=1
        E.destinationStartTime=(skeletalAnimationDurations[1] or 0)*0.5
    end
    rebuildSkeletalAnimationPairs()
    if #E.pairedAnimationNames==0 then E.timelineAnimateClips=false end
    if E.source then
        local paired=setPairedAnimationFromSource(E.skeletalAnimationIndex,true)
        if not paired and #E.pairedSourceAnimationIndices>0 then
            setPairedAnimationFromSource(E.pairedSourceAnimationIndices[1],true)
        end
    end
    E.regionEditing=false
    tRegionEditor.reset(E.regions,side)
    clearCorrespondence()
    tRegionEditor.refreshOverlay(E.regions,{
        source=E.source and E.source.topology,
        destination=E.destination and E.destination.topology
    })
    if side == 'source' or not E.source then
        local bounds = topology.bounds
        E.camera.fx = (bounds.minX + bounds.maxX) * 0.5
        E.camera.fy = (bounds.minY + bounds.maxY) * 0.5
        E.camera.fz = (bounds.minZ + bounds.maxZ) * 0.5
        local dx, dy, dz = bounds.maxX - bounds.minX, bounds.maxY - bounds.minY, bounds.maxZ - bounds.minZ
        E.camera.distance = math.max(1, math.sqrt(dx * dx + dy * dy + dz * dz) * 2)
        applyCamera()
    end
    if E.workspace==E.workspaces.source then setView(1)
    elseif E.workspace==E.workspaces.destination then setView(2)
    else setView(1) end
    if E.workspace==E.workspaces.source and side=='source' then
        applyWorkspaceAnimationSamples('source')
    elseif E.workspace==E.workspaces.destination and side=='destination' then
        applyWorkspaceAnimationSamples('destination')
    end
    local comparisonUnavailable=false
    if E.workspace==E.workspaces.compare then
        if E.source and E.destination and #E.pairedAnimationNames>0 then
            E.useAnimationPose=true
            setPoseComparisonLayout(true,true)
            applyWorkspaceAnimationSamples()
            setView(8)
        else
            E.workspace=E.source and E.workspaces.source or E.workspaces.destination
            setView(E.workspace==E.workspaces.source and 1 or 2)
            comparisonUnavailable=true
        end
    end
    E.status = string.format(L(side .. '_loaded_fmt'), path)
    if comparisonUnavailable then E.status=L('pose_comparison_requirements') end
    return true
end

local function allowedDestinationVertices(topology, selectedSubset)
    local allowed = {}
    for index, ref in ipairs(topology.refs or {}) do
        if selectedSubset == 1 or ref.subset == selectedSubset - 1 then
            allowed[index] = true
        end
    end
    return allowed
end

local function startMapping(preserveRuntimeTransition)
    if not E.source or not E.destination then return end
    clearCorrespondence(preserveRuntimeTransition)
    local sourceRegionWeights,destinationRegionWeights
    if E.useRegions then
        local sourceStatus,destinationStatus
        sourceRegionWeights,sourceStatus=tRegionEditor.copyWeights(
            E.regions.source,E.source.topology,E.sourceSubset)
        destinationRegionWeights,destinationStatus=tRegionEditor.copyWeights(
            E.regions.destination,E.destination.topology,E.destinationSubset)
        if not sourceRegionWeights or not destinationRegionWeights then
            E.status=string.format(L('regions_required_fmt'),
                L('region_status_'..(sourceStatus or 'invalid_region')),
                L('region_status_'..(destinationStatus or 'invalid_region')))
            return
        end
    end
    local targetSubset = E.destinationSubset
    local targetAllowed = allowedDestinationVertices(E.destination.topology, targetSubset)
    if destinationRegionWeights then
        for vertexIndex in pairs(targetAllowed) do
            targetAllowed[vertexIndex]=destinationRegionWeights[vertexIndex]~=nil
        end
    end
    local function includeTriangle(triangle)
        return targetAllowed[triangle.indices[1]] and targetAllowed[triangle.indices[2]] and
            targetAllowed[triangle.indices[3]]
    end
    local surfaceIndex, indexError = tCorrespondence.buildSurfaceIndex(
        E.destination.topology, 12, includeTriangle)
    if not surfaceIndex then
        if destinationRegionWeights and indexError=='surface-has-no-valid-triangles' then
            E.status=string.format(L('region_surface_empty'),L('region_destination'))
        else
            E.status = L('surface_index_failed') .. ': ' .. tostring(indexError)
        end
        return
    end
    local volumeSurfaceIndices,volumePointFilters={},{}
    if E.volumeConstraintsEnabled and #E.volumePairs>0 then
        local volumeOk,indices,filters=dpCall(tVolumes.buildTargetIndexes,
            E.destination.topology,E.volumePairs,'destination',includeTriangle,
            tCorrespondence.buildSurfaceIndex,surfaceIndex)
        if not volumeOk then
            E.status=L('mapping_failed')..': '..tostring(indices)
            return
        end
        volumeSurfaceIndices,volumePointFilters=indices,filters
    end
    local sourceSubset = E.sourceSubset
    local function includeSourceVertex(vertexIndex)
        if sourceRegionWeights and not sourceRegionWeights[vertexIndex] then return false end
        if sourceSubset == 1 then return true end
        local ref = E.source.topology.refs[vertexIndex]
        return ref and ref.subset == sourceSubset - 1
    end
    local options = {
        includeSourceVertex = includeSourceVertex,
        maxDistance = E.limitDistance and E.maxDistance or math.huge
    }
    if E.volumeConstraintsEnabled and #E.volumePairs>0 then
        options.resolveTarget=function(_,point)
            return tVolumes.resolveTarget(E.volumePairs,'source',surfaceIndex,
                volumeSurfaceIndices,volumePointFilters,point)
        end
    end
    if tGuides.hasEnabled(E.guidePairs,'source') then
        options.applyGuide=function(_,point,match)
            return tGuides.offset(E.guidePairs,'source',point,match.distance)
        end
    end
    local job, jobError = tCorrespondence.newMappingJob(E.source.topology, surfaceIndex, options)
    if not job then
        E.status = L('mapping_failed') .. ': ' .. tostring(jobError)
        return
    end
    E.surfaceIndex = surfaceIndex
    E.mappingVolumeSurfaceIndices=volumeSurfaceIndices
    E.mappingVolumePointFilters=volumePointFilters
    E.mappingJob = job
    E.sourceRegionWeights = sourceRegionWeights
    E.destinationRegionWeights = destinationRegionWeights
    E.status = L('mapping_started')
end

local function updateMapping()
    if not E.mappingJob then return end
    local done, progress, stats, message = tCorrespondence.stepMapping(E.mappingJob, 192)
    if message == 'cancelled' then
        E.mappingJob = nil
        E.surfaceIndex = nil
        E.status = L('mapping_cancelled')
        return
    end
    if done then
        E.mapping = E.mappingJob.mapping
        E.mappingStats = stats
        E.mappingJob = nil
        clearPreview()
        E.actionDirty.sourceMapping=false
        E.actionDirty.sourceCarrierPreview=true
        if E.bakeAtlasesOnSave and not E.textureTransferPreviewInfo then
            E.actionDirty.sourceAtlas=true
        end
        E.status = string.format(L('mapping_done_fmt'), stats.matched, stats.eligible, stats.unmatched)
    else
        E.status = string.format(L('mapping_progress_fmt'), math.floor(progress * 100),
            stats.matched, stats.eligible)
    end
end

local function startReverseMapping()
    if not E.source or not E.destination then return end
    E.actionDirty.destinationMapping=true
    E.actionDirty.destinationCarrierPreview=E.actionDirty.destinationCarrierPreview or
        E.reverseMapping~=nil or E.reversePreviewMesh~=nil
    if E.destinationCarrierExported then E.actionDirty.destinationCarrierExport=true end
    if E.reverseTextureTransferPreviewInfo or E.reverseTextureTransferSavedPath or
            E.bakeAtlasesOnSave then
        E.actionDirty.destinationAtlas=true
    end
    if E.reverseMappingJob and not E.reverseMappingJob.done then
        tCorrespondence.cancelMapping(E.reverseMappingJob)
    end
    E.reverseMappingJob=nil
    E.reverseMapping=nil
    E.reverseMappingStats=nil
    E.reverseSurfaceIndex=nil
    E.reverseMappingVolumeSurfaceIndices=nil
    E.reverseMappingVolumePointFilters=nil
    clearReversePreview()
    clearReverseTextureTransfer()

    local sourceRegionWeights,destinationRegionWeights
    if E.useRegions then
        local sourceStatus,destinationStatus
        sourceRegionWeights,sourceStatus=tRegionEditor.copyWeights(
            E.regions.source,E.source.topology,E.sourceSubset)
        destinationRegionWeights,destinationStatus=tRegionEditor.copyWeights(
            E.regions.destination,E.destination.topology,E.destinationSubset)
        if not sourceRegionWeights or not destinationRegionWeights then
            E.status=string.format(L('regions_required_fmt'),
                L('region_status_'..(sourceStatus or 'invalid_region')),
                L('region_status_'..(destinationStatus or 'invalid_region')))
            return
        end
    end

    local targetAllowed=allowedDestinationVertices(E.source.topology,E.sourceSubset)
    if sourceRegionWeights then
        for vertexIndex in pairs(targetAllowed) do
            targetAllowed[vertexIndex]=sourceRegionWeights[vertexIndex]~=nil
        end
    end
    local function includeTriangle(triangle)
        return targetAllowed[triangle.indices[1]] and targetAllowed[triangle.indices[2]] and
            targetAllowed[triangle.indices[3]]
    end
    local surfaceIndex,indexError=tCorrespondence.buildSurfaceIndex(
        E.source.topology,12,includeTriangle)
    if not surfaceIndex then
        if sourceRegionWeights and indexError=='surface-has-no-valid-triangles' then
            E.status=string.format(L('region_surface_empty'),L('region_source'))
        else
            E.status=L('reverse_surface_index_failed')..': '..tostring(indexError)
        end
        return
    end
    local volumeSurfaceIndices,volumePointFilters={},{}
    if E.volumeConstraintsEnabled and #E.volumePairs>0 then
        local volumeOk,indices,filters=dpCall(tVolumes.buildTargetIndexes,
            E.source.topology,E.volumePairs,'source',includeTriangle,
            tCorrespondence.buildSurfaceIndex,surfaceIndex)
        if not volumeOk then
            E.status=L('reverse_mapping_failed')..': '..tostring(indices)
            return
        end
        volumeSurfaceIndices,volumePointFilters=indices,filters
    end

    local carrierSubset=E.destinationSubset
    local function includeDestinationVertex(vertexIndex)
        if destinationRegionWeights and not destinationRegionWeights[vertexIndex] then return false end
        if carrierSubset==1 then return true end
        local ref=E.destination.topology.refs[vertexIndex]
        return ref and ref.subset==carrierSubset-1
    end
    local options={
        includeSourceVertex=includeDestinationVertex,
        maxDistance=E.limitDistance and E.maxDistance or math.huge
    }
    if E.volumeConstraintsEnabled and #E.volumePairs>0 then
        options.resolveTarget=function(_,point)
            return tVolumes.resolveTarget(E.volumePairs,'destination',surfaceIndex,
                volumeSurfaceIndices,volumePointFilters,point)
        end
    end
    if tGuides.hasEnabled(E.guidePairs,'destination') then
        options.applyGuide=function(_,point,match)
            return tGuides.offset(E.guidePairs,'destination',point,match.distance)
        end
    end
    local job,jobError=tCorrespondence.newMappingJob(E.destination.topology,surfaceIndex,options)
    if not job then
        E.status=L('reverse_mapping_failed')..': '..tostring(jobError)
        return
    end
    E.reverseSurfaceIndex=surfaceIndex
    E.reverseMappingVolumeSurfaceIndices=volumeSurfaceIndices
    E.reverseMappingVolumePointFilters=volumePointFilters
    E.reverseMappingJob=job
    E.sourceRegionWeights=sourceRegionWeights
    E.destinationRegionWeights=destinationRegionWeights
    E.status=L('reverse_mapping_started')
end

local function updateReverseMapping()
    local job=E.reverseMappingJob
    if not job then return end
    local done,progress,stats,message=tCorrespondence.stepMapping(job,192)
    if message=='cancelled' then
        E.reverseMappingJob=nil
        E.reverseSurfaceIndex=nil
        E.status=L('reverse_mapping_cancelled')
        return
    end
    if done then
        E.reverseMapping=job.mapping
        E.reverseMappingStats=stats
        E.reverseMappingJob=nil
        clearReversePreview()
        E.actionDirty.destinationMapping=false
        E.actionDirty.destinationCarrierPreview=true
        if E.bakeAtlasesOnSave and not E.reverseTextureTransferPreviewInfo then
            E.actionDirty.destinationAtlas=true
        end
        E.status=string.format(L('reverse_mapping_done_fmt'),
            stats.matched,stats.eligible,stats.unmatched)
    else
        E.status=string.format(L('reverse_mapping_progress_fmt'),math.floor(progress*100),
            stats.matched,stats.eligible)
    end
end

local function buildMappedGeometry()
    if not E.source or not E.mapping then return nil, L('mapping_required') end
    if not E.mappingStats or E.mappingStats.matched == 0 then return nil, L('mapping_empty') end
    local frameOk,frameCount=dpCall(function() return E.source.debug:getTotalFrame() end)
    if not frameOk or frameCount~=1 then return nil,L('single_frame_required') end
    local deltas = tCorrespondence.buildDenseDeltas(E.source.topology, E.mapping,
        E.useRegions and E.sourceRegionWeights or nil)
    if not deltas then return nil, L('bake_failed') end
    local positions = {}
    for index, point in ipairs(E.source.topology.vertices) do
        local delta = deltas[index]
        positions[index] = {x = point.x + delta.x, y = point.y + delta.y, z = point.z + delta.z}
    end
    local original=E.source.debug
    local baseNormals = tSurfaceNormals.readBaseNormals(original, E.source.topology)
    local normalDeltas = baseNormals and tSurfaceNormals.recomputeDeltas(
        E.source.topology, positions, baseNormals) or nil
    return {deltas=deltas,positions=positions,baseNormals=baseNormals,
        normalDeltas=normalDeltas}
end

local function buildReverseMappedGeometry()
    if not E.destination or not E.reverseMapping then
        return nil,L('reverse_mapping_required')
    end
    if not E.reverseMappingStats or E.reverseMappingStats.matched==0 then
        return nil,L('mapping_empty')
    end
    local frameOk,frameCount=dpCall(function() return E.destination.debug:getTotalFrame() end)
    if not frameOk or frameCount~=1 then return nil,L('single_frame_required') end
    local deltas=tCorrespondence.buildDenseDeltas(E.destination.topology,E.reverseMapping,
        E.useRegions and E.destinationRegionWeights or nil)
    if not deltas then return nil,L('bake_failed') end
    local positions={}
    for index,point in ipairs(E.destination.topology.vertices) do
        local delta=deltas[index]
        positions[index]={x=point.x+delta.x,y=point.y+delta.y,z=point.z+delta.z}
    end
    local original=E.destination.debug
    local baseNormals=tSurfaceNormals.readBaseNormals(original,E.destination.topology)
    local normalDeltas=baseNormals and tSurfaceNormals.recomputeDeltas(
        E.destination.topology,positions,baseNormals) or nil
    return {deltas=deltas,positions=positions,baseNormals=baseNormals,
        normalDeltas=normalDeltas}
end

local function pairedTargetName(meshDebug, field)
    local ok, info = dpCall(function() return meshDebug:getMorphTransitionInfo() end)
    if ok and type(info) == 'table' and info.pairedMeshMode == true then
        return info[field]
    end
end

local function clearPairedTarget(candidate, targetName)
    if type(targetName) == 'string' and targetName ~= '' then
        local count = candidate:getTotalMorphTargets()
        for index = 1, count do
            if candidate:getMorphTargetName(index) == targetName then
                local removeOk, removed = dpCall(function()
                    return candidate:removeMorphTarget(index)
                end)
                if not removeOk or removed ~= true then return false end
                break
            end
        end
    end
    local clearOk = dpCall(function() candidate:clearMorphTransitionInfo() end)
    return clearOk == true
end

local function buildReverseCandidate()
    local name=E.reverseTargetName:match('^%s*(.-)%s*$')
    if name=='' then return nil,L('reverse_target_name_required') end
    local original=E.destination and E.destination.debug
    if not original then return nil,L('reverse_mapping_required') end
    local previousPairTarget=pairedTargetName(original,'reverseTargetName')
    local existingCount=original:getTotalMorphTargets()
    for index=1,existingCount do
        if original:getMorphTargetName(index)==name and name~=previousPairTarget then
            return nil,L('target_name_exists')
        end
    end
    local data,errorMessage=buildReverseMappedGeometry()
    if not data then return nil,errorMessage end
    local candidate=meshDebug:new()
    local loadedOk,loaded=dpCall(function() return candidate:load(E.destination.path) end)
    if not loadedOk or loaded~=true then
        candidate=nil
        return nil,L('reverse_carrier_clone_failed')
    end
    if not clearPairedTarget(candidate,previousPairTarget) then
        candidate=nil
        return nil,L('reverse_carrier_clone_failed')
    end
    local targetOk,targetIndex=dpCall(function()
        return candidate:addMorphTarget(name,'Manual',0,data.deltas,data.normalDeltas)
    end)
    if not targetOk or type(targetIndex)~='number' then
        candidate=nil
        return nil,L('reverse_carrier_bake_failed')
    end
    return candidate,nil,name
end

local function buildCandidate()
    local name = E.targetName:match('^%s*(.-)%s*$')
    if name == '' then return nil, L('target_name_required') end
    local original = E.source and E.source.debug
    if not original then return nil,L('mapping_required') end
    local previousPairTarget=pairedTargetName(original,'forwardTargetName')
    local existingCount = original:getTotalMorphTargets()
    for index = 1, existingCount do
        if original:getMorphTargetName(index) == name and name~=previousPairTarget then
            return nil, L('target_name_exists')
        end
    end
    local data,errorMessage=buildMappedGeometry()
    if not data then return nil,errorMessage end

    local candidate = meshDebug:new()
    local loadedOk, loaded = dpCall(function() return candidate:load(E.source.path) end)
    if not loadedOk or loaded ~= true then
        candidate = nil
        return nil, L('source_clone_failed')
    end
    if not clearPairedTarget(candidate,previousPairTarget) then
        candidate=nil
        return nil,L('source_clone_failed')
    end
    local targetOk, targetIndex = dpCall(function()
        return candidate:addMorphTarget(name, 'Manual', 0, data.deltas, data.normalDeltas)
    end)
    if not targetOk or type(targetIndex) ~= 'number' then
        candidate = nil
        return nil, L('bake_failed')
    end
    return candidate, nil, name
end

local function buildCarrierApproxCandidate()
    local data,errorMessage=buildMappedGeometry()
    if not data then return nil,errorMessage end
    local candidate=meshDebug:new()
    local loadedOk,loaded=dpCall(function() return candidate:load(E.source.path) end)
    if not loadedOk or loaded~=true then
        candidate=nil
        return nil,L('source_clone_failed')
    end

    local subsetOk,subsetCount=dpCall(function() return candidate:getTotalSubset(1) end)
    if not subsetOk or type(subsetCount)~='number' or subsetCount<1 then
        candidate=nil
        return nil,L('carrier_approx_bake_failed')
    end
    local verticesBySubset={}
    for subset=1,subsetCount do
        local countOk,count=dpCall(function() return candidate:getTotalVertex(1,subset) end)
        if not countOk or type(count)~='number' or count<1 then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
        local verticesOk,vertices=dpCall(function()
            return candidate:getVertex(1,subset,1,count)
        end)
        if not verticesOk or type(vertices)~='table' then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
        if count==1 then vertices={vertices} end
        verticesBySubset[subset]=vertices
    end

    local assigned={}
    for index,ref in ipairs(E.source.topology.refs) do
        local subsetVertices=verticesBySubset[ref.subset]
        local vertex=subsetVertices and subsetVertices[ref.vertex]
        local position=data.positions[index]
        if not vertex or not position then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
        vertex.x,vertex.y,vertex.z=position.x,position.y,position.z
        local baseNormal=data.baseNormals and data.baseNormals[index]
        local normalDelta=data.normalDeltas and data.normalDeltas[index]
        if baseNormal and normalDelta then
            vertex.nx=baseNormal.x+normalDelta.x
            vertex.ny=baseNormal.y+normalDelta.y
            vertex.nz=baseNormal.z+normalDelta.z
        end
        assigned[index]=true
    end
    for index=1,#data.positions do
        if not assigned[index] then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
    end
    for subset=1,subsetCount do
        local setOk=dpCall(function()
            candidate:setVertex(1,subset,1,verticesBySubset[subset])
        end)
        if not setOk then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
    end

    local clipsOk,clipCount=dpCall(function() return candidate:getTotalMorphClips() end)
    if not clipsOk or type(clipCount)~='number' then
        candidate=nil
        return nil,L('carrier_approx_bake_failed')
    end
    for index=clipCount,1,-1 do
        local removeOk,removed=dpCall(function() return candidate:removeMorphClip(index) end)
        if not removeOk or removed~=true then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
    end
    local targetsOk,targetCount=dpCall(function() return candidate:getTotalMorphTargets() end)
    if not targetsOk or type(targetCount)~='number' then
        candidate=nil
        return nil,L('carrier_approx_bake_failed')
    end
    for index=targetCount,1,-1 do
        local removeOk,removed=dpCall(function() return candidate:removeMorphTarget(index) end)
        if not removeOk or removed~=true then
            candidate=nil
            return nil,L('carrier_approx_bake_failed')
        end
    end
    return candidate
end

local function startWeightTransfer()
    if not E.source or not E.destination then return end
    if E.weightTransferJob and not E.weightTransferJob.done then
        tCorrespondence.cancelMapping(E.weightTransferJob)
    end
    clearExactEndpointPreview()
    E.weightTransferJob=nil
    E.weightTransferMap=nil
    E.weightTransferStats=nil
    E.weightTransferEdits=nil
    local sourceWeights,weightError=tWeightTransfer.readSourceWeights(E.source.debug,E.source.topology)
    if not sourceWeights then
        E.weightTransferSourceWeights=nil
        E.status=L('weight_transfer_start_failed')..': '..tostring(weightError)
        return
    end
    local surfaceIndex,indexError=tCorrespondence.buildSurfaceIndex(E.source.topology,12)
    if not surfaceIndex then
        E.weightTransferSourceWeights=nil
        E.status=L('weight_transfer_start_failed')..': '..tostring(indexError)
        return
    end
    local job,jobError=tCorrespondence.newMappingJob(E.destination.topology,surfaceIndex,{
        maxDistance=E.limitDistance and E.maxDistance or math.huge
    })
    if not job then
        E.weightTransferSourceWeights=nil
        E.status=L('weight_transfer_start_failed')..': '..tostring(jobError)
        return
    end
    E.weightTransferSourceWeights=sourceWeights
    E.weightTransferJob=job
    E.status=L('weight_transfer_started')
end

local function updateWeightTransfer()
    local job=E.weightTransferJob
    if not job then return end
    local done,progress,stats,message=tCorrespondence.stepMapping(job,160)
    if message=='cancelled' then
        E.weightTransferJob=nil
        E.weightTransferSourceWeights=nil
        E.status=L('weight_transfer_cancelled')
        return
    end
    if not done then
        E.status=string.format(L('weight_transfer_progress_fmt'),math.floor(progress*100),
            stats.matched,stats.eligible)
        return
    end
    E.weightTransferJob=nil
    E.weightTransferMap=job.mapping
    E.weightTransferStats=stats
    local edits,editStats,errorMessage=tWeightTransfer.buildDestinationEdits(
        E.destination.topology,E.weightTransferMap,E.weightTransferSourceWeights)
    E.weightTransferSourceWeights=nil
    if not edits then
        E.weightTransferEdits=nil
        E.status=L('weight_transfer_failed')..': '..tostring(errorMessage)
        return
    end
    E.weightTransferStats.mapped=editStats.mapped
    E.weightTransferStats.total=editStats.total
    E.weightTransferStats.unmatched=editStats.unmatched
    E.weightTransferEdits=E.weightTransferStats.unmatched==0 and edits or nil
    if E.weightTransferEdits then
        E.status=string.format(L('weight_transfer_done_fmt'),editStats.mapped,editStats.total,
            stats.meanDistance,stats.p95Distance)
    else
        E.status=string.format(L('weight_transfer_incomplete_fmt'),editStats.mapped,
            editStats.total,E.weightTransferStats.unmatched)
    end
end

E.resolveMeshTexturePath = function(side, sideName, promptForMissing)
    local texturePath=side and side.topology and side.topology.sourceTexture
    if type(texturePath)~='string' or texturePath=='' or texturePath:sub(1,1)=='#' then
        return nil
    end
    local overrideField=sideName..'TexturePath'
    local resolved
    local override=E[overrideField]
    if type(override)=='string' and override~='' then
        resolved=tAssetPaths.resolve(override,E.projectPath or side.path)
    end
    if not resolved or not tAssetPaths.exists(resolved) then
        resolved=tAssetPaths.resolve(texturePath,side.path)
    end
    if not tAssetPaths.exists(resolved) then
        local enginePath=mbm.getFullPath(texturePath)
        if type(enginePath)=='string' and enginePath~='' then
            enginePath=tAssetPaths.normalize(enginePath)
            if tAssetPaths.exists(enginePath) then resolved=enginePath end
        end
    end
    if tAssetPaths.exists(resolved) then
        local directory=tAssetPaths.directory(resolved)
        if directory~='' and directory~='.' then mbm.addPath(directory) end
        return resolved
    end
    if not promptForMissing then return nil,L('texture_transfer_texture_missing')..': '..resolved end
    local dialogPath=resolved
    if not tAssetPaths.exists(tAssetPaths.directory(resolved)) then dialogPath=side.path end
    local selected=mbm.openFile(dialogPath,'*.png','*.jpg','*.jpeg','*.bmp','*.tga')
    if not selected or selected=='' then
        return nil,L('texture_transfer_texture_missing')..': '..resolved
    end
    selected=tAssetPaths.normalize(mbm.getFullPath(selected) or selected)
    if not tAssetPaths.exists(selected) then
        return nil,L('texture_transfer_texture_missing')..': '..selected
    end
    E[overrideField]=selected
    local directory=tAssetPaths.directory(selected)
    if directory~='' and directory~='.' then mbm.addPath(directory) end
    return selected
end

E.runtimeTextureSearchPaths = function()
    local paths,seen={},{}
    for _,entry in ipairs({{'source',E.source},{'destination',E.destination}}) do
        local sideName,side=entry[1],entry[2]
        local texturePath=side and side.topology and side.topology.sourceTexture
        if type(texturePath)=='string' and texturePath~='' and texturePath:sub(1,1)~='#' then
            local resolved,resolveError=E.resolveMeshTexturePath(side,sideName,true)
            if not resolved then return nil,resolveError end
            local directory=tAssetPaths.directory(resolved)
            local key=directory
            if mbm.is('windows') or mbm.is('macos') then key=key:lower() end
            if not seen[key] then
                seen[key]=true
                paths[#paths+1]=directory
            end
        end
    end
    return paths
end

local function loadTextureTransferImage(side,sideName)
    local texturePath=side and side.topology and side.topology.sourceTexture
    if type(texturePath)~='string' or texturePath=='' or texturePath:sub(1,1)=='#' then
        return nil,nil,L('texture_transfer_texture_required')
    end
    local resolved,resolveError=E.resolveMeshTexturePath(side,sideName,true)
    if not resolved then return nil,nil,resolveError or L('texture_transfer_texture_missing') end
    local infoOk,info=dpCall(function() return meshDebug:getInfo(side.path) end)
    if not infoOk or type(info)~='table' or info.hasTexture~=true then
        return nil,nil,L('texture_transfer_uv_required')
    end
    local readOk,bytes,width,height,readError=dpCall(function()
        return mbm.readImagePixels(resolved,'rgba')
    end)
    if not readOk or type(bytes)~='string' then
        return nil,nil,L('texture_transfer_read_failed')..': '..tostring(width or readError or bytes)
    end
    if type(width)~='number' or type(height)~='number' or width<1 or height<1 or
            width>tTextureTransfer.MAX_IMAGE_DIMENSION or
            height>tTextureTransfer.MAX_IMAGE_DIMENSION or
            width*height>tTextureTransfer.MAX_IMAGE_PIXELS then
        return nil,nil,L('texture_transfer_size_limit')
    end
    return {bytes=bytes,width=width,height=height},resolved
end

local function startTextureTransfer(savedOutputPath)
    if E.sourceAtlasExported or E.textureTransferSavedPath then
        E.actionDirty.sourceAtlasExport=true
    end
    E.actionDirty.sourceAtlas=true
    clearTextureTransfer()
    if not E.source or not E.destination or not E.mapping then
        E.status=L('texture_transfer_mapping_required')
        return
    end
    local sourceImage,sourcePath,sourceError=loadTextureTransferImage(E.source,'source')
    if not sourceImage then
        E.status=sourceError or L('texture_transfer_read_failed')
        return
    end
    local destinationImage,destinationPath,destinationError=loadTextureTransferImage(
        E.destination,'destination')
    if not destinationImage then
        E.status=destinationError or L('texture_transfer_read_failed')
        return
    end
    if savedOutputPath then
        local output=tAssetPaths.normalize(savedOutputPath)
        local source=tAssetPaths.normalize(sourcePath)
        local destination=tAssetPaths.normalize(destinationPath)
        if mbm.is('windows') or mbm.is('macos') then
            output,source,destination=output:lower(),source:lower(),destination:lower()
        end
        if output==source or output==destination then
            E.status=L('texture_transfer_output_input_same')
            return
        end
    end
    local createOk,job,jobError=dpCall(tTextureTransfer.newJob,E.source.topology,
        E.destination.topology,E.surfaceIndex,E.mapping,
        E.useRegions and E.sourceRegionWeights or nil,
        E.sourceSubset,sourceImage,destinationImage,
        E.mappingVolumeSurfaceIndices,E.mappingVolumePointFilters)
    if not createOk then
        E.status=L('texture_transfer_start_failed')
        return
    end
    if not job then
        E.status=L('texture_transfer_start_failed')..': '..tostring(jobError)
        return
    end
    E.textureTransferJob=job
    E.textureTransferPendingSavePath=savedOutputPath
    E.textureTransferSourcePath=sourcePath
    E.textureTransferDestinationPath=destinationPath
    E.status=L('texture_transfer_started')
end

local function updateTextureTransfer()
    local job=E.textureTransferJob
    if not job then return end
    local rowBudget=math.max(1,math.floor(4096/job.width))
    local callOk,done,progress,stats,errorCode=dpCall(tTextureTransfer.step,job,rowBudget)
    if not callOk then
        E.textureTransferJob=nil
        E.textureTransferPendingSavePath=nil
        E.status=L('texture_transfer_failed')
        return
    end
    if errorCode then
        E.textureTransferJob=nil
        E.textureTransferPendingSavePath=nil
        E.status=L('texture_transfer_failed')..': '..tostring(errorCode)
        return
    end
    if not done then
        E.status=string.format(L('texture_transfer_progress_fmt'),math.floor(progress*100),
            stats.coveredPixels)
        return
    end
    local outputOk,bytes,outputError=dpCall(tTextureTransfer.output,job)
    E.textureTransferJob=nil
    if not outputOk or type(bytes)~='string' then
        E.status=L('texture_transfer_failed')..': '..tostring(outputError or bytes)
        return
    end
    local tempPath=tUtil.getTemporaryFilePath('_mesh_morph_transition_texture_target.png')
    local saveOk,saved,saveError=dpCall(mbm.writeImagePixels,tempPath,bytes,job.width,job.height)
    if not saveOk or saved~=true then
        os.remove(tempPath)
        E.status=L('texture_transfer_write_failed')..': '..tostring(saveError or saved)
        return
    end
    local loadOk,textureInfo=dpCall(mbm.loadTexture,tempPath)
    if not loadOk or not textureInfo then
        os.remove(tempPath)
        E.status=L('texture_transfer_preview_failed')
        return
    end
    local isLoadedOk,isLoaded=dpCall(function() return textureInfo:isLoaded() end)
    if not isLoadedOk or not isLoaded then
        local reloadOk,reloaded=dpCall(function() return textureInfo:reload(tempPath) end)
        if not reloadOk or not reloaded then
            dpCall(function() textureInfo:release() end)
            os.remove(tempPath)
            E.status=L('texture_transfer_preview_failed')
            return
        end
    end
    E.textureTransferBytes=bytes
    E.textureTransferPreviewInfo=textureInfo
    E.textureTransferPreviewPath=tempPath
    E.textureTransferStats=stats
    E.textureTransferWidth=job.width
    E.textureTransferHeight=job.height
    E.actionDirty.sourceAtlas=false
    local persistentError
    local pendingSavePath=E.textureTransferPendingSavePath
    E.textureTransferPendingSavePath=nil
    if pendingSavePath then
        local persistentOk,persistentSaved,persistentSaveError=dpCall(mbm.writeImagePixels,
            pendingSavePath,bytes,job.width,job.height)
        if not persistentOk or persistentSaved~=true then
            persistentError=L('texture_transfer_write_failed')..': '..
                tostring(persistentSaveError or persistentSaved)
        else
            E.textureTransferSavedPath=pendingSavePath
            E.runtimeTransitionDirty=true
            E.sourceAtlasExported=true
            E.actionDirty.sourceAtlasExport=false
            if E.projectActions and E.projectActions.persist and
                    E.projectActions.persist()==false then persistentError=E.status end
        end
    end
    E.status=persistentError or string.format(L('texture_transfer_done_fmt'),stats.triangles,
        stats.skippedTriangles,stats.coveredPixels)
    if E.previewMesh and E.previewTargetName then
        local attachOk,attached=dpCall(function()
            return E.previewMesh:setMorphTextureBlend(E.previewTargetName,tempPath)
        end)
        if not attachOk or attached~=true then E.status=L('preview_texture_blend_failed') end
    end
end

local function exportTextureTransfer()
    if type(E.textureTransferBytes)~='string' then return end
    local outputPath=mbm.saveFile('mesh_morph_transition_texture_target','png')
    if not outputPath or outputPath=='' then return end
    local outputFull=tAssetPaths.normalize(mbm.getFullPath(outputPath) or outputPath)
    local sourceFull=tAssetPaths.normalize(mbm.getFullPath(E.textureTransferSourcePath) or
        E.textureTransferSourcePath or '')
    local destinationFull=tAssetPaths.normalize(mbm.getFullPath(E.textureTransferDestinationPath) or
        E.textureTransferDestinationPath or '')
    if mbm.is('windows') or mbm.is('macos') then
        outputFull,sourceFull,destinationFull=outputFull:lower(),sourceFull:lower(),destinationFull:lower()
    end
    if outputFull==sourceFull or outputFull==destinationFull then
        E.status=L('texture_transfer_output_input_same')
        return
    end
    local saveOk,saved,saveError=dpCall(mbm.writeImagePixels,outputPath,E.textureTransferBytes,
        E.textureTransferWidth,E.textureTransferHeight)
    if not saveOk or saved~=true then
        E.status=L('texture_transfer_write_failed')..': '..tostring(saveError or saved)
        return
    end
    E.textureTransferSavedPath=outputFull
    E.runtimeTransitionDirty=true
    E.sourceAtlasExported=true
    E.actionDirty.sourceAtlasExport=false
    E.status=string.format(L('texture_transfer_export_done_fmt'),outputPath)
end

local function startReverseTextureTransfer(savedOutputPath)
    if E.destinationAtlasExported or E.reverseTextureTransferSavedPath then
        E.actionDirty.destinationAtlasExport=true
    end
    E.actionDirty.destinationAtlas=true
    clearReverseTextureTransfer()
    if not E.source or not E.destination or not E.reverseMapping or not E.reverseSurfaceIndex then
        E.status=L('reverse_texture_transfer_mapping_required')
        return
    end
    local carrierImage,carrierPath,carrierError=loadTextureTransferImage(
        E.destination,'destination')
    if not carrierImage then
        E.status=carrierError or L('texture_transfer_read_failed')
        return
    end
    local targetImage,targetPath,targetError=loadTextureTransferImage(E.source,'source')
    if not targetImage then
        E.status=targetError or L('texture_transfer_read_failed')
        return
    end
    if savedOutputPath then
        local output=tAssetPaths.normalize(savedOutputPath)
        local carrier=tAssetPaths.normalize(carrierPath)
        local target=tAssetPaths.normalize(targetPath)
        if mbm.is('windows') or mbm.is('macos') then
            output,carrier,target=output:lower(),carrier:lower(),target:lower()
        end
        if output==carrier or output==target then
            E.status=L('texture_transfer_output_input_same')
            return
        end
    end
    local createOk,job,jobError=dpCall(tTextureTransfer.newJob,E.destination.topology,
        E.source.topology,E.reverseSurfaceIndex,E.reverseMapping,
        E.useRegions and E.destinationRegionWeights or nil,
        E.destinationSubset,carrierImage,targetImage,
        E.reverseMappingVolumeSurfaceIndices,E.reverseMappingVolumePointFilters)
    if not createOk then
        E.status=L('reverse_texture_transfer_start_failed')
        return
    end
    if not job then
        E.status=L('reverse_texture_transfer_start_failed')..': '..tostring(jobError)
        return
    end
    E.reverseTextureTransferJob=job
    E.reverseTextureTransferPendingSavePath=savedOutputPath
    E.reverseTextureTransferCarrierPath=carrierPath
    E.reverseTextureTransferTargetPath=targetPath
    E.status=L('reverse_texture_transfer_started')
end

local function canBakeTextureAtlases()
    return E.mapping~=nil and E.reverseMapping~=nil and E.mappingJob==nil and
        E.reverseMappingJob==nil and E.mappingStats~=nil and
        (E.mappingStats.matched or 0)>0 and E.reverseMappingStats~=nil and
        (E.reverseMappingStats.matched or 0)>0 and not E.textureTransferJob and
        not E.reverseTextureTransferJob and not textureAtlasBatch
end

local function advanceTextureAtlasBatch()
    local batch=textureAtlasBatch
    if not batch then return end
    if batch.running then
        local active=batch.running=='source' and E.textureTransferJob or
            E.reverseTextureTransferJob
        if active then return end
        batch.running=nil
    end
    while batch.next<=#batch.directions do
        local direction=batch.directions[batch.next]
        batch.next=batch.next+1
        if direction=='source' and batch.source then
            startTextureTransfer(batch.sourcePath)
            if E.textureTransferJob then batch.running='source';return end
        elseif direction=='destination' and batch.destination then
            startReverseTextureTransfer(batch.destinationPath)
            if E.reverseTextureTransferJob then batch.running='destination';return end
        end
    end
    textureAtlasBatch=nil
end

local function startTextureAtlasBatch(source,destination,sourcePath,destinationPath)
    if not canBakeTextureAtlases() or not source and not destination then return false end
    textureAtlasBatch={source=source==true,destination=destination==true,
        sourcePath=sourcePath,destinationPath=destinationPath,
        directions={'source','destination'},next=1,running=nil}
    advanceTextureAtlasBatch()
    return textureAtlasBatch~=nil or E.textureTransferJob~=nil or
        E.reverseTextureTransferJob~=nil
end

local function startTextureAtlases()
    if not canBakeTextureAtlases() then
        E.status=L('texture_atlases_mapping_required')
        return
    end
    startTextureAtlasBatch(true,true)
end

local function updateReverseTextureTransfer()
    local job=E.reverseTextureTransferJob
    if not job then return end
    local rowBudget=math.max(1,math.floor(4096/job.width))
    local callOk,done,progress,stats,errorCode=dpCall(tTextureTransfer.step,job,rowBudget)
    if not callOk then
        E.reverseTextureTransferJob=nil
        E.reverseTextureTransferPendingSavePath=nil
        E.status=L('reverse_texture_transfer_failed')
        return
    end
    if errorCode then
        E.reverseTextureTransferJob=nil
        E.reverseTextureTransferPendingSavePath=nil
        E.status=L('reverse_texture_transfer_failed')..': '..tostring(errorCode)
        return
    end
    if not done then
        E.status=string.format(L('reverse_texture_transfer_progress_fmt'),
            math.floor(progress*100),stats.coveredPixels)
        return
    end
    local outputOk,bytes,outputError=dpCall(tTextureTransfer.output,job)
    E.reverseTextureTransferJob=nil
    if not outputOk or type(bytes)~='string' then
        E.status=L('reverse_texture_transfer_failed')..': '..tostring(outputError or bytes)
        return
    end
    local tempPath=tUtil.getTemporaryFilePath('_mesh_morph_transition_reverse_texture_target.png')
    local saveOk,saved,saveError=dpCall(mbm.writeImagePixels,tempPath,bytes,job.width,job.height)
    if not saveOk or saved~=true then
        os.remove(tempPath)
        E.status=L('texture_transfer_write_failed')..': '..tostring(saveError or saved)
        return
    end
    local loadOk,textureInfo=dpCall(mbm.loadTexture,tempPath)
    if not loadOk or not textureInfo then
        os.remove(tempPath)
        E.status=L('texture_transfer_preview_failed')
        return
    end
    local isLoadedOk,isLoaded=dpCall(function() return textureInfo:isLoaded() end)
    if not isLoadedOk or not isLoaded then
        local reloadOk,reloaded=dpCall(function() return textureInfo:reload(tempPath) end)
        if not reloadOk or not reloaded then
            dpCall(function() textureInfo:release() end)
            os.remove(tempPath)
            E.status=L('texture_transfer_preview_failed')
            return
        end
    end
    E.reverseTextureTransferBytes=bytes
    E.reverseTextureTransferPreviewInfo=textureInfo
    E.reverseTextureTransferPreviewPath=tempPath
    E.reverseTextureTransferStats=stats
    E.reverseTextureTransferWidth=job.width
    E.reverseTextureTransferHeight=job.height
    E.actionDirty.destinationAtlas=false
    local persistentError
    local pendingSavePath=E.reverseTextureTransferPendingSavePath
    E.reverseTextureTransferPendingSavePath=nil
    if pendingSavePath then
        local persistentOk,persistentSaved,persistentSaveError=dpCall(mbm.writeImagePixels,
            pendingSavePath,bytes,job.width,job.height)
        if not persistentOk or persistentSaved~=true then
            persistentError=L('texture_transfer_write_failed')..': '..
                tostring(persistentSaveError or persistentSaved)
        else
            E.reverseTextureTransferSavedPath=pendingSavePath
            E.runtimeTransitionDirty=true
            E.destinationAtlasExported=true
            E.actionDirty.destinationAtlasExport=false
            if E.projectActions and E.projectActions.persist and
                    E.projectActions.persist()==false then persistentError=E.status end
        end
    end
    E.status=persistentError or string.format(L('reverse_texture_transfer_done_fmt'),stats.triangles,
        stats.skippedTriangles,stats.coveredPixels)
    if E.reversePreviewMesh and E.reversePreviewTargetName then
        local attachOk,attached=dpCall(function()
            return E.reversePreviewMesh:setMorphTextureBlend(
                E.reversePreviewTargetName,tempPath)
        end)
        if not attachOk or attached~=true then
            E.status=L('preview_texture_blend_failed')
        end
    end
end

local function exportReverseTextureTransfer()
    if type(E.reverseTextureTransferBytes)~='string' then return end
    local outputPath=mbm.saveFile('mesh_morph_transition_reverse_texture_target','png')
    if not outputPath or outputPath=='' then return end
    local outputFull=tAssetPaths.normalize(mbm.getFullPath(outputPath) or outputPath)
    local carrierFull=tAssetPaths.normalize(mbm.getFullPath(E.reverseTextureTransferCarrierPath) or
        E.reverseTextureTransferCarrierPath or '')
    local targetFull=tAssetPaths.normalize(mbm.getFullPath(E.reverseTextureTransferTargetPath) or
        E.reverseTextureTransferTargetPath or '')
    if mbm.is('windows') or mbm.is('macos') then
        outputFull,carrierFull,targetFull=outputFull:lower(),carrierFull:lower(),targetFull:lower()
    end
    if outputFull==carrierFull or outputFull==targetFull then
        E.status=L('texture_transfer_output_input_same')
        return
    end
    local saveOk,saved,saveError=dpCall(mbm.writeImagePixels,outputPath,
        E.reverseTextureTransferBytes,E.reverseTextureTransferWidth,E.reverseTextureTransferHeight)
    if not saveOk or saved~=true then
        E.status=L('texture_transfer_write_failed')..': '..tostring(saveError or saved)
        return
    end
    E.reverseTextureTransferSavedPath=outputFull
    E.runtimeTransitionDirty=true
    E.destinationAtlasExported=true
    E.actionDirty.destinationAtlasExport=false
    E.status=string.format(L('reverse_texture_transfer_export_done_fmt'),outputPath)
end

local function stripMorphData(meshDebug)
    local clipsOk,clipCount=dpCall(function() return meshDebug:getTotalMorphClips() end)
    if not clipsOk or type(clipCount)~='number' then return false end
    for index=clipCount,1,-1 do
        local ok,removed=dpCall(function() return meshDebug:removeMorphClip(index) end)
        if not ok or removed~=true then return false end
    end
    local targetsOk,targetCount=dpCall(function() return meshDebug:getTotalMorphTargets() end)
    if not targetsOk or type(targetCount)~='number' then return false end
    for index=targetCount,1,-1 do
        local ok,removed=dpCall(function() return meshDebug:removeMorphTarget(index) end)
        if not ok or removed~=true then return false end
    end
    return true
end

local function buildExactEndpointCandidate()
    if not E.source or not E.destination or not E.weightTransferEdits then
        return nil,L('weight_transfer_required')
    end
    local sourceFrameOk,sourceFrames=dpCall(function() return E.source.debug:getTotalFrame() end)
    local destinationFrameOk,destinationFrames=dpCall(function() return E.destination.debug:getTotalFrame() end)
    local sourceStrideOk,sourceStride=dpCall(function() return E.source.debug:getStride() end)
    local destinationStrideOk,destinationStride=dpCall(function() return E.destination.debug:getStride() end)
    if not sourceFrameOk or sourceFrames~=1 or not destinationFrameOk or destinationFrames~=1 or
            not sourceStrideOk or not destinationStrideOk or sourceStride~=destinationStride then
        return nil,L('exact_endpoint_geometry_unsupported')
    end

    local candidate=meshDebug:new()
    local loadedOk,loaded=dpCall(function() return candidate:load(E.source.path) end)
    if not loadedOk or loaded~=true then return nil,L('source_clone_failed') end
    if not stripMorphData(candidate) then return nil,L('exact_endpoint_build_failed') end

    local destination=meshDebug:new()
    local destinationLoadedOk,destinationLoaded=dpCall(function()
        return destination:load(E.destination.path)
    end)
    if not destinationLoadedOk or destinationLoaded~=true or not stripMorphData(destination) then
        return nil,L('exact_endpoint_build_failed')
    end

    local profileOk,profileCount=dpCall(function() return candidate:getTotalSkeletalWeightProfiles() end)
    if not profileOk or type(profileCount)~='number' then return nil,L('exact_endpoint_build_failed') end
    -- Alternate profiles are indexed by the source topology, so they cannot survive geometry replacement.
    for index=profileCount,1,-1 do
        local ok,removed=dpCall(function() return candidate:removeSkeletalWeightProfile(index) end)
        if not ok or removed~=true then return nil,L('exact_endpoint_build_failed') end
    end
    local hasWeightsOk,hasWeights=dpCall(function() return candidate:hasSkeletalVertexWeights() end)
    if not hasWeightsOk or hasWeights~=true then return nil,L('exact_endpoint_build_failed') end
    local removeWeightsOk=dpCall(function() candidate:removeSkeletalVertexWeights() end)
    if not removeWeightsOk then return nil,L('exact_endpoint_build_failed') end

    local subsetOk,sourceSubsetCount=dpCall(function() return candidate:getTotalSubset(1) end)
    if not subsetOk or type(sourceSubsetCount)~='number' then return nil,L('exact_endpoint_build_failed') end
    for subset=sourceSubsetCount,1,-1 do
        local removedOk=dpCall(function() candidate:removeSubset(1,subset) end)
        if not removedOk then return nil,L('exact_endpoint_build_failed') end
    end
    local emptyOk,emptyCount=dpCall(function() return candidate:getTotalSubset(1) end)
    if not emptyOk or emptyCount~=0 then return nil,L('exact_endpoint_build_failed') end

    local destinationSubsetOk,destinationSubsetCount=dpCall(function()
        return destination:getTotalSubset(1)
    end)
    if not destinationSubsetOk or type(destinationSubsetCount)~='number' or destinationSubsetCount<1 then
        return nil,L('exact_endpoint_build_failed')
    end
    for subset=1,destinationSubsetCount do
        local copiedOk,copiedCount=dpCall(function()
            return candidate:copySubsetFromUnskinned(1,destination,1,subset)
        end)
        if not copiedOk or copiedCount~=subset then return nil,L('exact_endpoint_build_failed') end
    end
    local destinationInfoOk,destinationInfo=dpCall(function()
        return meshDebug:getInfo(E.destination.path)
    end)
    if not destinationInfoOk or type(destinationInfo)~='table' then
        return nil,L('exact_endpoint_build_failed')
    end
    local geometryFlagsOk=dpCall(function()
        candidate:enableNormal(destinationInfo.hasNormal==true)
        candidate:enableUv(destinationInfo.hasTexture==true)
    end)
    if not geometryFlagsOk then return nil,L('exact_endpoint_build_failed') end
    local materialOk,material=dpCall(function() return destination:getMaterial() end)
    if not materialOk or type(material)~='table' then return nil,L('exact_endpoint_build_failed') end
    local setMaterialOk=dpCall(function() candidate:setMaterial(material) end)
    if not setMaterialOk then return nil,L('exact_endpoint_build_failed') end

    local initializedOk,initializedCount=dpCall(function() return candidate:initializeSkeletalVertexWeights(1) end)
    if not initializedOk or initializedCount~=#E.destination.topology.vertices then
        return nil,L('exact_endpoint_build_failed')
    end
    local setWeightsOk,setWeights=dpCall(function()
        return candidate:setSkeletalVertexWeightsBatch(E.weightTransferEdits)
    end)
    if not setWeightsOk or setWeights~=true then return nil,L('exact_endpoint_build_failed') end
    return candidate
end

local function createExactEndpointPreview()
    clearExactEndpointPreview()
    local candidate,errorMessage=buildExactEndpointCandidate()
    if not candidate then
        E.status=errorMessage or L('exact_endpoint_build_failed')
        return
    end
    local tempPath=tUtil.getTemporaryFilePath('_mesh_morph_transition_exact_endpoint.msh')
    local saveOk,saved=dpCall(function()
        return candidate:save(tempPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        os.remove(tempPath)
        E.status=L('exact_endpoint_preview_save_failed')
        return
    end
    local loadOk,preview,loaded=createRuntimeMeshWithMorphLighting(tempPath)
    if not loadOk or loaded==false then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status=L('exact_endpoint_preview_load_failed')
        return
    end
    preview.alwaysRender=true
    preview.visible=false
    dpCall(function() preview:stopSkeletalAnimation() end)
    E.exactEndpointMesh=preview
    E.exactEndpointTempPath=tempPath
    E.exactEndpointAnimationPlaying=false
    setView(5)
    E.status=L('exact_endpoint_preview_ready')
end

local function handoffToExactEndpoint()
    local transition=E.previewMesh
    local endpoint=E.exactEndpointMesh
    local clip=E.source and E.source.skeletalAnimations[E.skeletalAnimationIndex]
    if not transition or not endpoint or E.view~=3 or not E.previewAnimationPlaying or
            E.morphWeight<1.0 or not clip then
        E.status=L('handoff_requirements')
        return
    end

    local timeOk,clipTime=dpCall(function() return transition:getSkeletalAnimationTime() end)
    if not timeOk or type(clipTime)~='number' then
        E.status=L('handoff_time_failed')
        return
    end

    local enableOk,enabled=dpCall(function()
        return endpoint:enableSkeletalPoseSharing(transition)
    end)
    if not enableOk or enabled~=true then
        E.status=L('handoff_pose_share_failed')
        return
    end
    local sharingOk,sharing=dpCall(function() return endpoint:getSkeletalPoseSharing() end)
    local sharingActive=sharingOk and type(sharing)=='table' and
        sharing.enabled==true and sharing.active==true
    local disableOk,disabled=dpCall(function() return endpoint:disableSkeletalPoseSharing() end)
    if not sharingActive or not disableOk or disabled~=true then
        E.status=L('handoff_pose_share_failed')
        return
    end

    local playOk,started=dpCall(function() return endpoint:playSkeletalAnimation(clip) end)
    if not playOk or started~=true then
        E.status=L('handoff_clip_failed')
        return
    end
    local seekOk,seeked=dpCall(function() return endpoint:seekSkeletalAnimation(clipTime) end)
    if not seekOk or seeked~=true then
        dpCall(function() return endpoint:stopSkeletalAnimation() end)
        E.status=L('handoff_seek_failed')
        return
    end

    E.exactEndpointAnimationPlaying=true
    setView(5)
    clearPreview()
    E.status=string.format(L('handoff_done_fmt'),clip,clipTime)
end

local function exportExactEndpoint()
    local outputPath=mbm.saveFile('mesh_morph_transition_exact_destination','msh')
    if not outputPath or outputPath=='' then return end
    local sourceFull=mbm.getFullPath(E.source.path) or E.source.path
    local destinationFull=mbm.getFullPath(E.destination.path) or E.destination.path
    local outputFull=mbm.getFullPath(outputPath) or outputPath
    if outputFull==sourceFull or outputFull==destinationFull then
        E.status=L('exact_endpoint_output_input_same')
        return
    end
    local candidate,errorMessage=buildExactEndpointCandidate()
    if not candidate then
        E.status=errorMessage or L('exact_endpoint_build_failed')
        return
    end
    local saveOk,saved=dpCall(function()
        return candidate:save(outputPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        E.status=L('exact_endpoint_export_failed')
        return
    end
    E.status=string.format(L('exact_endpoint_export_done_fmt'),outputPath)
end

local function createPreview()
    clearPreview()
    local candidate, errorMessage, name = buildCandidate()
    if not candidate then
        E.status = errorMessage or L('bake_failed')
        return
    end
    local tempPath = tUtil.getTemporaryFilePath('_mesh_morph_transition_preview.msh')
    local saveOk, saved = dpCall(function()
        return candidate:save(tempPath, false, false, true, false, false, false)
    end)
    candidate = nil
    if not saveOk or saved ~= true then
        os.remove(tempPath)
        E.status = L('preview_save_failed')
        return
    end
    local loadOk, preview, loaded = createRuntimeMeshWithMorphLighting(tempPath)
    if not loadOk or loaded == false then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status = L('preview_load_failed')
        return
    end
    preview.alwaysRender = true
    preview.visible = false
    dpCall(function() preview:stopSkeletalAnimation() end)
    local weightOk, weightSet = dpCall(function() return preview:setMorphWeight(name, E.morphWeight) end)
    if not weightOk or weightSet ~= true then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status = L('preview_weight_failed')
        return
    end
    if E.textureTransferPreviewPath then
        local textureOk,textureSet=dpCall(function()
            return preview:setMorphTextureBlend(name,E.textureTransferPreviewPath)
        end)
        if not textureOk or textureSet~=true then
            releaseRuntimeMesh(preview)
            os.remove(tempPath)
            E.status=L('preview_texture_blend_failed')
            return
        end
    end
    E.previewMesh = preview
    E.previewTempPath = tempPath
    E.previewTargetName = name
    E.previewAnimationPlaying = false
    E.actionDirty.sourceCarrierPreview=false
    applyWorkspaceAnimationSamples('source')
    setView(E.workspace==2 and 2 or E.workspace==E.workspaces.morph and 7 or 1)
    E.status = L('preview_ready')
end

local function createReversePreview()
    clearReversePreview()
    local candidate,errorMessage,name=buildReverseCandidate()
    if not candidate then
        E.status=errorMessage or L('reverse_carrier_bake_failed')
        return
    end
    local tempPath=tUtil.getTemporaryFilePath('_mesh_morph_transition_reverse_preview.msh')
    local saveOk,saved=dpCall(function()
        return candidate:save(tempPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        os.remove(tempPath)
        E.status=L('reverse_preview_save_failed')
        return
    end
    local loadOk,preview,loaded=createRuntimeMeshWithMorphLighting(tempPath)
    if not loadOk or loaded==false then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status=L('reverse_preview_load_failed')
        return
    end
    preview.alwaysRender=true
    preview.visible=false
    dpCall(function() preview:stopSkeletalAnimation() end)
    local weightOk,weightSet=dpCall(function()
        return preview:setMorphWeight(name,E.reverseMorphWeight)
    end)
    if not weightOk or weightSet~=true then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status=L('preview_weight_failed')
        return
    end
    if E.reverseTextureTransferPreviewPath then
        local textureOk,textureSet=dpCall(function()
            return preview:setMorphTextureBlend(name,E.reverseTextureTransferPreviewPath)
        end)
        if not textureOk or textureSet~=true then
            releaseRuntimeMesh(preview)
            os.remove(tempPath)
            E.status=L('preview_texture_blend_failed')
            return
        end
    end
    E.reversePreviewMesh=preview
    E.reversePreviewTempPath=tempPath
    E.reversePreviewTargetName=name
    E.reverseAnimationPlaying=false
    E.actionDirty.destinationCarrierPreview=false
    applyWorkspaceAnimationSamples('destination')
    setView(E.workspace==2 and 2 or E.workspace==E.workspaces.morph and 7 or 1)
    E.status=L('reverse_preview_ready')
end

local function exportReverseCarrier()
    local outputPath=mbm.saveFile('mesh_morph_transition_reverse_carrier','msh')
    if not outputPath or outputPath=='' then return end
    local sourceFull=mbm.getFullPath(E.source.path) or E.source.path
    local destinationFull=mbm.getFullPath(E.destination.path) or E.destination.path
    local outputFull=mbm.getFullPath(outputPath) or outputPath
    if outputFull==sourceFull or outputFull==destinationFull then
        E.status=L('reverse_carrier_output_input_same')
        return
    end
    local candidate,errorMessage=buildReverseCandidate()
    if not candidate then
        E.status=errorMessage or L('reverse_carrier_bake_failed')
        return
    end
    local saveOk,saved=dpCall(function()
        return candidate:save(outputPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        E.status=L('reverse_carrier_export_failed')
        return
    end
    E.destinationCarrierExported=true
    E.destinationCarrierPath=outputFull
    E.runtimeTransitionDirty=true
    E.actionDirty.destinationCarrierExport=false
    E.status=string.format(L('reverse_carrier_export_done_fmt'),outputPath)
end

local function exportCandidate()
    local outputPath = mbm.saveFile('mesh_morph_transition', 'msh')
    if not outputPath or outputPath == '' then return end
    local sourceFull = mbm.getFullPath(E.source.path) or E.source.path
    local outputFull = mbm.getFullPath(outputPath) or outputPath
    local destinationFull = mbm.getFullPath(E.destination.path) or E.destination.path
    if sourceFull == outputFull or destinationFull == outputFull then
        E.status = L('output_input_same')
        return
    end
    local candidate, errorMessage = buildCandidate()
    if not candidate then
        E.status = errorMessage or L('bake_failed')
        return
    end
    local saveOk, saved = dpCall(function()
        return candidate:save(outputPath, false, false, true, false, false, false)
    end)
    candidate = nil
    if not saveOk or saved ~= true then
        E.status = L('export_failed')
        return
    end
    E.sourceCarrierExported=true
    E.sourceCarrierPath=outputFull
    E.runtimeTransitionDirty=true
    E.actionDirty.sourceCarrierExport=false
    E.status = string.format(L('export_done_fmt'), outputPath)
end

E.exportRuntimeTransition=function()
    if not morphMappingsReady() or E.actionDirty.sourceMapping or E.actionDirty.destinationMapping then
        E.status=L('runtime_transition_requirements')
        return
    end
    local suggestedOriginPath,suggestedDestinationPath=tProject.suggestedRuntimePaths(
        E.source.path,E.destination.path)
    local originOutputPath=mbm.saveFile(E.runtimeTransitionOutputPath or suggestedOriginPath,'msh')
    if not originOutputPath or originOutputPath=='' then return end
    local destinationOutputPath=mbm.saveFile(
        E.runtimeTransitionDestinationOutputPath or suggestedDestinationPath,'msh')
    if not destinationOutputPath or destinationOutputPath=='' then return end
    local originOutputFull=tAssetPaths.normalize(mbm.getFullPath(originOutputPath) or originOutputPath)
    local destinationOutputFull=tAssetPaths.normalize(
        mbm.getFullPath(destinationOutputPath) or destinationOutputPath)
    local sourceFull=tAssetPaths.normalize(mbm.getFullPath(E.source.path) or E.source.path)
    local destinationFull=tAssetPaths.normalize(
        mbm.getFullPath(E.destination.path) or E.destination.path)
    local sourceInputPath=sourceFull
    local destinationInputPath=destinationFull
    local function samePath(first,second)
        if mbm.is('windows') or mbm.is('macos') then
            return first:lower()==second:lower()
        end
        return first==second
    end
    if samePath(originOutputFull,destinationOutputFull) or
            samePath(originOutputFull,destinationInputPath) or
            samePath(destinationOutputFull,sourceInputPath) then
        E.status=L('runtime_transition_output_input_same')
        return
    end
    local protectedPaths={}
    for _,side in ipairs({E.source,E.destination}) do
        local texturePath=side and side.topology and side.topology.sourceTexture
        if type(texturePath)=='string' and texturePath~='' and texturePath:sub(1,1)~='#' then
            protectedPaths[#protectedPaths+1]=tAssetPaths.normalize(
                tAssetPaths.resolve(texturePath,side.path))
        end
    end
    if not E.actionDirty.sourceAtlas and E.textureTransferSavedPath and
            tAssetPaths.exists(E.textureTransferSavedPath) then
        protectedPaths[#protectedPaths+1]=tAssetPaths.normalize(
            mbm.getFullPath(E.textureTransferSavedPath) or
            E.textureTransferSavedPath)
    end
    if not E.actionDirty.destinationAtlas and E.reverseTextureTransferSavedPath and
            tAssetPaths.exists(E.reverseTextureTransferSavedPath) then
        protectedPaths[#protectedPaths+1]=tAssetPaths.normalize(
            mbm.getFullPath(E.reverseTextureTransferSavedPath) or
            E.reverseTextureTransferSavedPath)
    end
    if E.sourceCarrierPath and E.sourceCarrierPath~='' and tAssetPaths.exists(E.sourceCarrierPath) then
        protectedPaths[#protectedPaths+1]=tAssetPaths.normalize(
            mbm.getFullPath(E.sourceCarrierPath) or E.sourceCarrierPath)
    end
    if E.destinationCarrierPath and E.destinationCarrierPath~='' and
            tAssetPaths.exists(E.destinationCarrierPath) then
        protectedPaths[#protectedPaths+1]=tAssetPaths.normalize(
            mbm.getFullPath(E.destinationCarrierPath) or
            E.destinationCarrierPath)
    end
    for _,outputFull in ipairs({originOutputFull,destinationOutputFull}) do
        for _,path in ipairs(protectedPaths) do
            if samePath(outputFull,path) then
                E.status=L('runtime_transition_output_input_same')
                return
            end
        end
    end
    local sourceAnimation=E.source.skeletalAnimations[E.skeletalAnimationIndex] or ''
    local destinationAnimation=E.destination.skeletalAnimations[
        E.destinationSkeletalAnimationIndex] or ''
    if sourceAnimation=='' or destinationAnimation=='' then
        sourceAnimation,destinationAnimation='',''
    end
    local sourceAtlasFull=''
    local destinationAtlasFull=''
    if not E.actionDirty.sourceAtlas and E.textureTransferSavedPath and
            tAssetPaths.exists(E.textureTransferSavedPath) then
        sourceAtlasFull=tAssetPaths.normalize(mbm.getFullPath(E.textureTransferSavedPath) or
            E.textureTransferSavedPath)
    end
    if not E.actionDirty.destinationAtlas and E.reverseTextureTransferSavedPath and
            tAssetPaths.exists(E.reverseTextureTransferSavedPath) then
        destinationAtlasFull=tAssetPaths.normalize(mbm.getFullPath(
            E.reverseTextureTransferSavedPath) or E.reverseTextureTransferSavedPath)
    end
    local sourceAtlasOrigin=sourceAtlasFull~='' and
        tAssetPaths.relative(sourceAtlasFull,originOutputFull) or ''
    local destinationAtlasOrigin=destinationAtlasFull~='' and
        tAssetPaths.relative(destinationAtlasFull,originOutputFull) or ''
    local outputName=originOutputFull:match('[^/]+$') or 'mesh_morph_transition'
    outputName=outputName:gsub('%.[^.]+$','')
    outputName=outputName:sub(1,128)
    local info={
        pairedMeshMode=true,
        name=outputName,
        forwardCarrierPath='',
        reverseCarrierPath='',
        destinationPath='',
        forwardTargetName=E.targetName,
        reverseTargetName=E.reverseTargetName,
        forwardTextureAtlasPath=sourceAtlasOrigin,
        reverseTextureAtlasPath=destinationAtlasOrigin,
        sourceAnimationName=sourceAnimation,
        destinationAnimationName=destinationAnimation,
        crossoverProgress=0.5,
        defaultDuration=E.timelineDuration,
        sourceHandoffTime=E.sourceHandoffTime,
        destinationStartTime=E.destinationStartTime
    }
    local destinationInfo={}
    for key,value in pairs(info) do destinationInfo[key]=value end
    destinationInfo.forwardTextureAtlasPath=sourceAtlasFull~='' and
        tAssetPaths.relative(sourceAtlasFull,destinationOutputFull) or ''
    destinationInfo.reverseTextureAtlasPath=destinationAtlasFull~='' and
        tAssetPaths.relative(destinationAtlasFull,destinationOutputFull) or ''
    local originCandidate,errorMessage=buildCandidate()
    if not originCandidate then
        E.status=errorMessage or L('runtime_transition_export_failed')
        return
    end
    local destinationCandidate,destinationError=buildReverseCandidate()
    if not destinationCandidate then
        originCandidate=nil
        E.status=destinationError or L('runtime_transition_export_failed')
        return
    end
    local originMetadataOk,originMetadata=dpCall(function()
        return originCandidate:setMorphTransitionInfo(info)
    end)
    local destinationMetadataOk,destinationMetadata=dpCall(function()
        return destinationCandidate:setMorphTransitionInfo(destinationInfo)
    end)
    if not originMetadataOk or originMetadata~=true or
            not destinationMetadataOk or destinationMetadata~=true then
        originCandidate=nil
        destinationCandidate=nil
        E.status=L('runtime_transition_metadata_failed')
        return
    end
    local originStage=tProject.stagingPath(originOutputFull)
    local destinationStage=tProject.stagingPath(destinationOutputFull)
    local originSaveOk,originSaved=dpCall(function()
        return originCandidate:save(originStage,false,false,true,false,false,true)
    end)
    if not originSaveOk or originSaved~=true then
        os.remove(originStage)
        os.remove(destinationStage)
        originCandidate=nil
        destinationCandidate=nil
        E.status=L('runtime_transition_export_failed')
        return
    end
    local destinationSaveOk,destinationSaved=dpCall(function()
        return destinationCandidate:save(destinationStage,false,false,true,false,false,true)
    end)
    if not destinationSaveOk or destinationSaved~=true then
        os.remove(originStage)
        os.remove(destinationStage)
        originCandidate=nil
        destinationCandidate=nil
        E.status=L('runtime_transition_export_failed')
        return
    end
    local publishOk,publishError=dpCall(tProject.publishPair,originStage,originOutputFull,
        destinationStage,destinationOutputFull)
    if not publishOk then
        os.remove(originStage)
        os.remove(destinationStage)
        originCandidate=nil
        destinationCandidate=nil
        E.status=L('runtime_transition_export_failed')..': '..tostring(publishError)
        return
    end
    E.source.debug=originCandidate
    E.destination.debug=destinationCandidate
    E.runtimeTransitionExported=true
    E.runtimeTransitionDirty=false
    E.runtimeTransitionOutputPath=originOutputFull
    E.runtimeTransitionDestinationOutputPath=destinationOutputFull
    E.status=string.format(L('runtime_transition_export_done_fmt'),originOutputPath,
        destinationOutputPath)
    if E.projectPath and E.projectActions and E.projectActions.persist then
        local exportedStatus=E.status
        if E.projectActions.persist() then
            E.status=exportedStatus
        else
            E.status=exportedStatus..'\n'..L('runtime_transition_project_save_failed')
        end
    elseif not E.projectPath then
        E.status=E.status..'\n'..L('runtime_transition_project_not_saved')
    end
end

local function exportCarrierApproximation()
    local outputPath=mbm.saveFile('mesh_morph_transition_source_carrier_approx','msh')
    if not outputPath or outputPath=='' then return end
    local sourceFull=mbm.getFullPath(E.source.path) or E.source.path
    local destinationFull=mbm.getFullPath(E.destination.path) or E.destination.path
    local outputFull=mbm.getFullPath(outputPath) or outputPath
    if outputFull==sourceFull or outputFull==destinationFull then
        E.status=L('carrier_approx_output_input_same')
        return
    end
    local candidate,errorMessage=buildCarrierApproxCandidate()
    if not candidate then
        E.status=errorMessage or L('carrier_approx_bake_failed')
        return
    end
    local saveOk,saved=dpCall(function()
        return candidate:save(outputPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        E.status=L('carrier_approx_export_failed')
        return
    end
    E.status=string.format(L('carrier_approx_export_done_fmt'),outputPath)
end

local function createCarrierApproxPreview()
    clearCarrierApproxPreview()
    local candidate,errorMessage=buildCarrierApproxCandidate()
    if not candidate then
        E.status=errorMessage or L('carrier_approx_bake_failed')
        return
    end
    local tempPath=tUtil.getTemporaryFilePath('_mesh_morph_transition_carrier_approx_preview.msh')
    local saveOk,saved=dpCall(function()
        return candidate:save(tempPath,false,false,true,false,false,false)
    end)
    candidate=nil
    if not saveOk or saved~=true then
        os.remove(tempPath)
        E.status=L('carrier_approx_preview_save_failed')
        return
    end
    local loadOk,preview,loaded=createRuntimeMeshWithMorphLighting(tempPath)
    if not loadOk or loaded==false then
        releaseRuntimeMesh(preview)
        os.remove(tempPath)
        E.status=L('carrier_approx_preview_load_failed')
        return
    end
    preview.alwaysRender=true
    preview.visible=false
    dpCall(function() preview:stopSkeletalAnimation() end)
    E.carrierApproxMesh=preview
    E.carrierApproxTempPath=tempPath
    E.carrierApproxAnimationPlaying=false
    setView(4)
    E.status=L('carrier_approx_preview_ready')
end

local function playSkeletalAnimation(object,playingField)
    local isReverse=playingField=='reverseAnimationPlaying'
    local side=isReverse and E.destination or E.source
    local clips=side and side.skeletalAnimations
    local index=isReverse and E.destinationSkeletalAnimationIndex or E.skeletalAnimationIndex
    local clip=clips and clips[index]
    if not object or not clip then return false end
    local ok,started=dpCall(function() return object:playSkeletalAnimation(clip) end)
    if not ok or started~=true then
        E.status=L('preview_animation_failed')
        E[playingField]=false
        return false
    end
    local speedOk,speedSet=dpCall(function()
        return object:setSkeletalAnimationPlaybackSpeed(1)
    end)
    if not speedOk or speedSet~=true then
        dpCall(function() return object:stopSkeletalAnimation() end)
        E.status=L('preview_animation_failed')
        E[playingField]=false
        return false
    end
    local startTime=isReverse and E.destinationStartTime or E.sourceHandoffTime
    if type(startTime)=='number' and startTime>0 then
        local seekOk,seeked=dpCall(function() return object:seekSkeletalAnimation(startTime) end)
        if not seekOk or seeked~=true then
            dpCall(function() return object:stopSkeletalAnimation() end)
            E.status=L('preview_animation_failed')
            E[playingField]=false
            return false
        end
    end
    E[playingField]=true
    return true
end

local function applyMidpointPoseSamples()
    if not E.previewMesh or not E.reversePreviewMesh or #E.pairedAnimationNames==0 then
        E.status=L('midpoint_pose_requirements')
        return false
    end
    E.morphWeight=0.5
    E.reverseMorphWeight=0.5
    local sourceWeightOk,sourceWeightSet=dpCall(function()
        return E.previewMesh:setMorphWeight(E.previewTargetName,E.morphWeight)
    end)
    local destinationWeightOk,destinationWeightSet=dpCall(function()
        return E.reversePreviewMesh:setMorphWeight(
            E.reversePreviewTargetName,E.reverseMorphWeight)
    end)
    if not sourceWeightOk or sourceWeightSet~=true or not destinationWeightOk or
            destinationWeightSet~=true then
        E.status=L('preview_weight_failed')
        return false
    end
    if not playSkeletalAnimation(E.previewMesh,'previewAnimationPlaying') or
            not playSkeletalAnimation(E.reversePreviewMesh,'reverseAnimationPlaying') then
        E.midpointPosesFrozen=false
        dpCall(function() return E.previewMesh:stopSkeletalAnimation() end)
        dpCall(function() return E.reversePreviewMesh:stopSkeletalAnimation() end)
        E.previewAnimationPlaying=false
        E.reverseAnimationPlaying=false
        return false
    end
    local sourceOk,sourceFrozen=dpCall(function()
        return E.previewMesh:setSkeletalAnimationPlaybackSpeed(0)
    end)
    local destinationOk,destinationFrozen=dpCall(function()
        return E.reversePreviewMesh:setSkeletalAnimationPlaybackSpeed(0)
    end)
    if not sourceOk or sourceFrozen~=true or not destinationOk or destinationFrozen~=true then
        dpCall(function() return E.previewMesh:setSkeletalAnimationPlaybackSpeed(1) end)
        dpCall(function() return E.reversePreviewMesh:setSkeletalAnimationPlaybackSpeed(1) end)
        E.status=L('midpoint_pose_samples_failed')
        E.midpointPosesFrozen=false
        return false
    end
    E.midpointPosesFrozen=true
    if E.view~=3 and E.view~=6 then setView(3) end
    local clipName=E.source.skeletalAnimations[E.skeletalAnimationIndex]
    E.status=string.format(L('midpoint_pose_samples_ready_fmt'),
        clipName,E.sourceHandoffTime,E.destinationStartTime)
    return true
end

local function resumeMidpointPoseSamples()
    if not E.midpointPosesFrozen then return false end
    local sourceOk,sourceResumed=dpCall(function()
        return E.previewMesh:setSkeletalAnimationPlaybackSpeed(1)
    end)
    local destinationOk,destinationResumed=dpCall(function()
        return E.reversePreviewMesh:setSkeletalAnimationPlaybackSpeed(1)
    end)
    if not sourceOk or sourceResumed~=true or not destinationOk or destinationResumed~=true then
        E.status=L('midpoint_pose_samples_failed')
        return false
    end
    E.midpointPosesFrozen=false
    E.status=L('midpoint_pose_samples_resumed')
    return true
end

local function stopSkeletalAnimation(object,playingField)
    if not object then return end
    if E.midpointPosesFrozen then
        E.midpointPosesFrozen=false
        local sourceOk,sourceStopped=dpCall(function()
            return E.previewMesh:stopSkeletalAnimation()
        end)
        local destinationOk,destinationStopped=dpCall(function()
            return E.reversePreviewMesh:stopSkeletalAnimation()
        end)
        E.previewAnimationPlaying=false
        E.reverseAnimationPlaying=false
        if not sourceOk or sourceStopped~=true or not destinationOk or destinationStopped~=true then
            E.status=L('preview_animation_failed')
        end
        return
    end
    local ok,stopped=dpCall(function() return object:stopSkeletalAnimation() end)
    if not ok or stopped~=true then
        E.status=L('preview_animation_failed')
        return
    end
    E[playingField]=false
end

local function sampleSkeletalAnimation(object,side,time,stateKey,playbackSpeed)
    local owner=E[side]
    if not object or not owner then return true end
    local sourceIndex=E.skeletalAnimationIndex
    local destinationIndex=E.pairedDestinationBySource[sourceIndex]
    if not destinationIndex then return true end
    local animationIndex=side=='source' and sourceIndex or destinationIndex
    local clip=owner.skeletalAnimations[animationIndex]
    if not clip then return true end
    local duration=owner.skeletalAnimationDurations[animationIndex] or 0
    local sampleTime=math.max(0,math.min(duration,time or 0))
    local state=E.animationSampleStates[stateKey]
    if not state or state.object~=object or state.clip~=clip then
        local playOk,started=dpCall(function() return object:playSkeletalAnimation(clip) end)
        if not playOk or started~=true then
            E.status=L('preview_animation_failed')
            E.animationSampleStates[stateKey]=nil
            return false
        end
        state={object=object,clip=clip}
        E.animationSampleStates[stateKey]=state
    end
    local seekOk,seeked=dpCall(function() return object:seekSkeletalAnimation(sampleTime) end)
    if not seekOk or seeked~=true then
        E.status=L('preview_animation_failed')
        return false
    end
    local speed=playbackSpeed==nil and 0 or playbackSpeed
    local speedOk,speedSet=dpCall(function()
        return object:setSkeletalAnimationPlaybackSpeed(speed)
    end)
    if not speedOk or speedSet~=true then
        E.status=L('preview_animation_failed')
        return false
    end
    return true
end

applyWorkspaceAnimationSamples=function(side)
    if not E.useAnimationPose then
        if side=='source' or side==nil then
            stopPoseSample(E.source and E.source.mesh,'source')
            stopPoseSample(E.previewMesh,'forward','previewAnimationPlaying')
        end
        if side=='destination' or side==nil then
            stopPoseSample(E.destination and E.destination.mesh,'destination')
            stopPoseSample(E.reversePreviewMesh,'reverse','reverseAnimationPlaying')
        end
        E.midpointPosesFrozen=false
        return
    end
    if side=='source' or side==nil then
        sampleSkeletalAnimation(E.source and E.source.mesh,'source',E.sourceHandoffTime,'source')
        sampleSkeletalAnimation(E.previewMesh,'source',E.sourceHandoffTime,'forward')
    end
    if side=='destination' or side==nil then
        sampleSkeletalAnimation(E.destination and E.destination.mesh,'destination',
            E.destinationStartTime,'destination')
        sampleSkeletalAnimation(E.reversePreviewMesh,'destination',
            E.destinationStartTime,'reverse')
    end
end

stopPoseSample=function(object,stateKey,playingField)
    if object then
        local ok=dpCall(function() return object:stopSkeletalAnimation() end)
        if not ok then E.status=L('preview_animation_failed') end
    end
    E.animationSampleStates[stateKey]=nil
    if playingField then E[playingField]=false end
end

local function syncTimelineSkeletalAnimation(progress,playing)
    if not E.useAnimationPose then return false end
    if #E.pairedAnimationNames==0 then return false end
    local source=E.source
    local destination=E.destination
    if not source or not destination then return false end
    local sourceIndex=E.skeletalAnimationIndex
    local destinationIndex=E.pairedDestinationBySource[sourceIndex]
    if not destinationIndex then return false end

    local sourceDuration=source.skeletalAnimationDurations[sourceIndex] or 0
    local destinationDuration=destination.skeletalAnimationDurations[destinationIndex] or 0
    local sourceHandoff=math.max(0,math.min(sourceDuration,E.sourceHandoffTime or 0))
    local destinationStart=math.max(0,math.min(destinationDuration,E.destinationStartTime or 0))
    local sourcePhase=math.max(0,math.min(1,progress*2))
    local destinationPhase=math.max(0,math.min(1,(progress-0.5)*2))
    local sourceTime=sourceHandoff*sourcePhase
    local destinationTime=destinationStart+
        (destinationDuration-destinationStart)*destinationPhase
    local sourceSpeed=0
    local destinationSpeed=0
    local halfDuration=math.max(0.001,E.timelineDuration*0.5)
    if playing and progress<0.5 then
        sourceSpeed=sourceHandoff/halfDuration
    elseif playing and progress>0.5 then
        destinationSpeed=(destinationDuration-destinationStart)/halfDuration
    end

    local sourceExactOk=sampleSkeletalAnimation(source.mesh,'source',sourceTime,'source',sourceSpeed)
    local sourceCarrierOk=sampleSkeletalAnimation(E.previewMesh,'source',sourceTime,
        'forward',sourceSpeed)
    local destinationExactOk=sampleSkeletalAnimation(destination.mesh,'destination',
        destinationTime,'destination',destinationSpeed)
    local destinationCarrierOk=sampleSkeletalAnimation(E.reversePreviewMesh,'destination',
        destinationTime,'reverse',destinationSpeed)
    local succeeded=sourceExactOk and sourceCarrierOk and destinationExactOk and
        destinationCarrierOk
    if not succeeded then applyWorkspaceAnimationSamples() end
    return succeeded
end

local function setPreviewPoseMode(useAnimationPose)
    if E.useAnimationPose==useAnimationPose then return end
    E.useAnimationPose=useAnimationPose
    E.midpointPosesFrozen=false
    if not useAnimationPose then
        E.timelineAnimateClips=false
        applyWorkspaceAnimationSamples()
        refreshVolumeOverlay()
        refreshDistancePreview()
        return
    end
    if E.timelineAnimateClips then
        if not syncTimelineSkeletalAnimation(E.transitionProgress,E.timelinePlaying) then
            E.timelinePlaying=false
            E.status=L('timeline_animation_failed')
        end
        refreshVolumeOverlay()
        refreshDistancePreview()
        return
    end
    applyWorkspaceAnimationSamples()
    refreshVolumeOverlay()
    refreshDistancePreview()
end

setWorkspace=function(index)
    if index==E.workspaces.compare and
            (not E.source or not E.destination or #E.pairedAnimationNames==0) then
        E.status=L('pose_comparison_requirements')
        return false
    end
    if index==E.workspaces.morph then
        if not morphMappingsReady() then
            E.status=L('morph_requirements')
            return false
        end
        if not E.previewMesh then createPreview() end
        if not E.previewMesh then return false end
        if not E.reversePreviewMesh then createReversePreview() end
        if not E.reversePreviewMesh then return false end
    end
    E.timelinePlaying=false
    E.regionEditing=false
    if E.poseComparison.active and index~=E.workspaces.compare then
        setPoseComparisonLayout(false)
    end
    if index==E.workspaces.compare then
        if not E.useAnimationPose then setPreviewPoseMode(true) end
        E.workspace=index
        E.regionSide=1
        E.midpointPosesFrozen=false
        if not setPoseComparisonLayout(true,true) then
            E.status=L('pose_comparison_requirements')
            return false
        end
        applyWorkspaceAnimationSamples()
        setView(8)
        return true
    end
    E.workspace=index
    if index==1 then
        E.regionSide=1
        E.sourceMorphPreviewProgress=0
        E.transitionProgress=0
        E.timelineElapsed=0
        applyWorkspaceAnimationSamples('source')
        if E.timelineAnimateClips then syncTimelineSkeletalAnimation(0,false) end
        setView(1)
        return true
    end
    if index==2 then
        E.regionSide=2
        E.destinationMorphPreviewProgress=1
        E.transitionProgress=1
        E.timelineElapsed=E.timelineDuration
        applyWorkspaceAnimationSamples('destination')
        if E.timelineAnimateClips then syncTimelineSkeletalAnimation(1,false) end
        setView(2)
        return true
    end
    if index==E.workspaces.atlas then
        E.regionEditing=false
        setView(1)
        return true
    end
    E.regionSide=1
    E.transitionProgress=0
    E.timelineElapsed=0
    applyWorkspaceAnimationSamples()
    if E.timelineAnimateClips then syncTimelineSkeletalAnimation(0,false) end
    setView(7)
    return true
end

local function setTransitionProgress(progress)
    E.transitionProgress=math.max(0,math.min(1,progress or 0))
    E.timelineElapsed=E.transitionProgress*E.timelineDuration
    if E.timelineAnimateClips then
        syncTimelineSkeletalAnimation(E.transitionProgress,false)
    end
    if E.workspace==E.workspaces.morph then setView(7) end
end

local function drawDistanceControls(side,showPreviewControls)
    local oldLimit=E.limitDistance
    local limited=tImGui.Checkbox(L('limit_distance')..'##mmtpStageLimitDistance',oldLimit)
    tImGui.SameLine()
    tImGui.HelpMarker(L('limit_distance_help'))
    local limitChanged=limited~=oldLimit
    if limitChanged then E.limitDistance=limited end
    if not E.limitDistance then
        if limitChanged then
            clearCorrespondence()
            setView(E.workspace==2 and 2 or 1)
        end
        return
    end

    local sourceBounds=E.source.topology.bounds
    local destinationBounds=E.destination.topology.bounds
    local maxExtent=math.max(
        sourceBounds.maxX-sourceBounds.minX,
        sourceBounds.maxY-sourceBounds.minY,
        sourceBounds.maxZ-sourceBounds.minZ,
        destinationBounds.maxX-destinationBounds.minX,
        destinationBounds.maxY-destinationBounds.minY,
        destinationBounds.maxZ-destinationBounds.minZ)
    local maxDistance=math.max(0.0001,maxExtent*0.5)
    local distanceChanged=false
    if E.maxDistance>maxDistance then
        E.maxDistance=maxDistance
        distanceChanged=true
    end

    tImGui.SetNextItemWidth(280)
    local changed,value=tImGui.SliderFloat(L('max_distance')..'##mmtpStageMaxDistance',
        E.maxDistance,0,maxDistance,'%.4f')
    if changed then
        E.maxDistance=value
        distanceChanged=true
    end
    if distanceChanged then
        refreshDistancePreview(true)
    end
    if limitChanged or distanceChanged then
        clearCorrespondence()
        setView(E.workspace==2 and 2 or 1)
    end
    if showPreviewControls==false then return end
    tImGui.TextWrapped(L('distance_preview_help'))
    tImGui.BeginDisabled(E.useAnimationPose)
    local pickKey=E.distancePreview.picking and 'cancel_distance_preview_pick' or
        'pick_distance_preview_vertex'
    if tImGui.Button(L(pickKey)..'##mmtpDistancePreviewPick'..side) then
        if E.distancePreview.picking then
            E.distancePreview.picking=false
        else
            clearDistancePreview()
            E.distancePreview.picking=true
            E.regionEditing=false
            setView(side=='destination' and 2 or 1)
            E.status=L('distance_preview_pick_prompt')
        end
        refreshDistancePreview()
    end
    tImGui.EndDisabled()
    if E.useAnimationPose then
        tImGui.TextDisabled(L('distance_preview_tpose_required'))
    end
    if E.distancePreview.vertexIndex and E.distancePreview.side==side then
        tImGui.TextDisabled(string.format(L('distance_preview_sample_fmt'),
            E.distancePreview.vertexIndex,E.maxDistance))
    end
end

local function drawRegionControls(side)
    local previousUseRegions=E.useRegions
    local useRegions=tImGui.Checkbox(L('use_regions')..'##mmtpUseRegions',previousUseRegions)
    tImGui.SameLine()
    tImGui.HelpMarker(L('use_regions_help'))
    if useRegions~=previousUseRegions then
        E.useRegions=useRegions
        E.regionEditing=false
        clearCorrespondence()
        setView(E.workspace==2 and 2 or 1)
    end
    if not E.useRegions then return end
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('regions_need_both'))
        return
    end

    local regionSide=side=='destination' and 2 or 1
    E.regionSide=regionSide
    local owner=E[side]
    local region=tRegionEditor.get(E.regions,side)
    local previousEditing=E.regionEditing
    local editing=tImGui.Checkbox(L('region_editing')..'##mmtpRegionEditing',previousEditing)
    if editing~=previousEditing then
        E.regionEditing=editing
        if editing then setView(regionSide) end
        refreshDistancePreview()
    end
    tImGui.TextWrapped(L('region_help'))
    local pointCount=#(region.points or {})
    local weightCount=tRegionEditor.affectedVertexCount(region)
    local selectedSubset=side=='destination' and E.destinationSubset or E.sourceSubset
    local triangleCount=tRegionEditor.completeTriangleCount(
        region,owner.topology,selectedSubset)
    tImGui.Text(string.format(L('region_counts_fmt'),pointCount,weightCount,triangleCount))
    local status=tRegionEditor.status(region,owner.topology,selectedSubset)
    tImGui.Text(L('region_status')..': '..L('region_status_'..status))

    local closeMaskNeeded=pointCount>=3 and not region.closed
    tImGui.BeginDisabled(pointCount<3 or region.closed)
    if drawActionButton(L('region_close'),'##mmtpRegionClose',closeMaskNeeded) then
        local ok,errorCode=tRegionEditor.close(region,owner.topology)
        if ok then
            E.regionEditing=false
            clearCorrespondence()
            tRegionEditor.refreshOverlay(E.regions,{
                source=E.source.topology,destination=E.destination.topology
            })
            setView(E.workspace==2 and 2 or 1)
        else
            E.status=L('region_close_failed')..': '..tostring(errorCode)
        end
    end
    tImGui.EndDisabled()
    tImGui.SameLine()
    tImGui.BeginDisabled(pointCount==0)
    if tImGui.Button(L('region_undo')..'##mmtpRegionUndo') then
        tRegionEditor.removeLastPoint(region)
        E.regionEditing=false
        clearCorrespondence()
        tRegionEditor.refreshOverlay(E.regions,{
            source=E.source.topology,destination=E.destination.topology
        })
        setView(E.workspace==2 and 2 or 1)
    end
    tImGui.EndDisabled()
    tImGui.SameLine()
    tImGui.BeginDisabled(pointCount==0)
    if tImGui.Button(L('region_clear')..'##mmtpRegionClear') then
        tRegionEditor.clear(E.regions,side)
        E.regionEditing=false
        clearCorrespondence()
        tRegionEditor.refreshOverlay(E.regions,{
            source=E.source.topology,destination=E.destination.topology
        })
        setView(E.workspace==2 and 2 or 1)
    end
    tImGui.EndDisabled()
    local canBuildMask=region.closed and pointCount>=3 and triangleCount>0 and
        status~='ready'
    local rebuildMaskNeeded=canBuildMask
    tImGui.BeginDisabled(not canBuildMask)
    if drawActionButton(L('region_build_mask'),'##mmtpRegionBuild',rebuildMaskNeeded) then
        local ok,errorCode=tRegionEditor.rebuild(region,owner.topology)
        if not ok then
            E.status=L('region_build_failed')..': '..tostring(errorCode)
        else
            clearCorrespondence()
            E.status=L('region_mask_ready')
        end
    end
    tImGui.EndDisabled()
end

local function drawPairedVolumeControls(side,isGuide)
    local pairs=isGuide and E.guidePairs or E.volumePairs
    local labels=isGuide and E.guidePairLabels or E.volumePairLabels
    local activeIndex=isGuide and E.activeGuidePair or E.activeVolumePair
    local pairLimit=isGuide and tGuides.MAX_GUIDE_PAIRS or tVolumes.MAX_VOLUME_PAIRS
    local keyPrefix=isGuide and 'Guide' or 'Volume'
    local helpKey=isGuide and 'morph_guides_help' or 'volume_constraints_help'
    local addKey=isGuide and 'guide_pair_add' or 'volume_pair_add'
    local nameKey=isGuide and 'guide_pair_name_fmt' or 'volume_pair_name_fmt'
    local selectKey=isGuide and 'guide_pair_select' or 'volume_pair_select'
    local removeKey=isGuide and 'guide_pair_remove' or 'volume_pair_remove'
    tImGui.TextWrapped(L(helpKey))
    local sourceName=side=='destination' and 'destination' or 'source'
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('regions_need_both'))
        return
    end
    tImGui.SetNextItemWidth(280)
    tImGui.BeginDisabled(#pairs>=pairLimit)
    if tImGui.Button(L(addKey)..'##mmtp'..keyPrefix..'Add'..side) then
        local nameIndex=#pairs+1
        local pairName
        local nameExists
        repeat
            pairName=string.format(L(nameKey),nameIndex)
            nameIndex=nameIndex+1
            nameExists=false
            for _,existingName in ipairs(labels) do
                if existingName==pairName then
                    nameExists=true
                    break
                end
            end
        until not nameExists
        local pair=isGuide and tGuides.newPair(E.source.topology.bounds,
            E.destination.topology.bounds,pairName) or
            tVolumes.newPair(E.source.topology.bounds,E.destination.topology.bounds,pairName)
        pairs[#pairs+1]=pair
        labels[#labels+1]=pair.name
        activeIndex=#pairs
        if isGuide then E.activeGuidePair=activeIndex else E.activeVolumePair=activeIndex end
        tVolumeGizmo.endDrag(E.volumeGizmo)
        E.volumeOverlayDirty=true
        clearCorrespondence()
        setView(sourceName=='destination' and 2 or 1)
    end
    tImGui.EndDisabled()
    if #pairs>0 then
        tImGui.SetNextItemWidth(280)
        local changed,index=tImGui.Combo(L(selectKey)..'##mmtp'..keyPrefix..'Pair'..side,
            activeIndex,labels)
        if changed then
            tVolumeGizmo.endDrag(E.volumeGizmo)
            activeIndex=math.max(1,math.min(#pairs,index))
            if isGuide then E.activeGuidePair=activeIndex else E.activeVolumePair=activeIndex end
            E.volumeOverlayDirty=true
            refreshVolumeOverlay()
        end
        if tImGui.Button(L(removeKey)..'##mmtp'..keyPrefix..'Remove'..side) then
            tVolumeGizmo.endDrag(E.volumeGizmo)
            table.remove(pairs,activeIndex)
            table.remove(labels,activeIndex)
            activeIndex=math.max(1,math.min(#pairs,activeIndex))
            if isGuide then E.activeGuidePair=activeIndex else E.activeVolumePair=activeIndex end
            E.volumeOverlayDirty=true
            clearCorrespondence()
            setView(sourceName=='destination' and 2 or 1)
        end
        local pair=pairs[activeIndex]
        local sideData=pair and pair[sourceName]
        local box=isGuide and sideData and sideData.box or sideData
        if box then
            local modeIndex=1
            if E.volumeGizmo.mode=='rotate' then modeIndex=2
            elseif E.volumeGizmo.mode=='size' then modeIndex=3
            elseif isGuide and E.volumeGizmo.mode=='guide-direction' then modeIndex=4
            elseif isGuide and E.volumeGizmo.mode=='guide-length' then modeIndex=5 end
            modeIndex=tImGui.RadioButton(L('volume_gizmo_move')..'##mmtp'..keyPrefix..
                'GizmoMove'..side,
                modeIndex,1)
            tImGui.SameLine()
            modeIndex=tImGui.RadioButton(L('volume_gizmo_rotate')..'##mmtp'..keyPrefix..
                'GizmoRotate'..side,
                modeIndex,2)
            tImGui.SameLine()
            modeIndex=tImGui.RadioButton(L('volume_gizmo_size')..'##mmtp'..keyPrefix..
                'GizmoSize'..side,
                modeIndex,3)
            if isGuide then
                modeIndex=tImGui.RadioButton(L('guide_edit_direction_view')..
                    '##mmtpGuideDirectionView'..side,modeIndex,4)
                modeIndex=tImGui.RadioButton(L('guide_edit_length_view')..
                    '##mmtpGuideLengthView'..side,modeIndex,5)
            end
            local newMode='move'
            if modeIndex==2 then newMode='rotate'
            elseif modeIndex==3 then newMode='size'
            elseif modeIndex==4 and isGuide then newMode='guide-direction'
            elseif modeIndex==5 and isGuide then newMode='guide-length' end
            if newMode~=E.volumeGizmo.mode then
                E.volumeGizmo.mode=newMode
                cancelGuideArrowDrag()
                tVolumeGizmo.endDrag(E.volumeGizmo)
                E.volumeOverlayDirty=true
                refreshVolumeOverlay()
                updateVolumeGizmo()
            end
            local helpKey='volume_gizmo_move_help'
            if newMode=='rotate' then helpKey='volume_gizmo_rotate_help'
            elseif newMode=='size' then helpKey='volume_gizmo_size_help'
            elseif newMode=='guide-direction' then helpKey='guide_edit_direction_help'
            elseif newMode=='guide-length' then helpKey='guide_edit_length_help' end
            tImGui.TextWrapped(L(helpKey))
            local editArrowMode=isGuide and isGuideArrowEditMode()
            if not editArrowMode then
                tImGui.Text(L(sourceName..'_volume_box'))
                tImGui.SetNextItemWidth(280)
                local changedCenter,center=tImGui.DragFloat3(
                    L('volume_box_center')..'##mmtp'..keyPrefix..'Center'..side,
                    {box.center.x,box.center.y,box.center.z},0.01,-math.huge,math.huge,'%.3f')
                local changedSize,size=tImGui.DragFloat3(
                    L('volume_box_size')..'##mmtp'..keyPrefix..'Size'..side,
                    {box.size.x,box.size.y,box.size.z},0.01,0.001,math.huge,'%.3f')
                local changedRotation,rotation=tImGui.DragFloat3(
                    L('volume_box_rotation')..'##mmtp'..keyPrefix..'Rotation'..side,
                    {box.rotation.x,box.rotation.y,box.rotation.z},0.5,-360,360,'%.2f')
                if changedCenter or changedSize or changedRotation then
                    if changedCenter then
                        box.center.x,box.center.y,box.center.z=table.unpack(center)
                    end
                    if changedSize then
                        box.size.x=math.max(0.001,size[1])
                        box.size.y=math.max(0.001,size[2])
                        box.size.z=math.max(0.001,size[3])
                    end
                    if changedRotation then
                        box.rotation.x,box.rotation.y,box.rotation.z=table.unpack(rotation)
                    end
                    E.volumeOverlayDirty=true
                    clearCorrespondence()
                    setView(sourceName=='destination' and 2 or 1)
                end
            end
            if isGuide then
                tImGui.Separator()
                local enabled=tImGui.Checkbox(L('guide_enabled')..'##mmtpGuideEnabled'..side,
                    sideData.enabled)
                if enabled~=sideData.enabled then
                    sideData.enabled=enabled
                    E.volumeOverlayDirty=true
                    clearCorrespondence()
                    setView(sourceName=='destination' and 2 or 1)
                end
                tImGui.SetNextItemWidth(280)
                local directionChanged,direction=tImGui.DragFloat3(
                    L('guide_direction')..'##mmtpGuideDirection'..side,
                    {sideData.direction.x,sideData.direction.y,sideData.direction.z},
                    0.01,-1,1,'%.3f')
                if directionChanged then
                    local length=math.sqrt(direction[1]*direction[1]+direction[2]*direction[2]+
                        direction[3]*direction[3])
                    if length>1e-6 then
                        sideData.direction.x,sideData.direction.y,sideData.direction.z=
                            table.unpack(direction)
                        E.volumeOverlayDirty=true
                        clearCorrespondence()
                        setView(sourceName=='destination' and 2 or 1)
                    else
                        E.status=L('guide_direction_zero')
                    end
                end
                local useDesired=tImGui.Checkbox(
                    L('guide_use_desired_displacement')..'##mmtpGuideDesired'..side,
                    sideData.useDesiredDisplacement)
                if useDesired~=sideData.useDesiredDisplacement then
                    sideData.useDesiredDisplacement=useDesired
                    E.volumeOverlayDirty=true
                    clearCorrespondence()
                    setView(sourceName=='destination' and 2 or 1)
                end
                if sideData.useDesiredDisplacement then
                    tImGui.SetNextItemWidth(280)
                    local distanceChanged,distance=tImGui.DragFloat(
                        L('guide_desired_distance')..'##mmtpGuideDistance'..side,
                        sideData.desiredDistance,0.01,0,0,'%.3f',0)
                    if distanceChanged then
                        sideData.desiredDistance=math.max(0,distance)
                        E.volumeOverlayDirty=true
                        clearCorrespondence()
                        setView(sourceName=='destination' and 2 or 1)
                    end
                end
                tImGui.SetNextItemWidth(280)
                local strengthChanged,strength=tImGui.SliderFloat(
                    L('guide_strength')..'##mmtpGuideStrength'..side,sideData.strength,0,1,'%.2f')
                if strengthChanged then
                    sideData.strength=strength
                    clearCorrespondence()
                end
                tImGui.SetNextItemWidth(280)
                local falloffChanged,falloff=tImGui.SliderFloat(
                    L('guide_falloff')..'##mmtpGuideFalloff'..side,sideData.falloff,0,1,'%.2f')
                if falloffChanged then
                    sideData.falloff=falloff
                    clearCorrespondence()
                end
                tImGui.TextWrapped(L('guide_controls_help'))
            end
        end
    else
        tImGui.TextWrapped(L(isGuide and 'guide_pair_empty' or 'volume_pair_empty'))
    end
end

local function drawPairedAnimationControls(side,showClip,showTime,showNote)
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('load_both_for_animation'))
        return
    end
    if #E.pairedAnimationNames==0 then
        tImGui.TextWrapped(L('matching_skeletal_animation_none'))
        return
    end
    if showClip~=false then
        local selectedPair=1
        for pairIndex,sourceIndex in ipairs(E.pairedSourceAnimationIndices) do
            if sourceIndex==E.skeletalAnimationIndex then selectedPair=pairIndex break end
        end
        local clipChanged,clipIndex=tImGui.Combo(L('paired_skeletal_animation_clip')..
            '##mmtpStagePairedClip',selectedPair,E.pairedAnimationNames)
        if clipChanged then
            local sourceIndex=E.pairedSourceAnimationIndices[clipIndex]
            setPairedAnimationFromSource(sourceIndex,true)
            E.animationSampleStates={}
            if E.workspace==E.workspaces.compare then
                applyWorkspaceAnimationSamples()
            elseif E.timelineAnimateClips then
                syncTimelineSkeletalAnimation(E.transitionProgress,false)
            else
                applyWorkspaceAnimationSamples()
            end
        end
    end
    if showTime==false then return end
    local isSource=side=='source'
    local sideData=isSource and E.source or E.destination
    local animationIndex=isSource and E.skeletalAnimationIndex or E.destinationSkeletalAnimationIndex
    local duration=sideData.skeletalAnimationDurations[animationIndex] or 0
    local timeField=isSource and 'sourceHandoffTime' or 'destinationStartTime'
    local timeLabel=isSource and L('source_handoff_time') or L('destination_start_time')
    tImGui.SetNextItemWidth(280)
    local timeChanged,time=tImGui.SliderFloat(timeLabel..'##mmtpStageTransitionTime'..side,
        E[timeField],0,math.max(duration,0.001),'%.3f sec')
    if timeChanged then
        E[timeField]=time
        E.runtimeTransitionDirty=true
        if E.workspace==E.workspaces.compare then
            applyWorkspaceAnimationSamples(side)
        elseif E.timelineAnimateClips then
            syncTimelineSkeletalAnimation(E.transitionProgress,false)
        else
            applyWorkspaceAnimationSamples(side)
        end
    end
    if showNote~=false then tImGui.TextWrapped(L('paired_animation_time_note')) end
end

local function sideMorphMappingReady(side)
    if side=='source' then
        return E.mapping~=nil and E.mappingJob==nil and E.mappingStats~=nil and
            (E.mappingStats.matched or 0)>0
    end
    return E.reverseMapping~=nil and E.reverseMappingJob==nil and
        E.reverseMappingStats~=nil and (E.reverseMappingStats.matched or 0)>0
end

local function drawSideMorphScrubber(side)
    local isSource=side=='source'
    local ready=sideMorphMappingReady(side)
    local progressField=isSource and 'sourceMorphPreviewProgress' or
        'destinationMorphPreviewProgress'
    local label=isSource and L('source_transition_preview') or
        L('destination_transition_preview')
    local required=isSource and L('source_transition_mapping_required') or
        L('destination_transition_mapping_required')
    local widgetId=isSource and 'source' or 'destination'
    tImGui.Text(label)
    tImGui.SetNextItemWidth(280)
    tImGui.BeginDisabled(not ready)
    local changed,progress=tImGui.SliderFloat('##mmtpSideMorphPreview_'..widgetId,
        E[progressField],0,1,'%.3f')
    tImGui.EndDisabled()
    if changed then
        E.timelinePlaying=false
        E.regionEditing=false
        local preview=isSource and E.previewMesh or E.reversePreviewMesh
        if not preview then
            if isSource then createPreview() else createReversePreview() end
            preview=isSource and E.previewMesh or E.reversePreviewMesh
        end
        E[progressField]=progress
        if preview then
            local globalProgress=isSource and progress*0.5 or 0.5+progress*0.5
            setTransitionProgress(globalProgress)
            setView(7)
        end
    end
    if not ready then tImGui.TextWrapped(required) end
end

local function drawMappingOptions(side)
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('load_both_for_mapping'))
        return
    end
    local isSource=side=='source'
    local sideData=isSource and E.source or E.destination
    local subsetField=isSource and 'sourceSubset' or 'destinationSubset'
    local subsetLabel=isSource and L('source_subset') or L('destination_subset')
    local subsetChanged,subset=tImGui.Combo(subsetLabel..'##mmtpStageSubset',
        E[subsetField],sideData.subsets)
    if subsetChanged then
        E[subsetField]=subset
        clearCorrespondence()
        setView(E.workspace==2 and 2 or 1)
    end
    local mappingOptionMode=E.mappingOptionMode
    mappingOptionMode=tImGui.RadioButton(L('mapping_mode_regions')..
        '##mmtpMappingModeRegions',mappingOptionMode,1)
    mappingOptionMode=tImGui.RadioButton(L('mapping_mode_distance')..
        '##mmtpMappingModeDistance',mappingOptionMode,2)
    mappingOptionMode=tImGui.RadioButton(L('mapping_mode_volumes')..
        '##mmtpMappingModeVolumes',mappingOptionMode,3)
    mappingOptionMode=tImGui.RadioButton(L('mapping_mode_guides')..
        '##mmtpMappingModeGuides',mappingOptionMode,4)
    if mappingOptionMode~=E.mappingOptionMode then
        cancelGuideArrowDrag()
        E.mappingOptionMode=mappingOptionMode
        E.regionEditing=false
        E.distancePreview.picking=false
        tVolumeGizmo.endDrag(E.volumeGizmo)
        E.volumeOverlayDirty=true
        setView(E.view)
        updateVolumeGizmo()
    end
    if #E.volumePairs>0 then
        local enabled=tImGui.Checkbox(L('apply_volume_constraints')..
            '##mmtpApplyVolumeConstraints',E.volumeConstraintsEnabled)
        if enabled~=E.volumeConstraintsEnabled then
            E.volumeConstraintsEnabled=enabled
            clearCorrespondence()
        end
    end
    tImGui.TextWrapped(L('mapping_mode_help'))
    if E.mappingOptionMode==1 then
        drawRegionControls(side)
    elseif E.mappingOptionMode==2 then
        drawDistanceControls(side,true)
    elseif E.mappingOptionMode==3 then
        drawPairedVolumeControls(side,false)
    else
        drawDistanceControls(side,false)
        tImGui.Separator()
        drawPairedVolumeControls(side,true)
    end
end

local function drawMappingStats(stats,doneKey)
    if not stats then return end
    tImGui.Text(string.format(L(doneKey),stats.matched,stats.eligible,stats.unmatched))
    tImGui.Text(string.format(L('mapping_distances_fmt'),stats.meanDistance,
        stats.rmsDistance,stats.p95Distance,stats.maxDistance))
end

local function drawPreviewPoseControls()
    tImGui.Separator()
    tImGui.Text(L('preview_pose_label'))
    local selectedPose=E.useAnimationPose and 1 or 2
    tImGui.BeginDisabled(#E.pairedAnimationNames==0)
    selectedPose=tImGui.RadioButton(L('preview_pose_animation')..
        '##mmtpPreviewPoseAnimation',selectedPose,1)
    tImGui.EndDisabled()
    tImGui.SameLine()
    selectedPose=tImGui.RadioButton(L('preview_pose_bind')..
        '##mmtpPreviewPoseBind',selectedPose,2)
    if selectedPose~=(E.useAnimationPose and 1 or 2) then
        setPreviewPoseMode(selectedPose==1)
    end
    tImGui.TextWrapped(L('preview_pose_help'))
end

local function drawTextureAtlasControls(reverse)
    local job=reverse and E.reverseTextureTransferJob or E.textureTransferJob
    local info=reverse and E.reverseTextureTransferPreviewInfo or E.textureTransferPreviewInfo
    local width=reverse and E.reverseTextureTransferWidth or E.textureTransferWidth
    local height=reverse and E.reverseTextureTransferHeight or E.textureTransferHeight
    if reverse then tImGui.Text(L('reverse_texture_transfer_section'))
    else tImGui.Text(L('texture_transfer_section')) end
    if job then
        local cancelKey=reverse and 'cancel_reverse_texture_transfer' or 'cancel_texture_transfer'
        if tImGui.Button(L(cancelKey)..(reverse and '##mmtpStageCancelReverseAtlas' or
                '##mmtpStageCancelAtlas')) then
            textureAtlasBatch=nil
            if reverse then clearReverseTextureTransfer() else clearTextureTransfer() end
            E.status=L(reverse and 'reverse_texture_transfer_cancelled' or 'texture_transfer_cancelled')
        end
        local progressKey=reverse and 'reverse_texture_transfer_progress_fmt' or
            'texture_transfer_progress_fmt'
        tImGui.Text(string.format(L(progressKey),math.floor(job.nextRow/job.height*100),
            job.stats.coveredPixels))
    end
    if info then
        tImGui.Text(string.format(L('texture_transfer_dimensions_fmt'),width,height))
        if tImGui.TreeNode(L('texture_atlas_preview')..
                (reverse and '##mmtpReverseAtlasPreview' or '##mmtpAtlasPreview')) then
            local scale=math.min(280/width,280/height)
            tImGui.Image(info,{x=width*scale,y=height*scale})
            tImGui.TreePop()
        end
        local exportKey=reverse and 'export_reverse_texture_transfer' or 'export_texture_transfer'
        local exportId=reverse and '##mmtpStageExportReverseAtlas' or
            '##mmtpStageExportAtlas'
        local exportDirty=reverse and E.actionDirty.destinationAtlasExport or
            E.actionDirty.sourceAtlasExport
        if drawActionButton(L(exportKey),exportId,exportDirty) then
            if reverse then exportReverseTextureTransfer() else exportTextureTransfer() end
        end
    end
end

local function drawSourceWorkspace()
    if tImGui.Button(L('load_source')..'##mmtpSource') then loadSide('source') end
    tImGui.SameLine()
    tImGui.TextWrapped(E.source and E.source.path or L('not_loaded'))
    tImGui.Text(L('source_info')..': '..describeMesh(E.source and E.source.topology))
    if not E.source then return end
    drawPreviewPoseControls()
    tImGui.Separator()
    tImGui.Text(L('paired_skeletal_animation_clip'))
    drawPairedAnimationControls('source')
    tImGui.Separator()
    tImGui.Text(L('mapping_options_section'))
    if E.useAnimationPose then
        tImGui.TextWrapped(L('mapping_pose_required'))
    else
        drawMappingOptions('source')
    end
    tImGui.Separator()
    tImGui.Text(L('forward_carrier_section'))
    if E.mappingJob then
        if tImGui.Button(L('cancel_mapping')..'##mmtpStageCancelMapping') then
            tCorrespondence.cancelMapping(E.mappingJob)
            updateMapping()
        end
        local job=E.mappingJob
        tImGui.Text(string.format(L('mapping_progress_fmt'),
            math.floor((job.nextVertex-1)/math.max(1,job.totalVertices)*100),
            job.stats.matched,job.stats.eligible))
    else
        tImGui.BeginDisabled(not E.destination)
        if drawActionButton(L('compute_mapping'),'##mmtpStageMap',
                E.actionDirty.sourceMapping) then startMapping() end
        tImGui.EndDisabled()
    end
    drawMappingStats(E.mappingStats,'mapping_done_fmt')
    local targetChanged,targetName=tImGui.InputText(L('target_name')..'##mmtpStageTargetName',
        E.targetName)
    if targetChanged then
        E.targetName=targetName
        E.runtimeTransitionDirty=true
        E.actionDirty.sourceCarrierPreview=true
        if E.sourceCarrierExported then E.actionDirty.sourceCarrierExport=true end
        clearPreview()
    end
    tImGui.BeginDisabled(not E.mapping or E.mappingJob~=nil)
    if drawActionButton(L('create_preview'),'##mmtpStageBuildForward',
            E.actionDirty.sourceCarrierPreview) then createPreview() end
    tImGui.SameLine()
    if drawActionButton(L('export_msh'),'##mmtpStageExportForward',
            E.actionDirty.sourceCarrierExport) then exportCandidate() end
    tImGui.EndDisabled()
    if E.previewMesh then tImGui.TextWrapped(L('forward_carrier_ready')) end
    drawSideMorphScrubber('source')
end

local function drawDestinationWorkspace()
    if tImGui.Button(L('load_destination')..'##mmtpDestination') then loadSide('destination') end
    tImGui.SameLine()
    tImGui.TextWrapped(E.destination and E.destination.path or L('not_loaded'))
    tImGui.Text(L('destination_info')..': '..describeMesh(E.destination and E.destination.topology))
    if not E.destination then return end
    drawPreviewPoseControls()
    tImGui.Separator()
    tImGui.Text(L('paired_skeletal_animation_clip'))
    drawPairedAnimationControls('destination')
    tImGui.Separator()
    tImGui.Text(L('mapping_options_section'))
    if E.useAnimationPose then
        tImGui.TextWrapped(L('mapping_pose_required'))
    else
        drawMappingOptions('destination')
    end
    tImGui.Separator()
    tImGui.Text(L('reverse_carrier_section'))
    if E.reverseMappingJob then
        if tImGui.Button(L('cancel_reverse_mapping')..'##mmtpStageCancelReverse') then
            tCorrespondence.cancelMapping(E.reverseMappingJob)
            updateReverseMapping()
        end
        local job=E.reverseMappingJob
        tImGui.Text(string.format(L('reverse_mapping_progress_fmt'),
            math.floor((job.nextVertex-1)/math.max(1,job.totalVertices)*100),
            job.stats.matched,job.stats.eligible))
    else
        tImGui.BeginDisabled(not E.source)
        if drawActionButton(L('compute_reverse_mapping'),'##mmtpStageReverseMap',
                E.actionDirty.destinationMapping) then
            startReverseMapping()
        end
        tImGui.EndDisabled()
    end
    drawMappingStats(E.reverseMappingStats,'reverse_mapping_done_fmt')
    local targetChanged,targetName=tImGui.InputText(
        L('reverse_target_name')..'##mmtpStageReverseTargetName',E.reverseTargetName)
    if targetChanged then
        E.reverseTargetName=targetName
        E.runtimeTransitionDirty=true
        E.actionDirty.destinationCarrierPreview=true
        if E.destinationCarrierExported then E.actionDirty.destinationCarrierExport=true end
        clearReversePreview()
    end
    tImGui.BeginDisabled(not E.reverseMapping or E.reverseMappingJob~=nil)
    if drawActionButton(L('preview_reverse_carrier'),'##mmtpStageBuildReverse',
            E.actionDirty.destinationCarrierPreview) then
        createReversePreview()
    end
    tImGui.SameLine()
    if drawActionButton(L('export_reverse_carrier'),'##mmtpStageExportReverse',
            E.actionDirty.destinationCarrierExport) then
        exportReverseCarrier()
    end
    tImGui.EndDisabled()
    if E.reversePreviewMesh then tImGui.TextWrapped(L('reverse_carrier_ready')) end
    drawSideMorphScrubber('destination')
end

local function drawTextureAtlasWorkspace()
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('load_both_for_mapping'))
        return
    end
    tImGui.TextWrapped(L('texture_atlas_workspace_help'))
    local canBake=canBakeTextureAtlases()
    tImGui.BeginDisabled(not canBake)
    if drawActionButton(L('bake_target_atlases'),'##mmtpStageBakeAtlases',
            E.actionDirty.sourceAtlas or E.actionDirty.destinationAtlas) then
        startTextureAtlases()
    end
    tImGui.EndDisabled()
    if not canBake and not E.textureTransferJob and not E.reverseTextureTransferJob then
        tImGui.TextWrapped(L('texture_atlases_mapping_required'))
    end
    tImGui.Separator()
    drawTextureAtlasControls(false)
    tImGui.TextWrapped(L('texture_transfer_note'))
    tImGui.Separator()
    drawTextureAtlasControls(true)
    tImGui.TextWrapped(L('reverse_texture_transfer_note'))
end

local function drawPoseComparisonWorkspace()
    tImGui.TextWrapped(L('pose_comparison_help'))
    if not E.source or not E.destination or #E.pairedAnimationNames==0 then
        tImGui.TextWrapped(L('pose_comparison_requirements'))
        return
    end
    tImGui.TextWrapped(L('workspace_source')..': '..tUtil.getShortName(E.source.path))
    drawPairedAnimationControls('source',true,true,false)
    tImGui.Separator()
    tImGui.TextWrapped(L('workspace_destination')..': '..
        tUtil.getShortName(E.destination.path))
    drawPairedAnimationControls('destination',false,true,false)
end

local function drawMorphWorkspace()
    drawPreviewPoseControls()
    if not morphPreviewReady() then
        tImGui.TextWrapped(L('morph_requirements'))
        return
    end
    tImGui.TextWrapped(L('morph_workspace_ready'))
    if #E.pairedAnimationNames>0 then
        local clip=E.pairedAnimationNames[1]
        for pairIndex,sourceIndex in ipairs(E.pairedSourceAnimationIndices) do
            if sourceIndex==E.skeletalAnimationIndex then
                clip=E.pairedAnimationNames[pairIndex]
                break
            end
        end
        tImGui.Text(string.format(L('morph_clip_summary_fmt'),clip,
            E.sourceHandoffTime,E.destinationStartTime))
    else
        tImGui.TextWrapped(L('matching_skeletal_animation_none'))
    end
    tImGui.TextWrapped(L('morph_workspace_note'))
    local textureStatus=E.textureTransferPreviewPath and E.reverseTextureTransferPreviewPath and
        L('both_texture_atlases_ready') or L('texture_atlases_optional_missing')
    tImGui.TextWrapped(textureStatus)
    tImGui.Separator()
    tImGui.TextWrapped(L('runtime_transition_export_help'))
    local canExportRuntime=morphMappingsReady() and not E.actionDirty.sourceMapping and
        not E.actionDirty.destinationMapping
    tImGui.BeginDisabled(not canExportRuntime)
    if drawActionButton(L('runtime_transition_export'),'##mmtpRuntimeExport',
            E.runtimeTransitionDirty or not E.runtimeTransitionExported) then
        E.exportRuntimeTransition()
    end
    tImGui.EndDisabled()
    if E.runtimeTransitionOutputPath and E.runtimeTransitionDestinationOutputPath and
            E.runtimeTransitionExported then
        tImGui.TextWrapped(E.runtimeTransitionOutputPath..'\n'..
            E.runtimeTransitionDestinationOutputPath)
    end
end

local function drawWorkspaceTreeNode(index,key,drawWorkspace,enabled)
    local selected=E.workspace==index
    local flags=selected and E.uiFlags.treeSelected or 0
    tImGui.SetNextItemOpen(selected,E.uiFlags.always)
    tImGui.BeginDisabled(not enabled)
    local opened=tImGui.TreeNodeEx(L('workspace_'..key),flags,'mmtpWorkspace_'..key)
    local clicked=tImGui.IsItemClicked()
    tImGui.EndDisabled()
    if clicked and not selected and enabled then setWorkspace(index) end
    if opened then
        if E.workspace==index then drawWorkspace() end
        tImGui.TreePop()
    end
end

local function drawWorkspaceTree()
    tImGui.Text(L('workspaces'))
    tImGui.TextWrapped(L('action_highlight_help'))
    drawWorkspaceTreeNode(E.workspaces.source,'source',drawSourceWorkspace,true)
    drawWorkspaceTreeNode(E.workspaces.destination,'destination',drawDestinationWorkspace,true)
    drawWorkspaceTreeNode(E.workspaces.atlas,'atlas',drawTextureAtlasWorkspace,true)
    local comparisonReady=E.source~=nil and E.destination~=nil and
        #E.pairedAnimationNames>0
    drawWorkspaceTreeNode(E.workspaces.compare,'compare',drawPoseComparisonWorkspace,
        comparisonReady)
    if not comparisonReady then
        tImGui.TextWrapped(L('pose_comparison_requirements'))
    end
    local morphReady=morphMappingsReady()
    drawWorkspaceTreeNode(E.workspaces.morph,'morph',drawMorphWorkspace,morphReady)
    if E.workspace==E.workspaces.morph and not morphPreviewReady() then
        tImGui.TextWrapped(L('morph_preview_autobuild_note'))
    elseif not morphReady then
        tImGui.TextWrapped(L('morph_requirements'))
    end
end

local function drawTimelineWindow()
    if E.workspace~=E.workspaces.morph or not morphPreviewReady() then return end
    local screenWidth,screenHeight=mbm.getRealSizeScreen()
    local availableWidth=math.max(180,screenWidth-E.panelRight)
    local menuHeight=tImGui.GetMainMenuBarHeight()
    local maximumHeight=math.max(140,screenHeight-menuHeight-24)
    local first=E.uiFlags.once
    tImGui.SetNextWindowPos({x=E.panelRight,y=math.max(menuHeight,
        screenHeight-E.timelineHeight-24)},E.uiFlags.always)
    tImGui.SetNextWindowSize({x=availableWidth,y=E.timelineHeight},first)
    tImGui.SetNextWindowSizeConstraints({x=math.min(300,availableWidth),y=140},
        {x=availableWidth,y=maximumHeight})
    local opened=tImGui.Begin(L('timeline')..'##mmtpTimeline',false,
        E.uiFlags.noCollapse)
    local size=tImGui.GetWindowSize()
    E.timelineHeight=size.y or E.timelineHeight
    if opened then
        local width=math.min(360,math.max(140,availableWidth-32))
        tImGui.PushItemWidth(width)
        local playbackLabel=E.timelinePlaying and L('pause_morph') or L('play_morph')
        if tImGui.Button(playbackLabel..'##mmtpTimelinePlayback') then
            if E.timelinePlaying then
                E.timelinePlaying=false
                if E.timelineAnimateClips then
                    syncTimelineSkeletalAnimation(E.transitionProgress,false)
                end
            else
                if E.transitionProgress>=1 then
                    E.timelineElapsed=0
                    setTransitionProgress(0)
                end
                if E.timelineAnimateClips and not
                        syncTimelineSkeletalAnimation(E.transitionProgress,true) then
                    E.status=L('timeline_animation_failed')
                else
                    E.timelinePlaying=true
                end
            end
        end
        tImGui.SameLine()
        if tImGui.Button(L('restart_morph')..'##mmtpTimelineRestart') then
            E.timelinePlaying=false
            E.timelineElapsed=0
            setTransitionProgress(0)
        end
        local hasAnimationPair=#E.pairedAnimationNames>0
        local previousAnimate=E.timelineAnimateClips
        local canAnimate=hasAnimationPair and E.useAnimationPose
        tImGui.BeginDisabled(not canAnimate)
        local animate=tImGui.Checkbox(L('animate_paired_clips')..
            '##mmtpTimelineAnimateClips',previousAnimate)
        tImGui.EndDisabled()
        if animate~=previousAnimate then
            E.timelineAnimateClips=animate
            if animate then
                if not syncTimelineSkeletalAnimation(E.transitionProgress,E.timelinePlaying) then
                    E.timelineAnimateClips=false
                    E.status=L('timeline_animation_failed')
                end
            else
                applyWorkspaceAnimationSamples()
            end
        end
        if canAnimate then
            tImGui.TextWrapped(L('animate_paired_clips_help'))
        elseif hasAnimationPair then
            tImGui.TextWrapped(L('timeline_animation_pose_required'))
        else
            tImGui.TextWrapped(L('timeline_animation_pair_required'))
        end
        local timeChanged,time=tImGui.SliderFloat(L('timeline_playhead')..
            '##mmtpTimelinePlayhead',E.timelineElapsed,0,E.timelineDuration,'%.3f sec')
        if timeChanged then
            E.timelinePlaying=false
            E.timelineElapsed=time
            setTransitionProgress(time/E.timelineDuration)
        end
        local durationChanged,duration=tImGui.SliderFloat(L('timeline_duration')..
            '##mmtpTimelineDuration',E.timelineDuration,0.5,10,'%.2f sec')
        if durationChanged then
            E.timelineDuration=duration
            E.runtimeTransitionDirty=true
            E.timelineElapsed=E.transitionProgress*duration
            if E.timelineAnimateClips and not
                    syncTimelineSkeletalAnimation(E.transitionProgress,E.timelinePlaying) then
                E.timelinePlaying=false
                E.status=L('timeline_animation_failed')
            end
        end
        tImGui.Text(L('timeline_source_label'))
        tImGui.SameLine()
        tImGui.Text(L('timeline_midpoint_label'))
        tImGui.SameLine()
        tImGui.Text(L('timeline_destination_label'))
        tImGui.PopItemWidth()
    end
    tImGui.End()
end

local function drawPreviewAnimationControls()
    local preview,playingField
    if E.view==3 then
        preview,playingField=E.previewMesh,'previewAnimationPlaying'
    elseif E.view==4 then
        preview,playingField=E.carrierApproxMesh,'carrierApproxAnimationPlaying'
    elseif E.view==5 then
        preview,playingField=E.exactEndpointMesh,'exactEndpointAnimationPlaying'
    elseif E.view==6 then
        preview,playingField=E.reversePreviewMesh,'reverseAnimationPlaying'
    end
    if not preview then return end
    tImGui.Separator()
    tImGui.Text(L('skeletal_animation'))
    local isReverse=playingField=='reverseAnimationPlaying'
    local side=isReverse and E.destination or E.source
    local clips=E.pairedAnimationNames
    local selectedIndex=1
    for pairIndex,sourceIndex in ipairs(E.pairedSourceAnimationIndices) do
        if sourceIndex==E.skeletalAnimationIndex then
            selectedIndex=pairIndex
            break
        end
    end
    if #clips==0 then
        tImGui.TextWrapped(L('matching_skeletal_animation_none'))
        return
    end
    local changed,index=tImGui.Combo(L('paired_skeletal_animation_clip')..
        (isReverse and '##mmtpPairedDestinationAnimation' or '##mmtpPairedSourceAnimation'),
        selectedIndex,clips)
    if changed then
        if isReverse then
            local sourceIndex=E.pairedSourceAnimationIndices[index]
            local destinationIndex=E.pairedDestinationAnimationIndices[index]
            setPairedAnimationFromSource(sourceIndex,true)
            E.destinationSkeletalAnimationIndex=destinationIndex
            E.destinationStartTime=(E.destination.skeletalAnimationDurations[destinationIndex] or 0)*0.5
        else
            setPairedAnimationFromSource(index,true)
        end
        if E.midpointPosesFrozen then
            applyMidpointPoseSamples()
        elseif E[playingField] then
            playSkeletalAnimation(preview,playingField)
        end
    end
    local animationIndex=isReverse and E.destinationSkeletalAnimationIndex or E.skeletalAnimationIndex
    local duration=side.skeletalAnimationDurations[animationIndex] or 0
    local timeField=isReverse and 'destinationStartTime' or 'sourceHandoffTime'
    local timeLabel=isReverse and L('destination_start_time') or L('source_handoff_time')
    tImGui.BeginDisabled(duration<=0)
    local timeChanged,time=tImGui.SliderFloat(timeLabel..(isReverse and '##mmtpDestinationStartTime' or
        '##mmtpSourceHandoffTime'),E[timeField],0,math.max(duration,0.001),'%.3f sec')
    if timeChanged then
        E[timeField]=time
        E.runtimeTransitionDirty=true
        if E.midpointPosesFrozen then
            applyMidpointPoseSamples()
        elseif E[playingField] then
            local seekOk,seeked=dpCall(function() return preview:seekSkeletalAnimation(time) end)
            if not seekOk or seeked~=true then E.status=L('preview_animation_failed') end
        end
    end
    tImGui.EndDisabled()
    tImGui.TextWrapped(L('paired_animation_time_note'))
    if E[playingField] then
        if tImGui.Button(L('stop_skeletal_animation')..'##mmtpStopSkeletalAnimation') then
            stopSkeletalAnimation(preview,playingField)
        end
    elseif tImGui.Button(L('play_skeletal_animation')..'##mmtpPlaySkeletalAnimation') then
        playSkeletalAnimation(preview,playingField)
    end
end

local function drawViewportControls()
    local views={L('view_source')}
    local viewValues={1}
    if E.destination then
        views[#views+1]=L('view_destination')
        viewValues[#viewValues+1]=2
    end
    if E.previewMesh then
        views[#views+1]=L('view_preview')
        viewValues[#viewValues+1]=3
    end
    if E.carrierApproxMesh then
        views[#views+1]=L('view_carrier_approx')
        viewValues[#viewValues+1]=4
    end
    if E.exactEndpointMesh then
        views[#views+1]=L('view_exact_endpoint')
        viewValues[#viewValues+1]=5
    end
    if E.reversePreviewMesh then
        views[#views+1]=L('view_reverse_preview')
        viewValues[#viewValues+1]=6
    end
    if E.previewMesh and E.reversePreviewMesh then
        views[#views+1]=L('view_transition_rehearsal')
        viewValues[#viewValues+1]=7
    end

    local selectedView=1
    for index,value in ipairs(viewValues) do
        if value==E.view then selectedView=index break end
    end
    local viewChanged,view=tImGui.Combo(L('view')..'##mmtpView',selectedView,views)
    if viewChanged then setView(viewValues[view] or 1) end

    if E.source and E.destination and not (E.previewMesh and E.reversePreviewMesh) then
        tImGui.TextWrapped(L('transition_rehearsal_requirements'))
    end

    if E.view==7 then
        tImGui.Separator()
        tImGui.Text(L('transition_rehearsal_section'))
        local progressChanged,progress=tImGui.SliderFloat(
            L('transition_progress')..'##mmtpTransitionProgress',
            E.transitionProgress,0,1,'%.3f')
        if progressChanged then
            E.transitionProgress=progress
            setView(7)
        end
        local stageKey=E.transitionProgress<=0 and 'transition_stage_source' or
            E.transitionProgress>=1 and 'transition_stage_destination' or
            E.transitionProgress<=0.5 and 'transition_stage_forward' or
            'transition_stage_reverse'
        tImGui.TextWrapped(L(stageKey))
        if E.transitionProgress>0 and E.transitionProgress<1 then
            local carrierWeight=E.transitionProgress<=0.5 and E.transitionProgress or
                1-E.transitionProgress
            tImGui.Text(string.format(L('transition_carrier_weight_fmt'),carrierWeight))
        end
        tImGui.TextWrapped(L('transition_rehearsal_note'))
    end
end

E.projectActions={}
do
    local workspaceNames = {
        [E.workspaces.source]='source', [E.workspaces.destination]='destination',
        [E.workspaces.atlas]='atlas', [E.workspaces.morph]='morph',
        [E.workspaces.compare]='compare'
    }

    local function savedRegion(side)
        local region=tRegionEditor.get(E.regions,side)
        local result={closed=region.closed==true,points={}}
        for _,point in ipairs(region.points or {}) do
            local savedPoint={index=point.index}
            if point.offset then
                savedPoint.offset={x=point.offset.x,y=point.offset.y,z=point.offset.z}
            end
            result.points[#result.points+1]=savedPoint
        end
        return result
    end

    local function projectData()
        local data=tProject.defaults()
        data.language=tLang.getLanguage()
        local restoring=E.projectRestorePending
        data.workspace=restoring and restoring.workspace or workspaceNames[E.workspace] or 'source'
        data.sourcePath=tAssetPaths.normalize(E.source.path)
        data.destinationPath=tAssetPaths.normalize(E.destination.path)
        data.sourceTexturePath=(E.sourceTexturePath or '')~='' and
            tAssetPaths.saved(E.sourceTexturePath,E.projectPath) or ''
        data.destinationTexturePath=(E.destinationTexturePath or '')~='' and
            tAssetPaths.saved(E.destinationTexturePath,E.projectPath) or ''
        data.forwardCarrierPath=E.sourceCarrierPath or ''
        data.reverseCarrierPath=E.destinationCarrierPath or ''
        data.runtimeOutputPath=E.runtimeTransitionOutputPath or ''
        data.runtimeDestinationOutputPath=E.runtimeTransitionDestinationOutputPath or ''
        data.runtimeOutputCurrent=E.runtimeTransitionExported and
            not E.runtimeTransitionDirty
        data.sourceSubset=E.sourceSubset
        data.destinationSubset=E.destinationSubset
        data.animationName=E.source.skeletalAnimations[E.skeletalAnimationIndex] or ''
        data.sourceHandoffTime=E.sourceHandoffTime
        data.destinationStartTime=E.destinationStartTime
        data.useRegions=E.useRegions
        data.sourceRegion=savedRegion('source')
        data.destinationRegion=savedRegion('destination')
        data.limitDistance=E.limitDistance
        data.maxDistance=E.maxDistance
        data.targetName=E.targetName
        data.reverseTargetName=E.reverseTargetName
        data.useAnimationPose=E.useAnimationPose
        data.timelineAnimateClips=E.timelineAnimateClips
        data.timelineDuration=E.timelineDuration
        data.bakeAtlasesOnSave=E.bakeAtlasesOnSave
        data.volumePairs=tVolumes.copyPairs(E.volumePairs)
        data.activeVolumePair=math.max(1,math.min(#E.volumePairs,E.activeVolumePair))
        data.volumeConstraintsEnabled=E.volumeConstraintsEnabled
        data.guidePairs=tGuides.copyPairs(E.guidePairs)
        data.activeGuidePair=math.max(1,math.min(#E.guidePairs,E.activeGuidePair))
        local sourceAtlasReady=type(E.textureTransferBytes)=='string' and
            not E.actionDirty.sourceAtlas
        local destinationAtlasReady=type(E.reverseTextureTransferBytes)=='string' and
            not E.actionDirty.destinationAtlas
        local sourceAtlasPending=E.textureTransferJob~=nil or
            (textureAtlasBatch~=nil and textureAtlasBatch.source==true)
        local destinationAtlasPending=E.reverseTextureTransferJob~=nil or
            (textureAtlasBatch~=nil and textureAtlasBatch.destination==true)
        data.sourceAtlasPath=sourceAtlasReady and (E.textureTransferSavedPath or '') or ''
        data.destinationAtlasPath=destinationAtlasReady and
            (E.reverseTextureTransferSavedPath or '') or ''
        data.sourceAtlasBaked=sourceAtlasReady or sourceAtlasPending or E.bakeAtlasesOnSave
        data.destinationAtlasBaked=destinationAtlasReady or destinationAtlasPending or
            E.bakeAtlasesOnSave
        data.transitionProgress=restoring and restoring.transitionProgress or E.transitionProgress
        data.sourceMorphPreviewProgress=restoring and
            restoring.sourceMorphPreviewProgress or E.sourceMorphPreviewProgress
        data.destinationMorphPreviewProgress=restoring and
            restoring.destinationMorphPreviewProgress or E.destinationMorphPreviewProgress
        local savedCamera=E.poseComparison.active and E.poseComparison.camera or E.camera
        data.camera={fx=savedCamera.fx,fy=savedCamera.fy,fz=savedCamera.fz,
            distance=savedCamera.distance,azimuth=savedCamera.azimuth,
            elevation=savedCamera.elevation}
        data.light={enabled=E.light.enabled,
            ambientColor={r=E.light.ambientColor.r,g=E.light.ambientColor.g,
                b=E.light.ambientColor.b,a=E.light.ambientColor.a or 1},
            directionalColor={r=E.light.directionalColor.r,g=E.light.directionalColor.g,
                b=E.light.directionalColor.b,a=E.light.directionalColor.a or 1},
            directionalDirection={x=E.light.directionalDirection.x,
                y=E.light.directionalDirection.y,z=E.light.directionalDirection.z}}
        return tProject.validate(data)
    end

    local function fullPath(path)
        return tAssetPaths.normalize(mbm.getFullPath(path) or path)
    end

    local function samePath(first,second)
        first=tAssetPaths.normalize(first or '')
        second=tAssetPaths.normalize(second or '')
        if mbm.is('windows') or mbm.is('macos') then
            first,second=first:lower(),second:lower()
        end
        return first==second
    end

    local function atlasOutputConflictsWithInput(outputPath)
        for _,side in ipairs({E.source,E.destination}) do
            local texturePath=side and side.topology and side.topology.sourceTexture
            if type(texturePath)=='string' and texturePath~='' and texturePath:sub(1,1)~='#' then
                local resolved=tAssetPaths.resolve(texturePath,side.path)
                if samePath(outputPath,resolved) then return true end
            end
        end
        return false
    end

    local function saveGeneratedAtlas(isReverse,outputPath)
        local prefix=isReverse and 'reverseTextureTransfer' or 'textureTransfer'
        local dirtyKey=isReverse and 'destinationAtlas' or 'sourceAtlas'
        local exportedKey=isReverse and 'destinationAtlasExport' or 'sourceAtlasExport'
        if E.actionDirty[dirtyKey] then return true end
        local bytes=E[prefix..'Bytes']
        if type(bytes)~='string' then return true end
        local previousPath=E[prefix..'SavedPath']
        local atlasPathChanged=type(previousPath)~='string' or previousPath=='' or
            not samePath(outputPath,previousPath)
        if atlasOutputConflictsWithInput(outputPath) then
            return false,L('texture_transfer_output_input_same')
        end
        local width=E[prefix..'Width']
        local height=E[prefix..'Height']
        local writeOk,saved,saveError=dpCall(mbm.writeImagePixels,outputPath,bytes,width,height)
        if not writeOk or saved~=true then
            return false,L('texture_transfer_write_failed')..': '..tostring(saveError or saved)
        end
        E[prefix..'SavedPath']=outputPath
        if atlasPathChanged then E.runtimeTransitionDirty=true end
        E[isReverse and 'destinationAtlasExported' or 'sourceAtlasExported']=true
        E.actionDirty[exportedKey]=false
        return true
    end

    local function queueAtlasPersistence(sourceOutput,destinationOutput)
        if E.textureTransferJob then E.textureTransferPendingSavePath=sourceOutput end
        if E.reverseTextureTransferJob then
            E.reverseTextureTransferPendingSavePath=destinationOutput
        end
        local batch=textureAtlasBatch
        if not batch then return end
        if batch.source then batch.sourcePath=sourceOutput end
        if batch.destination then batch.destinationPath=destinationOutput end
    end

    local function persistProject()
        if not E.projectPath or not E.source or not E.destination then return false end
        local ok,err=dpCall(function()
            tProject.save(E.projectPath,projectData())
        end)
        if not ok then
            E.status=L('project_save_failed')..': '..tostring(err)
            return false
        end
        return true
    end

    local function runtimePreviewReady()
        return E.runtimeTransitionExported and not E.runtimeTransitionDirty and
            E.runtimeTransitionOutputPath and E.runtimeTransitionDestinationOutputPath and
            tAssetPaths.exists(E.runtimeTransitionOutputPath) and
            tAssetPaths.exists(E.runtimeTransitionDestinationOutputPath)
    end

    local function writeRuntimePreview(path,autoPlay)
        if not runtimePreviewReady() then
            E.status=L('runtime_preview_requirements')
            return false
        end
        local assetPaths,assetPathError=E.runtimeTextureSearchPaths()
        if not assetPaths then
            E.status=assetPathError or L('texture_transfer_texture_missing')
            return false
        end
        local writer=autoPlay and tRuntimePreview.writeAutoPlayPreview or
            tRuntimePreview.writeRunPreview
        local writeOk,wrote,writeError=dpCall(writer,path,
            E.runtimeTransitionOutputPath,E.runtimeTransitionDestinationOutputPath,
            E.timelineAnimateClips,assetPaths)
        if not writeOk or wrote~=true then
            E.status=L('runtime_preview_write_failed')..': '..tostring(writeError or wrote)
            return false
        end
        return true
    end

    local function runRuntimePreview()
        if not runtimePreviewReady() then
            E.status=L('runtime_preview_requirements')
            return
        end
        local path=tUtil.getTemporaryFilePath('_mesh_morph_transition_preview.lua')
        if not writeRuntimePreview(path,false) then return end
        local width,height=mbm.getSizeScreen()
        width,height=math.max(320,math.floor(width or 1280)),
            math.max(240,math.floor(height or 720))
        local started,launchError=tUtil.newInstance(width,height,width,height,path)
        if started==false then
            E.status=L('runtime_preview_launch_failed')..': '..tostring(launchError)
            return
        end
        E.status=L('runtime_preview_started')
    end

    local function saveRuntimePreviewAs()
        if not runtimePreviewReady() then
            E.status=L('runtime_preview_requirements')
            return
        end
        local suggested=tProject.suggestedPreviewPath(E.runtimeTransitionOutputPath,
            E.runtimeTransitionDestinationOutputPath)
        local path=mbm.saveFile(suggested,'lua')
        if not path or path=='' then return end
        if not writeRuntimePreview(path,true) then return end
        E.status=string.format(L('runtime_preview_saved'),path)
    end

    local function restoreRegion(side,saved)
        tRegionEditor.reset(E.regions,side)
        local region=tRegionEditor.get(E.regions,side)
        region.closed=saved.closed
        region.points={}
        for _,point in ipairs(saved.points) do
            local copy={index=point.index}
            if point.offset then
                copy.offset={x=point.offset.x,y=point.offset.y,z=point.offset.z}
            end
            region.points[#region.points+1]=copy
        end
        region.derivedVertexWeights={}
        region.geometryFingerprint=''
        region.topologySignature=''
        local owner=E[side]
        if owner and region.closed and #region.points>=3 then
            local ok,errorCode=tRegionEditor.rebuild(region,owner.topology)
            if not ok then E.status=L('region_build_failed')..': '..tostring(errorCode) end
        end
    end

    local function restoreAtlas(path,isReverse)
        if path=='' or not tAssetPaths.exists(path) then return false end
        local readOk,bytes,width,height,readError=dpCall(function()
            return mbm.readImagePixels(path,'rgba')
        end)
        if not readOk or type(bytes)~='string' or type(width)~='number' or
                type(height)~='number' or width<1 or height<1 or
                width>tTextureTransfer.MAX_IMAGE_DIMENSION or
                height>tTextureTransfer.MAX_IMAGE_DIMENSION or
                width*height>tTextureTransfer.MAX_IMAGE_PIXELS then
            E.status=L('texture_transfer_read_failed')..': '..tostring(readError or width)
            return false
        end
        local loadOk,info=dpCall(mbm.loadTexture,path)
        if not loadOk or not info then
            E.status=L('texture_transfer_preview_failed')
            return false
        end
        local prefix=isReverse and 'reverseTextureTransfer' or 'textureTransfer'
        E[prefix..'Bytes']=bytes
        E[prefix..'PreviewInfo']=info
        E[prefix..'PreviewPath']=path
        E[prefix..'SavedPath']=path
        E[prefix..'Width']=width
        E[prefix..'Height']=height
        if isReverse then
            E.actionDirty.destinationAtlas=false
            E.destinationAtlasExported=true
            E.actionDirty.destinationAtlasExport=false
        else
            E.actionDirty.sourceAtlas=false
            E.sourceAtlasExported=true
            E.actionDirty.sourceAtlasExport=false
        end
        return true
    end

    local function applyProject(data,path)
        tLang.setLanguage(data.language)
        applyMorphLightState(data.light)
        E.projectPath=path
        E.sourceTexturePath=data.sourceTexturePath or ''
        E.destinationTexturePath=data.destinationTexturePath or ''
        E.sourceSubset=math.max(1,math.min(data.sourceSubset,#E.source.subsets))
        E.destinationSubset=math.max(1,math.min(data.destinationSubset,#E.destination.subsets))
        E.skeletalAnimationIndex=1
        E.destinationSkeletalAnimationIndex=1
        if data.animationName~='' then
            for pairIndex,sourceIndex in ipairs(E.pairedSourceAnimationIndices) do
                if E.pairedAnimationNames[pairIndex]==data.animationName then
                    setPairedAnimationFromSource(sourceIndex,false)
                    break
                end
            end
        elseif #E.pairedSourceAnimationIndices>0 then
            setPairedAnimationFromSource(E.pairedSourceAnimationIndices[1],false)
        end
        local sourceDuration=E.source.skeletalAnimationDurations[E.skeletalAnimationIndex] or 0
        local destinationDuration=E.destination.skeletalAnimationDurations[
            E.destinationSkeletalAnimationIndex] or 0
        E.sourceHandoffTime=math.max(0,math.min(sourceDuration,data.sourceHandoffTime))
        E.destinationStartTime=math.max(0,math.min(destinationDuration,data.destinationStartTime))
        E.useRegions=data.useRegions
        E.limitDistance=data.limitDistance
        E.maxDistance=data.maxDistance
        E.targetName=data.targetName
        E.reverseTargetName=data.reverseTargetName
        E.sourceCarrierPath=data.forwardCarrierPath or ''
        E.destinationCarrierPath=data.reverseCarrierPath or ''
        E.sourceCarrierExported=E.sourceCarrierPath~='' and tAssetPaths.exists(E.sourceCarrierPath)
        E.destinationCarrierExported=E.destinationCarrierPath~='' and
            tAssetPaths.exists(E.destinationCarrierPath)
        E.actionDirty.sourceCarrierExport=E.sourceCarrierPath~='' and not E.sourceCarrierExported
        E.actionDirty.destinationCarrierExport=E.destinationCarrierPath~='' and
            not E.destinationCarrierExported
        E.runtimeTransitionExported=false
        E.runtimeTransitionDirty=true
        E.runtimeTransitionOutputPath=data.runtimeOutputPath~='' and
            data.runtimeOutputPath or nil
        E.runtimeTransitionDestinationOutputPath=data.runtimeDestinationOutputPath~='' and
            data.runtimeDestinationOutputPath or nil
        if E.runtimeTransitionOutputPath and E.runtimeTransitionDestinationOutputPath and
                tAssetPaths.exists(E.runtimeTransitionOutputPath) and
                tAssetPaths.exists(E.runtimeTransitionDestinationOutputPath) then
            E.runtimeTransitionExported=true
            E.runtimeTransitionDirty=not data.runtimeOutputCurrent
        end
        E.useAnimationPose=data.useAnimationPose
        E.timelineAnimateClips=data.timelineAnimateClips and E.useAnimationPose and
            #E.pairedAnimationNames>0
        E.timelineDuration=data.timelineDuration
        E.timelinePlaying=false
        E.timelineElapsed=0
        E.transitionProgress=data.transitionProgress
        E.sourceMorphPreviewProgress=data.sourceMorphPreviewProgress
        E.destinationMorphPreviewProgress=data.destinationMorphPreviewProgress
        E.bakeAtlasesOnSave=data.bakeAtlasesOnSave
        E.camera={fx=data.camera.fx,fy=data.camera.fy,fz=data.camera.fz,
            distance=data.camera.distance,azimuth=data.camera.azimuth,elevation=data.camera.elevation}
        tVolumeGizmo.endDrag(E.volumeGizmo)
        E.volumeGizmo.mode='move'
        E.volumePairs=tVolumes.copyPairs(data.volumePairs)
        E.volumeConstraintsEnabled=data.volumeConstraintsEnabled
        E.volumePairLabels={}
        for index,pair in ipairs(E.volumePairs) do
            E.volumePairLabels[index]=pair.name
        end
        E.activeVolumePair=math.max(1,math.min(#E.volumePairs,data.activeVolumePair))
        E.guidePairs=tGuides.copyPairs(data.guidePairs)
        E.guidePairLabels={}
        for index,pair in ipairs(E.guidePairs) do
            E.guidePairLabels[index]=pair.name
        end
        E.activeGuidePair=math.max(1,math.min(#E.guidePairs,data.activeGuidePair))
        E.guideArrowDrag=nil
        if E.useRegions then
            E.mappingOptionMode=1
        elseif #E.guidePairs>0 then
            E.mappingOptionMode=4
        elseif E.limitDistance then
            E.mappingOptionMode=2
        elseif #E.volumePairs>0 then
            E.mappingOptionMode=3
        else
            E.mappingOptionMode=1
        end
        E.volumeOverlayDirty=true
        refreshVolumeOverlay()
        E.animationSampleStates={}
        E.workspace=E.workspaces.source
        E.projectRestorePending=nil
        E.regionSide=1
        E.regionEditing=false
        restoreRegion('source',data.sourceRegion)
        restoreRegion('destination',data.destinationRegion)
        tRegionEditor.refreshOverlay(E.regions,{
            source=E.source.topology,destination=E.destination.topology
        })
        applyCamera()
        applyWorkspaceAnimationSamples()
        setView(1)
        -- Rebuild the saved mapping without treating project restoration as an edit.
        startMapping(true)
        startReverseMapping()
        local sourceAtlasRestored=restoreAtlas(data.sourceAtlasPath,false)
        local destinationAtlasRestored=restoreAtlas(data.destinationAtlasPath,true)
        local sourceAtlasWanted=data.sourceAtlasBaked or data.sourceAtlasPath~='' or
            data.bakeAtlasesOnSave
        local destinationAtlasWanted=data.destinationAtlasBaked or
            data.destinationAtlasPath~='' or data.bakeAtlasesOnSave
        E.projectRestorePending={
            workspace=data.workspace,
            transitionProgress=data.transitionProgress,
            sourceMorphPreviewProgress=data.sourceMorphPreviewProgress,
            destinationMorphPreviewProgress=data.destinationMorphPreviewProgress,
            bakeSourceAtlas=sourceAtlasWanted and not sourceAtlasRestored,
            bakeDestinationAtlas=destinationAtlasWanted and not destinationAtlasRestored,
            persistAtlases=sourceAtlasWanted or destinationAtlasWanted,
            atlasJobsStarted=false
        }
        E.actionDirty.sourceAtlas=sourceAtlasWanted and not sourceAtlasRestored
        E.actionDirty.destinationAtlas=destinationAtlasWanted and
            not destinationAtlasRestored
        E.sourceAtlasExported=data.sourceAtlasPath~=''
        E.destinationAtlasExported=data.destinationAtlasPath~=''
        E.actionDirty.sourceAtlasExport=E.sourceAtlasExported and not sourceAtlasRestored
        E.actionDirty.destinationAtlasExport=E.destinationAtlasExported and
            not destinationAtlasRestored
        if E.runtimeTransitionExported and
                ((sourceAtlasWanted and (not sourceAtlasRestored or data.sourceAtlasPath=='')) or
                 (destinationAtlasWanted and
                    (not destinationAtlasRestored or data.destinationAtlasPath==''))) then
            E.runtimeTransitionDirty=true
        end
        E.status=L('project_restoring')
    end

    local function updateProjectRestore()
        local pending=E.projectRestorePending
        if not pending or E.mappingJob or E.reverseMappingJob then return end
        if not E.mapping or not E.mappingStats or (E.mappingStats.matched or 0)==0 or
                not E.reverseMapping or not E.reverseMappingStats or
                (E.reverseMappingStats.matched or 0)==0 then
            E.projectRestorePending=nil
            E.status=L('project_restore_failed')
            return
        end
        if not pending.atlasJobsStarted then
            pending.atlasJobsStarted=true
            local sourceAtlas,destinationAtlas=tProject.suggestedAtlasPaths(E.projectPath)
            local sourceOutput=pending.persistAtlases and
                tAssetPaths.normalize(mbm.getFullPath(sourceAtlas) or sourceAtlas) or nil
            local destinationOutput=pending.persistAtlases and
                tAssetPaths.normalize(mbm.getFullPath(destinationAtlas) or destinationAtlas) or nil
            startTextureAtlasBatch(pending.bakeSourceAtlas,pending.bakeDestinationAtlas,
                sourceOutput,destinationOutput)
        end
        if not E.previewMesh then createPreview() end
        if not E.reversePreviewMesh then createReversePreview() end
        if not E.previewMesh or not E.reversePreviewMesh then
            E.projectRestorePending=nil
            E.status=L('project_restore_failed')
            return
        end
        if E.textureTransferJob or E.reverseTextureTransferJob then return end

        E.workspace=E.workspaces[pending.workspace] or E.workspaces.source
        E.transitionProgress=pending.transitionProgress
        E.timelineElapsed=E.transitionProgress*E.timelineDuration
        E.sourceMorphPreviewProgress=pending.sourceMorphPreviewProgress
        E.destinationMorphPreviewProgress=pending.destinationMorphPreviewProgress
        E.timelinePlaying=false
        local comparisonRestoreFailed=false
        if E.workspace==E.workspaces.morph then
            applyWorkspaceAnimationSamples()
            setView(7)
        elseif E.workspace==E.workspaces.compare then
            if #E.pairedAnimationNames>0 and setPoseComparisonLayout(true,true) then
                E.useAnimationPose=true
                applyWorkspaceAnimationSamples()
                setView(8)
            else
                E.workspace=E.workspaces.source
                applyWorkspaceAnimationSamples('source')
                setView(1)
                comparisonRestoreFailed=true
            end
        elseif E.workspace==E.workspaces.destination then
            applyWorkspaceAnimationSamples('destination')
            if E.destinationMorphPreviewProgress<1 then
                setTransitionProgress(0.5+E.destinationMorphPreviewProgress*0.5)
                setView(7)
            else
                setView(2)
            end
        elseif E.workspace==E.workspaces.atlas then
            setView(1)
        else
            applyWorkspaceAnimationSamples('source')
            if E.sourceMorphPreviewProgress>0 then
                setTransitionProgress(E.sourceMorphPreviewProgress*0.5)
                setView(7)
            else
                setView(1)
            end
        end
        E.projectRestorePending=nil
        E.status=comparisonRestoreFailed and L('pose_comparison_requirements') or
            L('project_loaded')
    end

    local function openProject()
        local path=mbm.openFile(E.projectPath or '','mmtp')
        if not path or path=='' then return end
        local loadOk,data=dpCall(tProject.load,path)
        if not loadOk or not data then
            local message=tostring(data or '')
            E.status=message:find('Unsupported mesh morph project version',1,true) and
                L('project_version_unsupported') or L('project_open_failed')
            return
        end
        if not tAssetPaths.exists(data.sourcePath) or
                not tAssetPaths.exists(data.destinationPath) then
            E.status=L('project_asset_missing')
            return
        end
        E.sourceTexturePath=data.sourceTexturePath or ''
        E.destinationTexturePath=data.destinationTexturePath or ''
        for _,texturePath in ipairs({E.sourceTexturePath,E.destinationTexturePath}) do
            if texturePath~='' and tAssetPaths.exists(texturePath) then
                mbm.addPath(tAssetPaths.directory(texturePath))
            end
        end
        if E.poseComparison.active then setPoseComparisonLayout(false) end
        E.workspace=E.workspaces.source
        setView(1)
        if not loadSide('source',data.sourcePath) or
                not loadSide('destination',data.destinationPath) then return end
        applyProject(data,tAssetPaths.normalize(mbm.getFullPath(path) or path))
    end

    local function saveProject(saveAs)
        if not E.source or not E.destination then
            E.status=L('project_meshes_required')
            return
        end
        local suggested=tProject.suggestedPath(E.source.path,E.destination.path)
        local path=not saveAs and E.projectPath or nil
        if not path then path=mbm.saveFile(E.projectPath or suggested,'mmtp') end
        if not path or path=='' then return end
        if path:lower():sub(-5)~='.mmtp' then path=path..'.mmtp' end
        path=tAssetPaths.normalize(mbm.getFullPath(path) or path)
        local previousProjectPath=E.projectPath
        E.projectPath=path
        local sourceAtlas,destinationAtlas=tProject.suggestedAtlasPaths(path)
        local sourceOutput=fullPath(sourceAtlas)
        local destinationOutput=fullPath(destinationAtlas)
        local sourceAtlasSaved,sourceAtlasError=saveGeneratedAtlas(false,sourceOutput)
        local destinationAtlasSaved,destinationAtlasError=
            saveGeneratedAtlas(true,destinationOutput)
        if not persistProject() then E.projectPath=previousProjectPath;return end
        queueAtlasPersistence(sourceOutput,destinationOutput)
        local started=false
        local hadMapping=E.mapping and E.reverseMapping and E.mappingJob==nil and
            E.reverseMappingJob==nil and E.mappingStats and
            (E.mappingStats.matched or 0)>0 and E.reverseMappingStats and
            (E.reverseMappingStats.matched or 0)>0
        local needSourceBake=E.bakeAtlasesOnSave and
            (type(E.textureTransferBytes)~='string' or E.actionDirty.sourceAtlas)
        local needDestinationBake=E.bakeAtlasesOnSave and
            (type(E.reverseTextureTransferBytes)~='string' or E.actionDirty.destinationAtlas)
        local needsBake=needSourceBake or needDestinationBake
        local bakeError
        if needsBake and hadMapping then
            started=startTextureAtlasBatch(needSourceBake,needDestinationBake,
                sourceOutput,destinationOutput)
            if not started and (textureAtlasBatch or E.textureTransferJob or
                    E.reverseTextureTransferJob) then started=true end
            if not started then bakeError=E.status end
        end
        local atlasSaveError=not sourceAtlasSaved and sourceAtlasError or
            not destinationAtlasSaved and destinationAtlasError or nil
        if atlasSaveError then
            E.status=atlasSaveError
        elseif started and bakeError then
            E.status=L('project_saved_baking_atlases_partial')
        elseif started then E.status=L('project_saved_baking_atlases')
        elseif needsBake and not hadMapping then
            E.status=L('project_saved_atlas_mapping_required')
        elseif needsBake then
            E.status=bakeError or L('project_saved')
        else
            E.status=L('project_saved')
        end
        updateStatusOverlay(true)
    end

    E.projectActions.persist=persistProject
    E.projectActions.updateRestore=updateProjectRestore
    E.projectActions.open=openProject
    E.projectActions.save=function() saveProject(false) end
    E.projectActions.saveAs=function() saveProject(true) end
    E.projectActions.canRunPreview=runtimePreviewReady
    E.projectActions.runPreview=runRuntimePreview
    E.projectActions.savePreviewAs=saveRuntimePreviewAs
end

local function drawMenuBar()
    if not tImGui.BeginMainMenuBar() then return end
    if tImGui.BeginMenu(L('project_menu')) then
        if tImGui.MenuItem(L('open_project'),'Ctrl+O') then dpCall(E.projectActions.open) end
        tImGui.BeginDisabled(not E.source or not E.destination)
        if tImGui.MenuItem(L('save_project'),'Ctrl+S') then dpCall(E.projectActions.save) end
        if tImGui.MenuItem(L('save_project_as')) then dpCall(E.projectActions.saveAs) end
        tImGui.EndDisabled()
        tImGui.Separator()
        local pressed,checked=tImGui.MenuItem(L('bake_atlases_on_save'),nil,
            E.bakeAtlasesOnSave)
        if pressed then E.bakeAtlasesOnSave=checked end
        tImGui.EndMenu()
    end
    if tImGui.BeginMenu(tLang.L('menu_run')) then
        if E.projectActions.canRunPreview and E.projectActions.canRunPreview() then
            if tImGui.MenuItem(L('runtime_preview_run'),'F5') then
                dpCall(E.projectActions.runPreview)
            end
            if tImGui.MenuItem(L('runtime_preview_save_as')) then
                dpCall(E.projectActions.savePreviewAs)
            end
        else
            tImGui.TextDisabled(L('runtime_preview_requirements'))
        end
        tImGui.EndMenu()
    end
    tLang.renderLanguageSubmenu()
    tImGui.EndMainMenuBar()
end

local function drawPanel()
    local screenWidth,screenHeight=mbm.getRealSizeScreen()
    local menuHeight=tImGui.GetMainMenuBarHeight()
    local maxWidth=math.max(360,screenWidth-300)
    local maxHeight=math.max(220,screenHeight-menuHeight-20)
    tUtil.setInitialWindowPositionLeft('MeshMorphTransition',0,0,410,maxWidth,maxHeight)
    tImGui.SetNextWindowSizeConstraints({x=math.min(360,maxWidth),y=math.min(300,maxHeight)},
        {x=maxWidth,y=maxHeight})
    local opened=tImGui.Begin(L('title')..'##mmtpMain')
    local position=tImGui.GetWindowPos()
    local size=tImGui.GetWindowSize()
    E.panelRight=(position.x or 0)+(size.x or 410)
    if opened then
        tImGui.PushItemWidth(280)
        if E.projectPath then tImGui.TextWrapped(tUtil.getShortName(E.projectPath)) end
        tImGui.BeginDisabled(E.projectRestorePending~=nil)
        drawWorkspaceTree()
        tImGui.EndDisabled()
        tImGui.Separator()
        tImGui.TextWrapped(E.status)
        tImGui.PopItemWidth()
    end
    tImGui.End()
end

local function drawCameraPanel()
    local _,screenHeight=mbm.getRealSizeScreen()
    local availableHeight=math.max(180,screenHeight-tImGui.GetMainMenuBarHeight()-
        E.timelineHeight-20)
    local windowHeight=math.min(220,availableHeight)
    tUtil.setInitialWindowPositionRight('mmtp_camera',0,0,230,280,windowHeight)
    local opened=tImGui.Begin(L('camera')..'##mmtpCamera',false,
        tImGui.Flags('ImGuiWindowFlags_NoCollapse'))
    if opened then
        if tUtil.drawOrbitGizmo(E.camera,{size=120}) then applyCamera() end
        tImGui.Separator()
        tImGui.SetNextItemWidth(190)
        local changed,distance=tImGui.DragFloat(L('camera_distance')..'##mmtpCameraDistance',
            E.camera.distance,0.05,0,0,'%.2f',0)
        if changed then
            E.camera.distance=math.max(0.05,distance)
            applyCamera()
        end
        if tImGui.Button(tLang.L('reset_camera')..'##mmtpCameraReset',{x=190,y=0}) then
            E.resetCameraView()
        end
    end
    tImGui.End()
end

local function drawLightPanel()
    local _,screenHeight=mbm.getRealSizeScreen()
    local timelineHeight=E.workspace==E.workspaces.morph and E.timelineHeight or 0
    local availableHeight=math.max(180,screenHeight-tImGui.GetMainMenuBarHeight()-
        timelineHeight-255)
    tUtil.setInitialWindowPositionRight('mmtp_light',0,235,250,300,availableHeight)
    local opened=tImGui.Begin(tLang.L('light_panel')..'##mmtpLight',false,
        tImGui.Flags('ImGuiWindowFlags_NoCollapse'))
    if opened then
        local light=E.light
        local enabled=tImGui.Checkbox(tLang.L('light_enabled')..'##mmtpLightEnabled',light.enabled)
        if enabled~=light.enabled then
            if dpCall(function() mbm.setLightEnabled('3d',enabled) end) then
                light.enabled=enabled
            end
        end
        local colorFlags=tImGui.Flags('ImGuiColorEditFlags_NoInputs')
        local changed,color=tImGui.ColorEdit4(tLang.L('ambient')..'##mmtpLightAmbient',
            light.ambientColor,colorFlags)
        if changed and dpCall(function() mbm.setAmbientLight('3d',color) end) then
            light.ambientColor=color
        end
        changed,color=tImGui.ColorEdit4(tLang.L('directional_color')..'##mmtpDirectionalColor',
            light.directionalColor,colorFlags)
        if changed and dpCall(function() mbm.setDirectionalLightColor('3d',color) end) then
            light.directionalColor=color
        end
        tImGui.Text(tLang.L('direction_label'))
        if tUtil.drawOrbitGizmo(light.orbit,{size=110}) then
            local direction=tUtil.dirFromOrbit(light.orbit)
            if dpCall(function()
                return mbm.setDirectionalLightDirection('3d',direction.x,direction.y,direction.z)
            end) then
                light.directionalDirection=direction
            end
        end
        local direction=light.directionalDirection
        tImGui.TextDisabled(string.format('x=%.3f  y=%.3f  z=%.3f',
            direction.x,direction.y,direction.z))
        if tImGui.Button(tLang.L('reset_light')..'##mmtpResetLight') then
            dpCall(function() mbm.resetLight('3d') end)
            dpCall(function() mbm.setDirectionalLightDirection('3d',-0.373,-0.635,-0.677) end)
            dpCall(function() mbm.setLightEnabled('3d',true) end)
            refreshMorphLightState()
        end
        tImGui.TextWrapped(L('light_help'))
    end
    tImGui.End()
end

function onInitScene()
    E.uiFlags.once=tImGui.Flags('ImGuiCond_Once')
    E.uiFlags.always=tImGui.Flags('ImGuiCond_Always')
    E.uiFlags.noCollapse=tImGui.Flags('ImGuiWindowFlags_NoCollapse')
    E.uiFlags.treeSelected=tImGui.Flags('ImGuiTreeNodeFlags_Selected')
    mbm.setColor(0.12, 0.12, 0.14)
    refreshMorphLightState()
    E.light.enabled=true
    applyMorphLightState(E.light)
    E.resetCameraView=function()
        E.camera.azimuth=0.45
        E.camera.elevation=0.22
        local bounds
        local function includeMesh(owner)
            if not owner or not owner.mesh or not owner.topology or
                    not owner.topology.bounds then return end
            local ok,position=dpCall(function() return owner.mesh:getPos() end)
            if not ok or type(position)~='table' then position={x=0,y=0,z=0} end
            local x,y,z=tonumber(position.x) or 0,tonumber(position.y) or 0,
                tonumber(position.z) or 0
            local meshBounds=owner.topology.bounds
            local current={
                minX=meshBounds.minX+x,maxX=meshBounds.maxX+x,
                minY=meshBounds.minY+y,maxY=meshBounds.maxY+y,
                minZ=meshBounds.minZ+z,maxZ=meshBounds.maxZ+z
            }
            if not bounds then
                bounds=current
                return
            end
            bounds.minX=math.min(bounds.minX,current.minX)
            bounds.maxX=math.max(bounds.maxX,current.maxX)
            bounds.minY=math.min(bounds.minY,current.minY)
            bounds.maxY=math.max(bounds.maxY,current.maxY)
            bounds.minZ=math.min(bounds.minZ,current.minZ)
            bounds.maxZ=math.max(bounds.maxZ,current.maxZ)
        end
        if E.poseComparison.active or E.view==7 then
            includeMesh(E.source)
            includeMesh(E.destination)
        else
            local owner=(E.view==2 or E.view==5 or E.view==6) and E.destination or E.source
            if not owner then owner=E.destination end
            includeMesh(owner)
        end
        if bounds then
            E.camera.fx=(bounds.minX+bounds.maxX)*0.5
            E.camera.fy=(bounds.minY+bounds.maxY)*0.5
            E.camera.fz=(bounds.minZ+bounds.maxZ)*0.5
            local dx=bounds.maxX-bounds.minX
            local dy=bounds.maxY-bounds.minY
            local dz=bounds.maxZ-bounds.minZ
            E.camera.distance=math.max(1,math.sqrt(dx*dx+dy*dy+dz*dz)*2)
        else
            E.camera.fx,E.camera.fy,E.camera.fz=0,0,0
            E.camera.distance=10
        end
        applyCamera()
    end
    local camera = mbm.getCamera('3d')
    camera:setFar(9999999)
    applyCamera()
    tUtil.sMessageOverlay = false
    E.lastOverlayStatus=E.status
end

function onLoop(delta)
    updateMapping()
    updateReverseMapping()
    updateWeightTransfer()
    updateTextureTransfer()
    updateReverseTextureTransfer()
    advanceTextureAtlasBatch()
    if E.projectActions and E.projectActions.updateRestore then
        E.projectActions.updateRestore()
    end
    if E.workspace==E.workspaces.morph and E.timelinePlaying then
        local previousProgress=E.transitionProgress
        E.timelineElapsed=math.min(E.timelineDuration,
            E.timelineElapsed+math.max(0,tonumber(delta) or 0))
        E.transitionProgress=E.timelineElapsed/E.timelineDuration
        local finished=E.timelineElapsed>=E.timelineDuration
        local crossedMidpoint=previousProgress<=0.5 and E.transitionProgress>0.5
        if E.timelineAnimateClips and (crossedMidpoint or finished) then
            if not syncTimelineSkeletalAnimation(E.transitionProgress,not finished) then
                E.timelinePlaying=false
                E.status=L('timeline_animation_failed')
            end
        end
        setView(7)
        if finished then E.timelinePlaying=false end
    end
    drawMenuBar()
    drawPanel()
    drawCameraPanel()
    drawLightPanel()
    updateVolumeGizmo()
    drawTimelineWindow()
    updateStatusOverlay()
    tUtil.showOverlayMessage()
end

function onKeyDown(key)
    if key==mbm.getKeyCode('ESC') and E.guideArrowDrag then
        cancelGuideArrowDrag()
        return
    end
    if key==mbm.getKeyCode('ESC') and E.volumeGizmo.drag then
        local drag=E.volumeGizmo.drag
        local box=volumeGizmoBoxForDrag(drag)
        local changed=tVolumeGizmo.cancelDrag(E.volumeGizmo,box)
        if changed then
            E.volumeOverlayDirty=true
            if not drag.mappingInvalidated then clearCorrespondence() end
            refreshVolumeOverlay()
            updateVolumeGizmo()
        end
        return
    end
    if key==mbm.getKeyCode('F5') then
        if not tImGui.IsAnyItemActive() and E.projectActions and E.projectActions.runPreview then
            dpCall(E.projectActions.runPreview)
        end
        return
    end
    if key==mbm.getKeyCode('control') then
        E.controlDown=true
        return
    end
    if not E.controlDown or tImGui.IsAnyItemActive() then return end
    if key==mbm.getKeyCode('O') then
        dpCall(E.projectActions.open)
    elseif key==mbm.getKeyCode('S') then
        dpCall(E.projectActions.save)
    end
end

function onKeyUp(key)
    if key==mbm.getKeyCode('control') then E.controlDown=false end
end

function onTouchDown(key, x, y)
    if tImGui.GetWantCaptureMouse() then return end
    if E.mappingOptionMode==1 and E.useRegions and E.regionEditing then
        if key==0 and E.view==E.regionSide then
            local side=E.regionSide==2 and 'destination' or 'source'
            local owner=E[side]
            local ok,ox,oy,oz,dx,dy,dz=dpCall(mbm.getPickRay,x,y)
            if ok and ox and dx then
                local added,errorCode=tRegionEditor.addPoint(tRegionEditor.get(E.regions,side),
                    owner.topology,{x=ox,y=oy,z=oz},{x=dx,y=dy,z=dz})
                if added then
                    clearCorrespondence()
                    tRegionEditor.refreshOverlay(E.regions,{
                        source=E.source.topology,destination=E.destination.topology
                    })
                    setView(E.view)
                    E.status=L('region_point_added')
                else
                    E.status=L('region_point_failed')..': '..tostring(errorCode)
                end
            end
            return
        end
        if key==1 then E.cameraPan={x=x,y=y} end
        return
    end
    if key==0 and E.mappingOptionMode==2 and E.distancePreview.picking then
        local side=activeDistancePreviewSide()
        local owner=side and E[side] or nil
        E.distancePreview.picking=false
        if not side or not owner or E.useAnimationPose or not E.limitDistance then
            E.status=L('distance_preview_pick_failed')
            refreshDistancePreview()
            return
        end
        local rayOk,ox,oy,oz,dx,dy,dz=dpCall(mbm.getPickRay,x,y)
        local vertex
        if rayOk and ox and dx then
            local hit=tTopology.intersectRaySurface(owner.topology,
                {x=ox,y=oy,z=oz},{x=dx,y=dy,z=dz})
            vertex=tTopology.nearestVertexOnSurfaceHit(owner.topology,hit)
        end
        if not vertex then
            E.status=L('distance_preview_pick_failed')
            refreshDistancePreview()
            return
        end
        E.distancePreview.side=side
        E.distancePreview.vertexIndex=vertex.index
        E.distancePreview.point=vertex.point
        refreshDistancePreview(true)
        E.status=string.format(L('distance_preview_sample_fmt'),
            vertex.index,E.maxDistance)
        return
    end
    if key==0 then
        local arrowSide=activeDistancePreviewSide()
        local guide=activeGuideArrow(arrowSide)
        if guide and beginGuideArrowDrag(arrowSide,guide,x,y) then return end
        local side,box=activeVolumeGizmoBox()
        local boxEditMode=E.volumeGizmo.mode=='move' or E.volumeGizmo.mode=='rotate' or
            E.volumeGizmo.mode=='size'
        if boxEditMode and box and tVolumeGizmo.beginDrag(E.volumeGizmo,box,x,y) then
            E.volumeGizmo.drag.side=side
            E.volumeGizmo.drag.kind=E.mappingOptionMode==4 and 'guide' or 'volume'
            E.volumeGizmo.drag.pairIndex=E.mappingOptionMode==4 and E.activeGuidePair or
                E.activeVolumePair
            return
        end
    end
    if key==0 then
        E.cameraDrag={x=x,y=y}
    elseif key==1 then
        E.cameraPan={x=x,y=y}
    end
end

function onTouchMove(key, x, y)
    if E.guideArrowDrag then
        updateGuideArrowDrag(x,y)
        return
    end
    local drag=E.volumeGizmo.drag
    if drag then
        local box=volumeGizmoBoxForDrag(drag)
        local changed=tVolumeGizmo.moveDrag(E.volumeGizmo,box,x,y)
        if changed then
            E.volumeOverlayDirty=true
            if not drag.mappingInvalidated then
                drag.mappingInvalidated=true
                clearCorrespondence()
            end
            refreshVolumeOverlay()
            updateVolumeGizmo()
        end
        return
    end
    if E.cameraDrag then
        local dx, dy = x - E.cameraDrag.x, y - E.cameraDrag.y
        E.cameraDrag.x, E.cameraDrag.y = x, y
        E.camera.azimuth = E.camera.azimuth + dx * 0.006
        E.camera.elevation = math.max(-1.45, math.min(1.45, E.camera.elevation + dy * 0.006))
        applyCamera()
    elseif E.cameraPan then
        local dx, dy = x - E.cameraPan.x, y - E.cameraPan.y
        E.cameraPan.x, E.cameraPan.y = x, y
        local scale = E.camera.distance * 0.002
        E.camera.fx = E.camera.fx + dx * scale
        E.camera.fy = E.camera.fy + dy * scale
        applyCamera()
    end
end

function onTouchUp(key)
    if key==0 then E.guideArrowDrag=nil end
    if key == 0 then tVolumeGizmo.endDrag(E.volumeGizmo) end
    if key==0 then E.cameraDrag=nil end
    if key==1 then E.cameraPan=nil end
end

function onTouchZoom(zoom)
    if tImGui.IsAnyWindowHovered() then return end
    E.camera.distance = math.max(0.01, E.camera.distance * (zoom > 0 and 0.9 or 1.1))
    applyCamera()
end

function onEndScene()
    clearCorrespondence()
    E.guideArrowDrag=nil
    clearDistancePreview()
    tRegionEditor.destroy(E.regions)
    tVolumeGizmo.destroy(E.volumeGizmo)
    for _,side in ipairs({'source','destination'}) do
        local object=E.volumeOverlayLines[side]
        if object then object:destroy(); E.volumeOverlayLines[side]=nil end
        object=E.volumeOverlayFaces[side]
        if object then object:destroy(); E.volumeOverlayFaces[side]=nil end
        object=E.guideOverlayLines[side]
        if object then object:destroy(); E.guideOverlayLines[side]=nil end
        object=E.guideArrowHandleLines[side]
        if object then object:destroy(); E.guideArrowHandleLines[side]=nil end
    end
    if E.source then releaseRuntimeMesh(E.source.mesh); E.source = nil end
    if E.destination then releaseRuntimeMesh(E.destination.mesh); E.destination = nil end
end
