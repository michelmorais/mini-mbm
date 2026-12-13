/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation the    |
| rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to        |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|-----------------------------------------------------------------------------------------------------------------------*/

#ifndef MESH_MORPH_TRANSITION_RUNTIME_LUA_H
#define MESH_MORPH_TRANSITION_RUNTIME_LUA_H

namespace mesh_morph_transition_scheduler_detail
{
    static const char runtimeModuleLua[] =
R"mmt_runtime_lua(
--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

    Runtime coordinator embedded in the mesh_morph_transition_scheduler plugin.
]]--

local autoScheduler = ...
if type(autoScheduler) ~= 'table' or type(autoScheduler.track) ~= 'function' or
        type(autoScheduler.untrack) ~= 'function' then
    error('mesh_morph_transition_scheduler_internal_api_invalid')
end

local M = {}

local function schedulerAction(controller, action)
    if not controller.autoUpdate then return true end
    local ok, result = pcall(autoScheduler[action], controller)
    if not ok then return false, tostring(result) end
    if result ~= true then return false, 'automatic_scheduler_' .. action .. '_failed' end
    return true
end

local function normalize(path)
    path = path:gsub('\\', '/')
    local root = path:match('^%a:/') or (path:sub(1, 2) == '//' and '//') or
        (path:sub(1, 1) == '/' and '/') or ''
    local parts = {}
    for part in path:sub(#root + 1):gmatch('[^/]+') do
        if part == '..' and #parts > 0 and parts[#parts] ~= '..' then
            table.remove(parts)
        elseif part ~= '.' and (part ~= '..' or root == '') then
            parts[#parts + 1] = part
        end
    end
    local result = root .. table.concat(parts, '/')
    return result ~= '' and result or '.'
end

local function isAbsolute(path)
    return path:sub(1, 1) == '/' or path:match('^%a:/') ~= nil
end

local function directory(path)
    local dir = normalize(path):match('^(.*)/[^/]*$')
    if dir == '' then return '/' end
    if dir and dir:match('^%a:$') then return dir .. '/' end
    return dir or '.'
end

local function resolve(path, sourcePath)
    if not path or path == '' then return '' end
    local sourceFull = mbm.getFullPath(sourcePath) or sourcePath
    local full = isAbsolute(path) and path or directory(sourceFull) .. '/' .. path
    return normalize(mbm.getFullPath(full) or full)
end

local function loadMesh(path, renderType)
    local fullPath = mbm.getFullPath(path) or path
    local assetDirectory = directory(fullPath)
    if assetDirectory ~= '.' then mbm.addPath(assetDirectory) end
    local object = mesh:new(renderType or '3d')
    if not object:load(fullPath) then
        object:destroy()
        return nil, 'could_not_load_mesh: ' .. fullPath
    end
    object.visible = false
    object:stopSkeletalAnimation()
    return object
end

local function applyTexture(object, targetName, path)
    if not path or path == '' then return true end
    return object:setMorphTextureBlend(targetName, path)
end

local function copyTransform(source, object)
    if not source or not object then return end
    object:setPos(source)
    object:setAngle(source)
    object:setScale(source)
end

local function setCurrentNativeObject(controller, object)
    if not controller.current then return end
    rawset(controller.current, 1, object and rawget(object, 1) or nil)
end

local function setVisible(controller, active)
    local visible = controller.userVisible ~= false
    if controller.pairedMeshMode then
        controller.source.visible = visible and (active == 'source' or active == 'forward')
        controller.destination.visible = visible and (active == 'reverse' or active == 'destination')
    else
        controller.source.visible = visible and active == 'source'
        controller.forward.visible = visible and active == 'forward'
        controller.reverse.visible = visible and active == 'reverse'
        controller.destination.visible = visible and active == 'destination'
    end
    controller.active = active
    local proxyObject = active == 'source' and controller.source or
        active == 'forward' and controller.forward or
        active == 'reverse' and controller.reverse or
        active == 'destination' and controller.destination or nil
    setCurrentNativeObject(controller, proxyObject)
end

local function activeObject(controller, progress)
    if not controller then return nil, nil end
    if controller.destinationTaken and controller.destination then
        return controller.destination, 'destination'
    end
    if not controller.objects then return nil, nil end
    if progress <= 0 then return controller.source, 'source' end
    if progress >= 1 then return controller.destination, 'destination' end
    if progress < controller.info.crossoverProgress then
        return controller.forward, 'forward'
    end
    return controller.reverse, 'reverse'
end

local mirroredTransformMethods = {setPos = true, setAngle = true, setScale = true}
local mirroredTransformProperties = {
    x = true, y = true, z = true,
    sx = true, sy = true, sz = true,
    ax = true, ay = true, az = true
}

local function createCurrentProxy(controller)
    local proxy = {}
    local methods = {}
    local meta = {}
    meta.__index = function(_, key)
        if key == 'destroy' then
            if not methods.destroy then
                methods.destroy = function() return M.destroy(controller) end
            end
            return methods.destroy
        end
        local object = activeObject(controller, controller.progress)
        if not object then return nil end
        local value = object[key]
        if type(value) ~= 'function' then return value end
        if methods[key] then return methods[key] end
        methods[key] = function(_, ...)
            local current = activeObject(controller, controller.progress)
            if not current then return false, 'transition_destroyed' end
            local method = current[key]
            if type(method) ~= 'function' then return nil end
            if mirroredTransformMethods[key] and controller.objects then
                local results = table.pack(method(current, ...))
                for _, other in ipairs(controller.objects) do
                    if other ~= current and type(other[key]) == 'function' then
                        other[key](other, ...)
                    end
                end
                return table.unpack(results, 1, results.n)
            end
            return method(current, ...)
        end
        return methods[key]
    end
    meta.__newindex = function(_, key, value)
        if key == 'visible' then
            controller.userVisible = value ~= false
            if controller.objects then setVisible(controller, controller.active) end
            return
        end
        local object = activeObject(controller, controller.progress)
        if not object then return end
        object[key] = value
        if mirroredTransformProperties[key] and controller.objects then
            for _, other in ipairs(controller.objects) do
                if other ~= object then other[key] = value end
            end
        end
    end
    meta.__pairs = function()
        local object = activeObject(controller, controller.progress)
        if object then return pairs(object) end
        return next, {}, nil
    end
    meta.__metatable = 'mesh_morph_transition_current'
    return setmetatable(proxy, meta)
end

local function pairedMetadataMatches(first, second, firstPath, secondPath)
    local fields = {
        'name', 'forwardTargetName', 'reverseTargetName',
        'sourceAnimationName', 'destinationAnimationName',
        'crossoverProgress', 'defaultDuration', 'sourceHandoffTime',
        'destinationStartTime'
    }
    if not first.pairedMeshMode or not second.pairedMeshMode then return false end
    for _, field in ipairs(fields) do
        if first[field] ~= second[field] then return false end
    end
    if resolve(first.forwardTextureAtlasPath, firstPath) ~=
            resolve(second.forwardTextureAtlasPath, secondPath) or
            resolve(first.reverseTextureAtlasPath, firstPath) ~=
            resolve(second.reverseTextureAtlasPath, secondPath) then
        return false
    end
    return true
end

local function syncMorph(controller, progress)
    local forwardWeight = progress > 0 and math.min(progress,
        controller.info.crossoverProgress) or 0
    local reverseWeight = progress >= controller.info.crossoverProgress and
        math.max(0, 1 - progress) or 0
    if controller.forwardWeight ~= forwardWeight then
        if not controller.forward:setMorphWeight(controller.info.forwardTargetName, forwardWeight) then
            return false, 'forward_morph_target_missing'
        end
        controller.forwardWeight = forwardWeight
    end
    if controller.reverseWeight ~= reverseWeight then
        if not controller.reverse:setMorphWeight(controller.info.reverseTargetName, reverseWeight) then
            return false, 'reverse_morph_target_missing'
        end
        controller.reverseWeight = reverseWeight
    end
    local _, active = activeObject(controller, progress)
    if controller.active ~= active then
        setVisible(controller, active)
    end
    local activeMesh = activeObject(controller, progress)
    if activeMesh ~= controller.source then copyTransform(controller.source, activeMesh) end
    return true
end

local function findAnimation(object, clipName)
    if not clipName or clipName == '' then return nil end
    for index = 1, object:getTotalSkeletalAnimations() do
        if object:getSkeletalAnimationName(index) == clipName then
            return object:getSkeletalAnimationDuration(index)
        end
    end
    return nil
end

local function stopAnimations(controller)
    if not controller.objects then return end
    for _, object in ipairs(controller.objects) do
        object:stopSkeletalAnimation()
        object:setSkeletalAnimationPlaybackSpeed(1)
    end
    controller.animationSegment = nil
end

local function finishTransitionAnimation(controller)
    stopAnimations(controller)
    if controller.animateClips then
        local destination = controller.destination
        if not destination:playSkeletalAnimation(controller.info.destinationAnimationName) or
                not destination:seekSkeletalAnimation(controller.destinationDuration) or
                not destination:pauseSkeletalAnimation() then
            return false
        end
    end
    controller.animationSegment = 'completed'
    return true
end

local function startPair(controller, side, startTime, playbackSpeed)
    local info = controller.info
    local clipName = side == 'source' and info.sourceAnimationName or info.destinationAnimationName
    local first, second
    if side == 'source' then
        first, second = controller.source, controller.forward
    else
        first, second = controller.reverse, controller.destination
    end
    local pair = first == second and {first} or {first, second}
    for _, object in ipairs(pair) do
        object:stopSkeletalAnimation()
        if not object:playSkeletalAnimation(clipName) or
                not object:seekSkeletalAnimation(startTime) or
                not object:setSkeletalAnimationPlaybackSpeed(playbackSpeed) then
            return false
        end
    end
    controller.animationSegment = side
    return true
end

local function sampledClipTime(controller, progress, side)
    local info = controller.info
    if side == 'source' then
        local localProgress = math.max(0, math.min(1,
            progress / info.crossoverProgress))
        return info.sourceHandoffTime * localProgress
    end
    local localProgress = math.max(0, math.min(1,
        (progress - info.crossoverProgress) / (1 - info.crossoverProgress)))
    return info.destinationStartTime +
        (controller.destinationDuration - info.destinationStartTime) * localProgress
end

local function configurePlayingSegment(controller, progress)
    local side = progress < controller.info.crossoverProgress and 'source' or 'destination'
    if controller.animationSegment == side then return true end
    if side == 'destination' then
        controller.source:stopSkeletalAnimation()
        controller.forward:stopSkeletalAnimation()
    else
        controller.reverse:stopSkeletalAnimation()
        controller.destination:stopSkeletalAnimation()
    end
    local info = controller.info
    local remainingDuration = side == 'source'
        and controller.duration * (info.crossoverProgress - progress)
        or controller.duration * (1 - progress)
    if remainingDuration <= 0 then return false end
    local startTime = sampledClipTime(controller, progress, side)
    local clipDuration = side == 'source' and controller.sourceDuration or
        controller.destinationDuration
    local endTime = side == 'source' and info.sourceHandoffTime or clipDuration
    local speed = math.max(0, (endTime - startTime) / remainingDuration)
    return startPair(controller, side, startTime, speed)
end

local function destroyObjects(controller)
    if not controller.objects then return end
    for _, object in ipairs(controller.objects) do
        if object then
            object:clearMorphTextureBlend()
            object.visible = false
            object:destroy()
        end
    end
    controller.objects = nil
end

function M.new(sourcePath, destinationPathOrRenderType, renderTypeOrOptions, options)
    if type(sourcePath) ~= 'string' or sourcePath == '' then
        return nil, 'source_msh_path_required'
    end
    local pairedMeshMode = type(destinationPathOrRenderType) == 'string' and
        type(renderTypeOrOptions) == 'string'
    local destinationPath
    local renderType
    if pairedMeshMode then
        destinationPath = destinationPathOrRenderType
        renderType = renderTypeOrOptions
    else
        renderType = destinationPathOrRenderType
        if type(renderType) == 'table' and renderTypeOrOptions == nil then
            options = renderType
            renderType = options.renderType
        elseif type(renderTypeOrOptions) == 'table' and options == nil then
            options = renderTypeOrOptions
        end
    end
    if pairedMeshMode and destinationPath == '' then
        return nil, 'destination_msh_path_required'
    end
    options = options or {}
    if type(options) ~= 'table' or (options.autoUpdate ~= nil and
            type(options.autoUpdate) ~= 'boolean') then
        return nil, 'invalid_transition_options'
    end
    local autoUpdate = options.autoUpdate ~= false
    local source, sourceError = loadMesh(sourcePath, renderType)
    if not source then return nil, sourceError end
    local info = source:getMorphTransitionInfo()
    if type(info) ~= 'table' then
        source:destroy()
        return nil, 'source_msh_has_no_transition_descriptor'
    end

    local forward, reverse, destination
    local forwardError, reverseError, destinationError
    local forwardAtlas, reverseAtlas
    if pairedMeshMode then
        destination, destinationError = loadMesh(destinationPath, renderType)
        if not destination then source:destroy(); return nil, destinationError end
        local destinationInfo = destination:getMorphTransitionInfo()
        if type(destinationInfo) ~= 'table' or not pairedMetadataMatches(
                info, destinationInfo, sourcePath, destinationPath) then
            source:destroy(); destination:destroy()
            return nil, 'paired_transition_metadata_mismatch'
        end
        if info.pairedMeshMode ~= true then
            source:destroy(); destination:destroy()
            return nil, 'msh_pair_was_not_exported_for_transition'
        end
        forward, reverse = source, destination
        forwardAtlas = resolve(info.forwardTextureAtlasPath, sourcePath)
        reverseAtlas = resolve(info.reverseTextureAtlasPath, destinationPath)
    else
        if info.pairedMeshMode then
            source:destroy()
            return nil, 'paired_transition_requires_destination_path'
        end
        local resolved = {
            forward = resolve(info.forwardCarrierPath, sourcePath),
            reverse = resolve(info.reverseCarrierPath, sourcePath),
            destination = resolve(info.destinationPath, sourcePath),
            forwardAtlas = resolve(info.forwardTextureAtlasPath, sourcePath),
            reverseAtlas = resolve(info.reverseTextureAtlasPath, sourcePath)
        }
        forward, forwardError = loadMesh(resolved.forward, renderType)
        if not forward then source:destroy(); return nil, forwardError end
        reverse, reverseError = loadMesh(resolved.reverse, renderType)
        if not reverse then
            source:destroy(); forward:destroy()
            return nil, reverseError
        end
        destination, destinationError = loadMesh(resolved.destination, renderType)
        if not destination then
            source:destroy(); forward:destroy(); reverse:destroy()
            return nil, destinationError
        end
        forwardAtlas = resolved.forwardAtlas
        reverseAtlas = resolved.reverseAtlas
    end

    local objects
    if pairedMeshMode then
        objects = {source, destination}
    else
        objects = {source, forward, reverse, destination}
    end
    if not applyTexture(forward, info.forwardTargetName, forwardAtlas) or
            not applyTexture(reverse, info.reverseTargetName, reverseAtlas) then
        for _, object in ipairs(objects) do
            object:clearMorphTextureBlend()
            object:destroy()
        end
        return nil, 'could_not_load_transition_texture_atlas'
    end
    if not forward:setMorphWeight(info.forwardTargetName, 0) or
            not reverse:setMorphWeight(info.reverseTargetName, 0) then
        for _, object in ipairs(objects) do object:clearMorphTextureBlend(); object:destroy() end
        return nil, 'transition_morph_target_missing'
    end

    local sourceDuration = findAnimation(source, info.sourceAnimationName)
    local forwardDuration = findAnimation(forward, info.sourceAnimationName)
    local destinationDuration = findAnimation(destination, info.destinationAnimationName)
    local reverseDuration = findAnimation(reverse, info.destinationAnimationName)
    local hasAnimations = info.sourceAnimationName ~= '' and
        info.destinationAnimationName ~= ''
    if hasAnimations and (not sourceDuration or not forwardDuration or
            not destinationDuration or not reverseDuration) then
        for _, object in ipairs(objects) do object:clearMorphTextureBlend(); object:destroy() end
        return nil, 'transition_animation_clip_missing'
    end
    if hasAnimations and (math.abs(sourceDuration - forwardDuration) > 0.0001 or
            math.abs(destinationDuration - reverseDuration) > 0.0001) then
        for _, object in ipairs(objects) do object:clearMorphTextureBlend(); object:destroy() end
        return nil, 'transition_animation_duration_mismatch'
    end
    if hasAnimations and (info.sourceHandoffTime > sourceDuration or
            info.destinationStartTime > destinationDuration) then
        for _, object in ipairs(objects) do object:clearMorphTextureBlend(); object:destroy() end
        return nil, 'transition_animation_time_out_of_range'
    end

    local controller = {
        info = info,
        source = source,
        forward = forward,
        reverse = reverse,
        destination = destination,
        objects = objects,
        pairedMeshMode = pairedMeshMode,
        duration = info.defaultDuration,
        elapsed = 0,
        progress = 0,
        playing = false,
        animateClips = hasAnimations,
        animationSegment = nil,
        forwardWeight = nil,
        reverseWeight = nil,
        autoUpdate = autoUpdate,
        lastError = nil,
        onComplete = nil,
        completionNotified = false,
        userVisible = true,
        sourceDuration = sourceDuration or 0,
        destinationDuration = destinationDuration or 0
    }
    controller.current = createCurrentProxy(controller)
    setVisible(controller, 'source')
    return setmetatable(controller, {__index = M})
end

function M.setProgress(controller, progress)
    if not controller or not controller.objects then return false, 'transition_destroyed' end
    if controller.destinationTaken then return false, 'transition_handed_off' end
    if type(progress) ~= 'number' or progress ~= progress or
            progress == math.huge or progress == -math.huge then
        return false, 'invalid_progress'
    end
    progress = math.max(0, math.min(1, progress))
    local untracked, untrackError = schedulerAction(controller, 'untrack')
    if not untracked then return false, untrackError end
    controller.playing = false
    for _, object in ipairs(controller.objects) do object:pauseSkeletalAnimation() end
    controller.animationSegment = nil
    controller.progress = progress
    controller.elapsed = progress * controller.duration
    local ok, err = syncMorph(controller, progress)
    if not ok then return false, err end
    return true
end

function M.seek(controller, progress, animateClips)
    local ok, err = M.setProgress(controller, progress)
    if not ok then return false, err end
    progress = controller.progress
    if animateClips == false or not controller.animateClips then
        stopAnimations(controller)
        return true
    end
    local side = progress < controller.info.crossoverProgress and 'source' or 'destination'
    local clipName = side == 'source' and controller.info.sourceAnimationName or
        controller.info.destinationAnimationName
    local object = activeObject(controller, progress)
    local time = sampledClipTime(controller, progress, side)
    object:stopSkeletalAnimation()
    if not object:playSkeletalAnimation(clipName) or
            not object:seekSkeletalAnimation(time) or
            not object:pauseSkeletalAnimation() then
        return false, 'could_not_seek_transition_animation'
    end
    return true
end

function M.play(controller, duration, animateClips)
    if not controller or not controller.objects then return false, 'transition_destroyed' end
    if controller.destinationTaken then return false, 'transition_handed_off' end
    duration = duration or controller.info.defaultDuration
    if type(duration) ~= 'number' or duration ~= duration or duration <= 0 or
            duration == math.huge then
        return false, 'invalid_duration'
    end
    controller.duration = duration
    controller.elapsed = 0
    controller.progress = 0
    controller.lastError = nil
    controller.completionError = nil
    controller.completionNotified = false
    controller.playing = true
    controller.animateClips = animateClips ~= false and
        controller.info.sourceAnimationName ~= '' and
        controller.info.destinationAnimationName ~= ''
    local ok, err = syncMorph(controller, 0)
    if not ok then controller.playing = false; return false, err end
    stopAnimations(controller)
    if controller.animateClips and not configurePlayingSegment(controller, 0) then
        controller.playing = false
        return false, 'could_not_start_transition_animation'
    end
    local tracked, trackError = schedulerAction(controller, 'track')
    if not tracked then
        controller.playing = false
        stopAnimations(controller)
        return false, trackError
    end
    return true
end

function M.pause(controller)
    if not controller or not controller.objects or controller.destinationTaken then return false end
    local untracked, untrackError = schedulerAction(controller, 'untrack')
    if not untracked then return false, untrackError end
    controller.playing = false
    for _, object in ipairs(controller.objects) do object:pauseSkeletalAnimation() end
    return true
end

function M.resume(controller)
    if not controller or not controller.objects then return false, 'transition_destroyed' end
    if controller.destinationTaken then return false, 'transition_handed_off' end
    if controller.progress >= 1 then return false, 'transition_complete' end
    if controller.playing then return true end
    controller.playing = true
    if controller.animateClips then
        local side = controller.progress < controller.info.crossoverProgress and 'source' or
            'destination'
        if controller.animationSegment == side then
            local first, second
            if side == 'source' then
                first, second = controller.source, controller.forward
            else
                first, second = controller.reverse, controller.destination
            end
            local pair = first == second and {first} or {first, second}
            for _, object in ipairs(pair) do
                if not object:resumeSkeletalAnimation() then
                    controller.playing = false
                    return false, 'could_not_resume_transition_animation'
                end
            end
        elseif not configurePlayingSegment(controller, controller.progress) then
            controller.playing = false
            return false, 'could_not_start_transition_animation'
        end
    end
    local tracked, trackError = schedulerAction(controller, 'track')
    if not tracked then
        controller.playing = false
        for _, object in ipairs(controller.objects) do object:pauseSkeletalAnimation() end
        return false, trackError
    end
    return true
end

local function advance(controller, delta)
    if not controller or not controller.objects then return false, 'transition_destroyed' end
    if controller.destinationTaken then return false, 'transition_handed_off' end
    if not controller.playing then return true end
    if type(delta) ~= 'number' or delta ~= delta or delta < 0 or delta == math.huge then
        return false, 'invalid_delta'
    end
    controller.elapsed = math.min(controller.duration, controller.elapsed + delta)
    controller.progress = controller.elapsed / controller.duration
    if controller.progress >= 1 then
        if not finishTransitionAnimation(controller) then
            controller.playing = false
            return false, 'could_not_finish_transition_animation'
        end
    elseif controller.animateClips then
        local configured
        configured = configurePlayingSegment(controller, controller.progress)
        if not configured then
            controller.playing = false
            return false, 'could_not_start_transition_animation'
        end
    end
    local ok, err = syncMorph(controller, controller.progress)
    if not ok then controller.playing = false; return false, err end
    if controller.progress >= 1 then
        controller.playing = false
        if controller.onComplete and not controller.completionNotified then
            controller.completionNotified = true
            local callbackOk, callbackError = pcall(controller.onComplete,
                controller.destination, controller.current, controller)
            if not callbackOk then
                controller.completionError = tostring(callbackError)
            end
        end
    end
    return true
end

function M.update(controller, delta)
    if controller and controller.autoUpdate then
        return false, 'transition_uses_engine_auto_update'
    end
    return advance(controller, delta)
end

function M.__engineAutoUpdate(controller, delta)
    if not controller or not controller.autoUpdate or not controller.playing then
        return false
    end
    local ok, err = advance(controller, delta)
    if not ok then
        controller.lastError = err
        controller.playing = false
        return false, err
    end
    return controller.playing, nil
end

function M.getLastError(controller)
    return controller and controller.lastError or nil
end

function M.getCompletionError(controller)
    return controller and controller.completionError or nil
end

function M.setOnComplete(controller, callback)
    if not controller or not controller.objects then return false, 'transition_destroyed' end
    if callback ~= nil and type(callback) ~= 'function' then
        return false, 'completion_callback_must_be_function'
    end
    controller.onComplete = callback
    controller.completionError = nil
    if callback and not controller.playing and controller.progress >= 1 and
            not controller.completionNotified then
        controller.completionNotified = true
        local ok, err = pcall(callback, controller.destination, controller.current, controller)
        if not ok then controller.completionError = tostring(err) end
    end
    return true
end

function M.getProgress(controller)
    return controller and controller.progress or 0
end

function M.isPlaying(controller)
    return controller ~= nil and controller.playing == true
end

function M.getActiveMesh(controller)
    if not controller or not controller.objects then return nil end
    return activeObject(controller, controller.progress)
end

function M.getCurrentMesh(controller)
    if not controller then return nil end
    return controller.current
end

function M.takeDestination(controller)
    if not controller or not controller.objects then return nil, 'transition_destroyed' end
    if controller.destinationTaken then return nil, 'destination_already_taken' end
    if controller.playing or controller.progress < 1 then return nil, 'transition_not_complete' end
    for index, object in ipairs(controller.objects) do
        if object == controller.destination then
            table.remove(controller.objects, index)
            break
        end
    end
    controller.destinationTaken = true
    setCurrentNativeObject(controller, controller.destination)
    return controller.destination
end

function M.destroy(controller)
    if not controller then return end
    schedulerAction(controller, 'untrack')
    controller.playing = false
    local destinationTaken = controller.destinationTaken == true
    setCurrentNativeObject(controller, destinationTaken and controller.destination or nil)
    stopAnimations(controller)
    destroyObjects(controller)
    controller.source = nil
    controller.forward = nil
    controller.reverse = nil
    if not destinationTaken then controller.destination = nil end
end

return M
)mmt_runtime_lua";
}

#endif // !MESH_MORPH_TRANSITION_RUNTIME_LUA_H
