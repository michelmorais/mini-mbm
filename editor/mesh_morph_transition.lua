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
local tAssetPaths = require 'editor_asset_paths'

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
    textureTransferBytes = nil,
    textureTransferSourcePath = nil,
    textureTransferDestinationPath = nil,
    textureTransferStats = nil,
    textureTransferWidth = 0,
    textureTransferHeight = 0,
    reverseTextureTransferJob = nil,
    reverseTextureTransferPreviewInfo = nil,
    reverseTextureTransferPreviewPath = nil,
    reverseTextureTransferBytes = nil,
    reverseTextureTransferCarrierPath = nil,
    reverseTextureTransferTargetPath = nil,
    reverseTextureTransferStats = nil,
    reverseTextureTransferWidth = 0,
    reverseTextureTransferHeight = 0,
    skeletalAnimationIndex = 1,
    destinationSkeletalAnimationIndex = 1,
    pairedAnimationNames = {},
    pairedSourceAnimationIndices = {},
    pairedDestinationAnimationIndices = {},
    pairedDestinationBySource = {},
    sourceHandoffTime = 0,
    destinationStartTime = 0,
    status = '',
    targetName = 'morph_to_destination',
    reverseTargetName = 'morph_to_source',
    sourceSubset = 1,
    destinationSubset = 1,
    useRegions = false,
    regionSide = 1,
    regionEditing = false,
    regions = tRegionEditor.new(),
    sourceRegionWeights = nil,
    destinationRegionWeights = nil,
    limitDistance = false,
    maxDistance = 1,
    morphWeight = 0,
    reverseMorphWeight = 0.5,
    transitionProgress = 0.5,
    view = 1,
    camera = {fx = 0, fy = 0, fz = 0, distance = 10, azimuth = 0.45, elevation = 0.22},
    cameraDrag = nil,
    cameraPan = nil
}

local function L(key)
    return tLang.L('mmt_' .. key)
end

local function releaseRuntimeMesh(object)
    if not object then return end
    object.alwaysRender = false
    dpCall(function() object:destroy() end)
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

local function setView(index)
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
    local transitionForward=index==7 and progress>0 and progress<=0.5
    local transitionReverse=index==7 and progress>0.5 and progress<1
    if E.source and E.source.mesh then E.source.mesh.visible = index == 1 or transitionSource end
    if E.destination and E.destination.mesh then
        E.destination.mesh.visible = index == 2 or transitionDestination
    end
    if E.previewMesh then E.previewMesh.visible = index == 3 or transitionForward end
    if E.carrierApproxMesh then E.carrierApproxMesh.visible = index == 4 end
    if E.exactEndpointMesh then E.exactEndpointMesh.visible = index == 5 end
    if E.reversePreviewMesh then
        E.reversePreviewMesh.visible = index == 6 or transitionReverse
    end
    local regionSide = E.useRegions and (index == 1 and 'source' or index == 2 and 'destination') or nil
    tRegionEditor.setVisible(E.regions, regionSide)
end

local function clearPreview()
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
    if E.view == 3 or E.view==7 then setView(1) end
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
    E.midpointPosesFrozen=false
    if E.view==6 then setView(E.previewMesh and 3 or E.destination and 2 or 1)
    elseif E.view==7 then setView(E.source and 1 or E.destination and 2 or 1) end
end

local function clearTextureTransfer()
    E.textureTransferJob=nil
    E.textureTransferBytes=nil
    E.textureTransferSourcePath=nil
    E.textureTransferDestinationPath=nil
    E.textureTransferStats=nil
    E.textureTransferWidth=0
    E.textureTransferHeight=0
    if E.previewMesh then
        dpCall(function() return E.previewMesh:clearMorphTextureBlend() end)
    end
    if E.textureTransferPreviewInfo then
        dpCall(function() E.textureTransferPreviewInfo:release() end)
        E.textureTransferPreviewInfo=nil
    end
    if E.textureTransferPreviewPath then
        os.remove(E.textureTransferPreviewPath)
        E.textureTransferPreviewPath=nil
    end
end

local function clearReverseTextureTransfer()
    E.reverseTextureTransferJob=nil
    E.reverseTextureTransferBytes=nil
    E.reverseTextureTransferCarrierPath=nil
    E.reverseTextureTransferTargetPath=nil
    E.reverseTextureTransferStats=nil
    E.reverseTextureTransferWidth=0
    E.reverseTextureTransferHeight=0
    if E.reversePreviewMesh then
        dpCall(function() return E.reversePreviewMesh:clearMorphTextureBlend() end)
    end
    if E.reverseTextureTransferPreviewInfo then
        dpCall(function() E.reverseTextureTransferPreviewInfo:release() end)
        E.reverseTextureTransferPreviewInfo=nil
    end
    if E.reverseTextureTransferPreviewPath then
        os.remove(E.reverseTextureTransferPreviewPath)
        E.reverseTextureTransferPreviewPath=nil
    end
end

local function clearCorrespondence()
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

local function loadSide(side)
    local current = E[side]
    local path = mbm.openFile(current and current.path or '', '*.msh')
    if not path or path == '' then return end
    local directory = path:match('^(.*)[/\\][^/\\]+$')
    if directory then mbm.addPath(directory) end

    local debugMesh = meshDebug:new()
    local debugOk, debugLoaded = dpCall(function() return debugMesh:load(path) end)
    if not debugOk or debugLoaded ~= true then
        debugMesh = nil
        E.status = L('load_failed')
        return
    end
    local topologyOk, topology = dpCall(tTopology.inspect, debugMesh)
    if not topologyOk or not topology or not topology.bounds or #topology.triangles == 0 then
        debugMesh = nil
        E.status = L('mesh_invalid')
        return
    end

    local runtimeMesh = mesh:new('3d')
    local loadOk, loaded = dpCall(function() return runtimeMesh:load(path) end)
    if not loadOk or loaded == false then
        releaseRuntimeMesh(runtimeMesh)
        debugMesh = nil
        E.status = L('load_failed')
        return
    end
    dpCall(function() runtimeMesh:stopSkeletalAnimation() end)
    runtimeMesh.alwaysRender = true
    runtimeMesh.visible = false

    if E[side] then
        releaseRuntimeMesh(E[side].mesh)
        E[side] = nil
    end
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
    setView(side == 'source' and 1 or E.view)
    E.status = string.format(L(side .. '_loaded_fmt'), path)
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

local function startMapping()
    if not E.source or not E.destination then return end
    clearCorrespondence()
    local sourceRegionWeights,destinationRegionWeights
    if E.useRegions then
        local sourceStatus,destinationStatus
        sourceRegionWeights,sourceStatus=tRegionEditor.copyWeights(E.regions.source,E.source.topology)
        destinationRegionWeights,destinationStatus=tRegionEditor.copyWeights(
            E.regions.destination,E.destination.topology)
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
        E.status = L('surface_index_failed') .. ': ' .. tostring(indexError)
        return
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
    local job, jobError = tCorrespondence.newMappingJob(E.source.topology, surfaceIndex, options)
    if not job then
        E.status = L('mapping_failed') .. ': ' .. tostring(jobError)
        return
    end
    E.surfaceIndex = surfaceIndex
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
        E.status = string.format(L('mapping_done_fmt'), stats.matched, stats.eligible, stats.unmatched)
    else
        E.status = string.format(L('mapping_progress_fmt'), math.floor(progress * 100),
            stats.matched, stats.eligible)
    end
end

local function startReverseMapping()
    if not E.source or not E.destination then return end
    if E.reverseMappingJob and not E.reverseMappingJob.done then
        tCorrespondence.cancelMapping(E.reverseMappingJob)
    end
    E.reverseMappingJob=nil
    E.reverseMapping=nil
    E.reverseMappingStats=nil
    E.reverseSurfaceIndex=nil
    clearReversePreview()
    clearReverseTextureTransfer()

    local sourceRegionWeights,destinationRegionWeights
    if E.useRegions then
        local sourceStatus,destinationStatus
        sourceRegionWeights,sourceStatus=tRegionEditor.copyWeights(E.regions.source,E.source.topology)
        destinationRegionWeights,destinationStatus=tRegionEditor.copyWeights(
            E.regions.destination,E.destination.topology)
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
        E.status=L('reverse_surface_index_failed')..': '..tostring(indexError)
        return
    end

    local carrierSubset=E.destinationSubset
    local function includeDestinationVertex(vertexIndex)
        if destinationRegionWeights and not destinationRegionWeights[vertexIndex] then return false end
        if carrierSubset==1 then return true end
        local ref=E.destination.topology.refs[vertexIndex]
        return ref and ref.subset==carrierSubset-1
    end
    local job,jobError=tCorrespondence.newMappingJob(E.destination.topology,surfaceIndex,{
        includeSourceVertex=includeDestinationVertex,
        maxDistance=E.limitDistance and E.maxDistance or math.huge
    })
    if not job then
        E.status=L('reverse_mapping_failed')..': '..tostring(jobError)
        return
    end
    E.reverseSurfaceIndex=surfaceIndex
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

local function buildReverseCandidate()
    local name=E.reverseTargetName:match('^%s*(.-)%s*$')
    if name=='' then return nil,L('reverse_target_name_required') end
    local original=E.destination and E.destination.debug
    if not original then return nil,L('reverse_mapping_required') end
    local existingCount=original:getTotalMorphTargets()
    for index=1,existingCount do
        if original:getMorphTargetName(index)==name then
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
    local existingCount = original:getTotalMorphTargets()
    for index = 1, existingCount do
        if original:getMorphTargetName(index) == name then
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

local function loadTextureTransferImage(side)
    local texturePath=side and side.topology and side.topology.sourceTexture
    if type(texturePath)~='string' or texturePath=='' or texturePath:sub(1,1)=='#' then
        return nil,nil,L('texture_transfer_texture_required')
    end
    local resolved=tAssetPaths.resolve(texturePath,side.path)
    if not tAssetPaths.exists(resolved) then
        return nil,nil,L('texture_transfer_texture_missing')..': '..resolved
    end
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

local function startTextureTransfer()
    clearTextureTransfer()
    if not E.source or not E.destination or not E.mapping then
        E.status=L('texture_transfer_mapping_required')
        return
    end
    local sourceImage,sourcePath,sourceError=loadTextureTransferImage(E.source)
    if not sourceImage then
        E.status=sourceError or L('texture_transfer_read_failed')
        return
    end
    local destinationImage,destinationPath,destinationError=loadTextureTransferImage(E.destination)
    if not destinationImage then
        E.status=destinationError or L('texture_transfer_read_failed')
        return
    end
    local createOk,job,jobError=dpCall(tTextureTransfer.newJob,E.source.topology,
        E.destination.topology,E.surfaceIndex,E.mapping,
        E.useRegions and E.sourceRegionWeights or nil,
        E.sourceSubset,sourceImage,destinationImage)
    if not createOk then
        E.status=L('texture_transfer_start_failed')
        return
    end
    if not job then
        E.status=L('texture_transfer_start_failed')..': '..tostring(jobError)
        return
    end
    E.textureTransferJob=job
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
        E.status=L('texture_transfer_failed')
        return
    end
    if errorCode then
        E.textureTransferJob=nil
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
    E.status=string.format(L('texture_transfer_done_fmt'),stats.triangles,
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
    E.status=string.format(L('texture_transfer_export_done_fmt'),outputPath)
end

local function startReverseTextureTransfer()
    clearReverseTextureTransfer()
    if not E.source or not E.destination or not E.reverseMapping or not E.reverseSurfaceIndex then
        E.status=L('reverse_texture_transfer_mapping_required')
        return
    end
    local carrierImage,carrierPath,carrierError=loadTextureTransferImage(E.destination)
    if not carrierImage then
        E.status=carrierError or L('texture_transfer_read_failed')
        return
    end
    local targetImage,targetPath,targetError=loadTextureTransferImage(E.source)
    if not targetImage then
        E.status=targetError or L('texture_transfer_read_failed')
        return
    end
    local createOk,job,jobError=dpCall(tTextureTransfer.newJob,E.destination.topology,
        E.source.topology,E.reverseSurfaceIndex,E.reverseMapping,
        E.useRegions and E.destinationRegionWeights or nil,
        E.destinationSubset,carrierImage,targetImage)
    if not createOk then
        E.status=L('reverse_texture_transfer_start_failed')
        return
    end
    if not job then
        E.status=L('reverse_texture_transfer_start_failed')..': '..tostring(jobError)
        return
    end
    E.reverseTextureTransferJob=job
    E.reverseTextureTransferCarrierPath=carrierPath
    E.reverseTextureTransferTargetPath=targetPath
    E.status=L('reverse_texture_transfer_started')
end

local function updateReverseTextureTransfer()
    local job=E.reverseTextureTransferJob
    if not job then return end
    local rowBudget=math.max(1,math.floor(4096/job.width))
    local callOk,done,progress,stats,errorCode=dpCall(tTextureTransfer.step,job,rowBudget)
    if not callOk then
        E.reverseTextureTransferJob=nil
        E.status=L('reverse_texture_transfer_failed')
        return
    end
    if errorCode then
        E.reverseTextureTransferJob=nil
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
    E.status=string.format(L('reverse_texture_transfer_done_fmt'),stats.triangles,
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
    local preview=mesh:new('3d')
    local loadOk,loaded=dpCall(function() return preview:load(tempPath) end)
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
    local preview = mesh:new('3d')
    local loadOk, loaded = dpCall(function() return preview:load(tempPath) end)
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
    setView(3)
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
    local preview=mesh:new('3d')
    local loadOk,loaded=dpCall(function() return preview:load(tempPath) end)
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
    setView(6)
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
    E.status = string.format(L('export_done_fmt'), outputPath)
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
    local preview=mesh:new('3d')
    local loadOk,loaded=dpCall(function() return preview:load(tempPath) end)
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

local function drawRegionControls()
    local previousUseRegions=E.useRegions
    local useRegions=tImGui.Checkbox(L('use_regions')..'##mmtpUseRegions',previousUseRegions)
    if useRegions~=previousUseRegions then
        E.useRegions=useRegions
        E.regionEditing=false
        clearCorrespondence()
        setView(E.view)
    end
    if not E.useRegions then return end
    if not E.source or not E.destination then
        tImGui.TextWrapped(L('regions_need_both'))
        return
    end

    local sideChanged,regionSide=tImGui.Combo(L('region_side')..'##mmtpRegionSide',E.regionSide,
        {L('region_source'),L('region_destination')})
    if sideChanged then
        E.regionSide=regionSide
        E.regionEditing=false
        setView(regionSide)
    end
    local side=E.regionSide==2 and 'destination' or 'source'
    local owner=E[side]
    local region=tRegionEditor.get(E.regions,side)
    local previousEditing=E.regionEditing
    local editing=tImGui.Checkbox(L('region_editing')..'##mmtpRegionEditing',previousEditing)
    if editing~=previousEditing then
        E.regionEditing=editing
        if editing then setView(E.regionSide) end
    end
    tImGui.TextWrapped(L('region_help'))
    local pointCount=#(region.points or {})
    local weightCount=#(region.derivedVertexWeights or {})
    tImGui.Text(string.format(L('region_counts_fmt'),pointCount,weightCount))
    local status=tRegionEditor.status(region,owner.topology)
    tImGui.Text(L('region_status')..': '..L('region_status_'..status))

    tImGui.BeginDisabled(pointCount<3 or region.closed)
    if tImGui.Button(L('region_close')..'##mmtpRegionClose') then
        local ok,errorCode=tRegionEditor.close(region)
        if ok then
            E.regionEditing=false
            clearCorrespondence()
            tRegionEditor.refreshOverlay(E.regions,{
                source=E.source.topology,destination=E.destination.topology
            })
            setView(E.view)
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
        setView(E.view)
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
        setView(E.view)
    end
    tImGui.EndDisabled()
    tImGui.BeginDisabled(not region.closed or pointCount<3)
    if tImGui.Button(L('region_build_mask')..'##mmtpRegionBuild') then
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

local function drawPanel()
    tUtil.setInitialWindowPositionLeft('MeshMorphTransition', 0, 25, 410)
    local opened = tImGui.Begin(L('title') .. '##mmtpMain')
    if opened then
        if tImGui.Button(L('load_source') .. '##mmtpSource') then loadSide('source') end
        tImGui.SameLine()
        tImGui.TextWrapped(E.source and E.source.path or L('not_loaded'))
        tImGui.Text(L('source_info') .. ': ' .. describeMesh(E.source and E.source.topology))

        if tImGui.Button(L('load_destination') .. '##mmtpDestination') then loadSide('destination') end
        tImGui.SameLine()
        tImGui.TextWrapped(E.destination and E.destination.path or L('not_loaded'))
        tImGui.Text(L('destination_info') .. ': ' .. describeMesh(E.destination and E.destination.topology))

        tImGui.Separator()
        tImGui.TextWrapped(L('alignment_note'))
        drawViewportControls()
        if E.source and E.destination then
            local sourceChanged, sourceSubset = tImGui.Combo(L('source_subset') .. '##mmtpSourceSubset',
                E.sourceSubset, E.source.subsets)
            if sourceChanged then
                E.sourceSubset = sourceSubset
                clearCorrespondence()
            end
            local destinationChanged, destinationSubset = tImGui.Combo(
                L('destination_subset') .. '##mmtpDestinationSubset', E.destinationSubset,
                E.destination.subsets)
            if destinationChanged then
                E.destinationSubset = destinationSubset
                clearCorrespondence()
            end
            drawRegionControls()
            local previousLimitDistance=E.limitDistance
            local limited=tImGui.Checkbox(L('limit_distance')..'##mmtpLimitDistance',
                previousLimitDistance)
            if limited~=previousLimitDistance then
                E.limitDistance = limited
                clearCorrespondence()
            end
            if E.limitDistance then
                local maxExtent = 1
                for _, side in ipairs({E.source, E.destination}) do
                    local b = side.topology.bounds
                    maxExtent = math.max(maxExtent, b.maxX - b.minX, b.maxY - b.minY, b.maxZ - b.minZ)
                end
                local changed, value = tImGui.SliderFloat(L('max_distance') .. '##mmtpMaxDistance',
                    E.maxDistance, 0, maxExtent * 2, '%.4f')
                if changed then
                    E.maxDistance = value
                    clearCorrespondence()
                end
            end
            if E.mappingJob then
                if tImGui.Button(L('cancel_mapping') .. '##mmtpCancel') then
                    tCorrespondence.cancelMapping(E.mappingJob)
                    updateMapping()
                end
            else
                local canMap = E.surfaceIndex ~= nil
                tImGui.BeginDisabled(canMap)
                if tImGui.Button(L('compute_mapping') .. '##mmtpMap') then startMapping() end
                tImGui.EndDisabled()
            end
        end

        if E.mapping then
            if E.mappingStats then
                local stats = E.mappingStats
                tImGui.Text(string.format(L('mapping_done_fmt'), stats.matched,
                    stats.eligible, stats.unmatched))
                tImGui.Text(string.format(L('mapping_distances_fmt'), stats.meanDistance,
                    stats.rmsDistance, stats.p95Distance, stats.maxDistance))
            end
            local changed, name = tImGui.InputText(L('target_name') .. '##mmtpTargetName', E.targetName)
            if changed then
                E.targetName = name
                clearPreview()
            end
            if tImGui.Button(L('create_preview') .. '##mmtpPreview') then createPreview() end
            tImGui.SameLine()
            if tImGui.Button(L('export_msh') .. '##mmtpExport') then exportCandidate() end
            local weightChanged, weight = tImGui.SliderFloat(L('morph_weight') .. '##mmtpWeight',
                E.morphWeight, 0, 1, '%.3f')
            if weightChanged then
                E.morphWeight = weight
                if E.previewMesh then
                    local ok, result = dpCall(function()
                        return E.previewMesh:setMorphWeight(E.previewTargetName, E.morphWeight)
                    end)
                    if not ok or result ~= true then E.status = L('preview_weight_failed') end
                end
            end
            tImGui.Separator()
            if tImGui.Button(L('preview_carrier_approx')..'##mmtpPreviewCarrierApprox') then
                createCarrierApproxPreview()
            end
            if tImGui.Button(L('export_carrier_approx')..'##mmtpExportCarrierApprox') then
                exportCarrierApproximation()
            end
            tImGui.TextWrapped(L('carrier_approx_note'))
            tImGui.Separator()
            tImGui.Text(L('texture_transfer_section'))
            if E.textureTransferJob then
                if tImGui.Button(L('cancel_texture_transfer')..'##mmtpCancelTextureTransfer') then
                    clearTextureTransfer()
                    E.status=L('texture_transfer_cancelled')
                end
                local job=E.textureTransferJob
                tImGui.Text(string.format(L('texture_transfer_progress_fmt'),
                    math.floor(job.nextRow/job.height*100),job.stats.coveredPixels))
            else
                tImGui.BeginDisabled(not E.mapping)
                if tImGui.Button(L('bake_texture_transfer')..'##mmtpBakeTextureTransfer') then
                    startTextureTransfer()
                end
                tImGui.EndDisabled()
            end
            if E.textureTransferPreviewInfo then
                tImGui.Text(string.format(L('texture_transfer_dimensions_fmt'),
                    E.textureTransferWidth,E.textureTransferHeight))
                local imageScale=math.min(350/E.textureTransferWidth,350/E.textureTransferHeight)
                local imageWidth=E.textureTransferWidth*imageScale
                local imageHeight=E.textureTransferHeight*imageScale
                tImGui.Image(E.textureTransferPreviewInfo,{x=imageWidth,y=imageHeight})
                if tImGui.Button(L('export_texture_transfer')..'##mmtpExportTextureTransfer') then
                    exportTextureTransfer()
                end
            end
            tImGui.TextWrapped(L('texture_transfer_note'))
        end

        if E.source and E.destination then
            tImGui.Separator()
            tImGui.Text(L('reverse_carrier_section'))
            if E.reverseMappingJob then
                if tImGui.Button(L('cancel_reverse_mapping')..'##mmtpCancelReverseMapping') then
                    tCorrespondence.cancelMapping(E.reverseMappingJob)
                    updateReverseMapping()
                end
                local job=E.reverseMappingJob
                tImGui.Text(string.format(L('reverse_mapping_progress_fmt'),
                    math.floor((job.nextVertex-1)/math.max(1,job.totalVertices)*100),
                    job.stats.matched,job.stats.eligible))
            else
                if tImGui.Button(L('compute_reverse_mapping')..'##mmtpReverseMap') then
                    startReverseMapping()
                end
            end
            if E.reverseMappingStats and not E.reverseMappingJob then
                local stats=E.reverseMappingStats
                tImGui.Text(string.format(L('reverse_mapping_done_fmt'),
                    stats.matched,stats.eligible,stats.unmatched))
                tImGui.Text(string.format(L('mapping_distances_fmt'),stats.meanDistance,
                    stats.rmsDistance,stats.p95Distance,stats.maxDistance))
            end
            local nameChanged,name=tImGui.InputText(
                L('reverse_target_name')..'##mmtpReverseTargetName',E.reverseTargetName)
            if nameChanged then
                E.reverseTargetName=name
                clearReversePreview()
            end
            tImGui.BeginDisabled(not E.reverseMapping or E.reverseMappingJob~=nil)
            if tImGui.Button(L('preview_reverse_carrier')..'##mmtpPreviewReverse') then
                createReversePreview()
            end
            tImGui.SameLine()
            if tImGui.Button(L('export_reverse_carrier')..'##mmtpExportReverse') then
                exportReverseCarrier()
            end
            tImGui.EndDisabled()
            local reverseWeightChanged,reverseWeight=tImGui.SliderFloat(
                L('reverse_morph_weight')..'##mmtpReverseMorphWeight',E.reverseMorphWeight,0,1,'%.3f')
            if reverseWeightChanged then
                E.reverseMorphWeight=reverseWeight
                if E.reversePreviewMesh and E.reversePreviewTargetName then
                    local ok,result=dpCall(function()
                        return E.reversePreviewMesh:setMorphWeight(
                            E.reversePreviewTargetName,E.reverseMorphWeight)
                    end)
                    if not ok or result~=true then E.status=L('preview_weight_failed') end
                end
            end
            tImGui.TextWrapped(L('reverse_carrier_note'))
            tImGui.Separator()
            tImGui.Text(L('reverse_texture_transfer_section'))
            if E.reverseTextureTransferJob then
                if tImGui.Button(L('cancel_reverse_texture_transfer')..
                        '##mmtpCancelReverseTextureTransfer') then
                    clearReverseTextureTransfer()
                    E.status=L('reverse_texture_transfer_cancelled')
                end
                local job=E.reverseTextureTransferJob
                tImGui.Text(string.format(L('reverse_texture_transfer_progress_fmt'),
                    math.floor(job.nextRow/job.height*100),job.stats.coveredPixels))
            else
                tImGui.BeginDisabled(not E.reverseMapping)
                if tImGui.Button(L('bake_reverse_texture_transfer')..
                        '##mmtpBakeReverseTextureTransfer') then
                    startReverseTextureTransfer()
                end
                tImGui.EndDisabled()
            end
            if E.reverseTextureTransferPreviewInfo then
                tImGui.Text(string.format(L('texture_transfer_dimensions_fmt'),
                    E.reverseTextureTransferWidth,E.reverseTextureTransferHeight))
                local imageScale=math.min(350/E.reverseTextureTransferWidth,
                    350/E.reverseTextureTransferHeight)
                tImGui.Image(E.reverseTextureTransferPreviewInfo,{
                    x=E.reverseTextureTransferWidth*imageScale,
                    y=E.reverseTextureTransferHeight*imageScale})
                if tImGui.Button(L('export_reverse_texture_transfer')..
                        '##mmtpExportReverseTextureTransfer') then
                    exportReverseTextureTransfer()
                end
            end
            tImGui.TextWrapped(L('reverse_texture_transfer_note'))
        end

        if E.source and E.destination then
            tImGui.Separator()
            tImGui.Text(L('exact_endpoint_section'))
            if E.weightTransferJob then
                if tImGui.Button(L('cancel_weight_transfer')..'##mmtpCancelWeightTransfer') then
                    tCorrespondence.cancelMapping(E.weightTransferJob)
                    updateWeightTransfer()
                end
            else
                if tImGui.Button(L('compute_weight_transfer')..'##mmtpComputeWeightTransfer') then
                    startWeightTransfer()
                end
            end
            if E.weightTransferStats and not E.weightTransferJob then
                local stats=E.weightTransferStats
                if stats.unmatched==0 then
                    tImGui.Text(string.format(L('weight_transfer_summary_fmt'),stats.mapped,
                        stats.total,stats.meanDistance or 0,stats.p95Distance or 0))
                else
                    tImGui.Text(string.format(L('weight_transfer_incomplete_fmt'),stats.mapped,
                        stats.total,stats.unmatched))
                end
            end
            tImGui.BeginDisabled(not E.weightTransferEdits or E.weightTransferJob~=nil)
            if tImGui.Button(L('preview_exact_endpoint')..'##mmtpPreviewExactEndpoint') then
                createExactEndpointPreview()
            end
            if tImGui.Button(L('export_exact_endpoint')..'##mmtpExportExactEndpoint') then
                exportExactEndpoint()
            end
            tImGui.EndDisabled()
            tImGui.TextWrapped(L('exact_endpoint_note'))
            if E.previewMesh and E.exactEndpointMesh then
                local canHandoff=E.view==3 and E.previewAnimationPlaying and E.morphWeight>=1.0
                tImGui.BeginDisabled(not canHandoff)
                if tImGui.Button(L('handoff_to_exact_endpoint')..'##mmtpHandoffEndpoint') then
                    handoffToExactEndpoint()
                end
                tImGui.EndDisabled()
                if not canHandoff then tImGui.TextWrapped(L('handoff_requirements')) end
            end
        end
        drawPreviewAnimationControls()

        if E.previewMesh or E.reversePreviewMesh then
            tImGui.Separator()
            tImGui.Text(L('midpoint_pose_section'))
            tImGui.BeginDisabled(not E.previewMesh or not E.reversePreviewMesh or
                #E.pairedAnimationNames==0)
            if E.midpointPosesFrozen then
                if tImGui.Button(L('resume_midpoint_clips')..'##mmtpResumeMidpointClips') then
                    resumeMidpointPoseSamples()
                end
            elseif tImGui.Button(L('apply_midpoint_poses')..'##mmtpApplyMidpointPoses') then
                applyMidpointPoseSamples()
            end
            tImGui.EndDisabled()
            tImGui.TextWrapped(L('midpoint_pose_note'))
        end

        tImGui.Separator()
        tImGui.TextWrapped(E.status)
        tImGui.TextWrapped(L('method_note'))
    end
    tImGui.End()
end

function onInitScene()
    mbm.setColor(0.12, 0.12, 0.14)
    local camera = mbm.getCamera('3d')
    camera:setFar(9999999)
    applyCamera()
    tUtil.sMessageOverlay = false
end

function onLoop(delta)
    updateMapping()
    updateReverseMapping()
    updateWeightTransfer()
    updateTextureTransfer()
    updateReverseTextureTransfer()
    drawPanel()
end

function onTouchDown(key, x, y)
    if tImGui.GetWantCaptureMouse() then return end
    if E.useRegions and E.regionEditing then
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
        if key==2 then E.cameraPan={x=x,y=y} end
        return
    end
    if key == 0 or key == 1 then E.cameraDrag = {x = x, y = y} end
    if key == 2 then E.cameraPan = {x = x, y = y} end
end

function onTouchMove(key, x, y)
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
        E.camera.fx = E.camera.fx - dx * scale
        E.camera.fy = E.camera.fy + dy * scale
        applyCamera()
    end
end

function onTouchUp(key)
    if key == 0 or key == 1 then E.cameraDrag = nil end
    if key == 2 then E.cameraPan = nil end
end

function onTouchZoom(zoom)
    if tImGui.IsAnyWindowHovered() then return end
    E.camera.distance = math.max(0.01, E.camera.distance * (zoom > 0 and 0.9 or 1.1))
    applyCamera()
end

function onEndScene()
    clearCorrespondence()
    tRegionEditor.destroy(E.regions)
    if E.source then releaseRuntimeMesh(E.source.mesh); E.source = nil end
    if E.destination then releaseRuntimeMesh(E.destination.mesh); E.destination = nil end
end
