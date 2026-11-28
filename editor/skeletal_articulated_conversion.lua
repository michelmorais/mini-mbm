--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,           |
| and to permit persons to whom the Software is furnished to do so, subject to the following conditions:                |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Articulated-to-skeletal conversion helpers for the Skeletal Animation Editor.

   The runtime already evaluates articulated interpolation, pivot transforms, parent
   hierarchy, and channel blending. This module samples that evaluated pose and writes
   it into canonical skeletal authoring data. Keeping the conversion here avoids adding
   more top-level locals to the large editor script.
]]--

local M = {}
local EPSILON = 0.000001

local function call(object, method, ...)
    if not object or type(object[method]) ~= 'function' then
        return false, 'missing_api:' .. tostring(method)
    end
    local arguments = {...}
    local result = table.pack(pcall(function()
        return object[method](object, table.unpack(arguments))
    end))
    if not result[1] then return false, nil, tostring(result[2]) end
    return true, table.unpack(result, 2, result.n)
end

local function finite(value)
    return type(value) == 'number' and value == value and value < math.huge and value > -math.huge
end

local function vector(value, defaultX, defaultY, defaultZ)
    value = type(value) == 'table' and value or {}
    return {x=tonumber(value.x) or defaultX, y=tonumber(value.y) or defaultY,
        z=tonumber(value.z) or defaultZ}
end

local function quaternion(value)
    value = type(value) == 'table' and value or {}
    local q = {x=tonumber(value.x) or 0, y=tonumber(value.y) or 0,
        z=tonumber(value.z) or 0, w=tonumber(value.w) or 1}
    local length = math.sqrt(q.x*q.x + q.y*q.y + q.z*q.z + q.w*q.w)
    if length <= EPSILON then return nil end
    q.x, q.y, q.z, q.w = q.x/length, q.y/length, q.z/length, q.w/length
    return q
end

local function addTime(times, value)
    if not finite(value) then return end
    for _, current in ipairs(times) do
        if math.abs(current - value) <= 0.00001 then return end
    end
    times[#times + 1] = value
end

local function sortTimes(times)
    table.sort(times)
    if #times == 0 or math.abs(times[1]) > 0.00001 then
        table.insert(times, 1, 0)
    else
        times[1] = 0
    end
end

local function updateBounds(bounds, vertex)
    local x, y, z = tonumber(vertex.x), tonumber(vertex.y), tonumber(vertex.z)
    if not finite(x) or not finite(y) or not finite(z) then return false end
    bounds.minX, bounds.maxX = math.min(bounds.minX, x), math.max(bounds.maxX, x)
    bounds.minY, bounds.maxY = math.min(bounds.minY, y), math.max(bounds.maxY, y)
    bounds.minZ, bounds.maxZ = math.min(bounds.minZ, z), math.max(bounds.maxZ, z)
    return true
end

local function partRadiusAndLength(bounds)
    local dx = math.max(0, bounds.maxX - bounds.minX)
    local dy = math.max(0, bounds.maxY - bounds.minY)
    local dz = math.max(0, bounds.maxZ - bounds.minZ)
    local extent = math.max(dx, dy, dz)
    return math.max(extent * 0.025, 0.001), math.max(extent * 0.5, 0.01)
end

local function sourceKeyParameters(part, clip, time)
    local tracks = part.tracks and part.tracks[clip.index]
    if type(tracks) ~= 'table' then return 0, 0.25, 0.25, 0.75, 0.75 end
    for _, track in ipairs(tracks) do
        for _, key in ipairs(track.keys or {}) do
            if math.abs((key.time or 0) - time) <= 0.00001 then
                local bezier = key.bezier or {}
                return key.easing or 0, bezier.x1 or 0.25, bezier.y1 or 0.25,
                    bezier.x2 or 0.75, bezier.y2 or 0.75
            end
        end
    end
    return 0, 0.25, 0.25, 0.75, 0.75
end

local function invalid(result, code)
    result.errors[#result.errors + 1] = code
    result.valid = false
end

function M.inspect(meshDebug)
    local result = {version=1, valid=true, parts={}, clips={}, errors={}, warnings={},
        hasSkeleton=false, hasWeights=false, skeletonBoneCount=0, skeletalClipCount=0,
        skeletalClipNames={}}
    if not meshDebug then
        invalid(result, 'no_mesh')
        return result
    end

    local okPartCount, partCount = call(meshDebug, 'getTotalArticulatedParts')
    if not okPartCount then
        invalid(result, 'part_api')
        return result
    end
    local subsetOwners, names, partById = {}, {}, {}
    for index = 1, tonumber(partCount) or 0 do
        local ok, partId, frame, subset, name, px, py, pz, qx, qy, qz, qw, parentPartId =
            call(meshDebug, 'getArticulatedPart', index)
        if not ok or partId == nil then
            invalid(result, 'part_read')
            break
        end
        if type(name) ~= 'string' or name == '' or names[name] then
            invalid(result, 'duplicate_part_name')
        end
        names[name] = true
        if tonumber(frame) ~= 1 then invalid(result, 'frame_not_supported') end
        if subsetOwners[subset] then invalid(result, 'subset_shared') end
        local okVertexCount, vertexCount = call(meshDebug, 'getTotalVertex', 1, subset)
        if not okVertexCount or (tonumber(vertexCount) or 0) <= 0 then
            invalid(result, 'part_has_no_vertices')
            vertexCount = 0
        end
        local bounds = {minX=math.huge, minY=math.huge, minZ=math.huge,
            maxX=-math.huge, maxY=-math.huge, maxZ=-math.huge}
        if vertexCount > 0 then
            local okVertices, vertices = call(meshDebug, 'getVertex', 1, subset, 1, vertexCount)
            if not okVertices or type(vertices) ~= 'table' then
                invalid(result, 'vertex_read')
            else
                for _, vertex in ipairs(vertices) do
                    if not updateBounds(bounds, vertex) then invalid(result, 'nonfinite_vertex') end
                end
            end
        end
        if bounds.minX == math.huge then
            bounds.minX, bounds.minY, bounds.minZ = 0, 0, 0
            bounds.maxX, bounds.maxY, bounds.maxZ = 1, 1, 1
        end
        local radius, length = partRadiusAndLength(bounds)
        local part = {index=index, id=partId, frame=frame, subset=subset, name=name,
            pivot={x=tonumber(px) or 0, y=tonumber(py) or 0, z=tonumber(pz) or 0},
            pivotRotation=quaternion({x=qx,y=qy,z=qz,w=qw}), parentId=parentPartId or 0,
            vertexCount=tonumber(vertexCount) or 0, bounds=bounds, radius=radius, length=length,
            tracks={}}
        result.parts[#result.parts + 1] = part
        subsetOwners[subset] = part
        partById[partId] = part
    end

    local okBind, bindReport = call(meshDebug, 'getSkeletonBindReport', false)
    if okBind and type(bindReport) == 'table' and bindReport.canonical == true then
        result.hasSkeleton = true
        result.skeletonBoneCount = #(bindReport.bones or {})
    end
    local okWeights, hasWeights = call(meshDebug, 'hasSkeletalVertexWeights')
    result.hasWeights = okWeights and hasWeights == true
    if result.hasWeights then
        result.warnings[#result.warnings + 1] = 'existing_weights_replace'
    end

    local okClipCount, clipCount = call(meshDebug, 'getTotalArticulatedAnimations')
    if not okClipCount then
        invalid(result, 'clip_api')
        return result
    end
    for index = 1, tonumber(clipCount) or 0 do
        local ok, name, duration, speed, priority, loop, blendMode =
            call(meshDebug, 'getArticulatedAnimation', index)
        if not ok or type(name) ~= 'string' then
            invalid(result, 'clip_read')
            break
        end
        local clip = {index=index, name=name, duration=tonumber(duration) or 0,
            speed=tonumber(speed) or 1, priority=tonumber(priority) or 0, loop=loop == true,
            blendMode=tonumber(blendMode) or 0, tracks={}, times={}}
        addTime(clip.times, 0)
        local okTrackCount, trackCount = call(meshDebug, 'getTotalArticulatedTracks', index)
        if not okTrackCount then
            invalid(result, 'track_api')
        else
            for trackIndex = 1, tonumber(trackCount) or 0 do
                local okTrack, partId, channelMask, keyCount =
                    call(meshDebug, 'getArticulatedTrack', index, trackIndex)
                local part = partById[partId]
                if not okTrack or not part then
                    invalid(result, 'track_part_missing')
                else
                    local track = {partId=partId, channelMask=tonumber(channelMask) or 0, keys={}}
                    clip.tracks[#clip.tracks + 1] = track
                    part.tracks[index] = part.tracks[index] or {}
                    part.tracks[index][#part.tracks[index] + 1] = track
                    for keyIndex = 1, tonumber(keyCount) or 0 do
                        local okKey, time, px, py, pz, qx, qy, qz, qw, sx, sy, sz, easing,
                            bx1, by1, bx2, by2 = call(meshDebug, 'getArticulatedKey', index,
                                trackIndex, keyIndex)
                        if not okKey or not finite(time) then
                            invalid(result, 'key_read')
                        else
                            track.keys[#track.keys + 1] = {time=time, easing=tonumber(easing) or 0,
                                bezier={x1=tonumber(bx1) or 0.25, y1=tonumber(by1) or 0.25,
                                    x2=tonumber(bx2) or 0.75, y2=tonumber(by2) or 0.75},
                                position=vector({x=px,y=py,z=pz},0,0,0),
                                rotation=quaternion({x=qx,y=qy,z=qz,w=qw}),
                                scale=vector({x=sx,y=sy,z=sz},1,1,1)}
                            addTime(clip.times, time)
                        end
                    end
                end
            end
        end
        sortTimes(clip.times)
        result.clips[#result.clips + 1] = clip
    end
    local okSkeletalClips, skeletalClipCount = call(meshDebug, 'getTotalSkeletalAnimations')
    result.skeletalClipCount = okSkeletalClips and (tonumber(skeletalClipCount) or 0) or 0
    local okSkeletalReport, skeletalReport = call(meshDebug, 'getSkeletalAnimationReport')
    if okSkeletalReport and type(skeletalReport) == 'table' then
        for _, clip in ipairs(skeletalReport) do
            if type(clip) == 'table' and type(clip.name) == 'string' then
                result.skeletalClipNames[clip.name] = true
            end
        end
    end
    if #result.parts == 0 then invalid(result, 'no_parts') end
    if #result.clips == 0 then invalid(result, 'no_clips') end
    return result
end

function M.buildPlan(report, preview, clipIndex, generatedName)
    if not report or report.valid ~= true then return nil, 'invalid_report' end
    local clip = report.clips[clipIndex]
    if not clip then return nil, 'clip_missing' end
    if not preview then return nil, 'preview_missing' end
    if type(generatedName) ~= 'string' or generatedName == '' then return nil, 'clip_name_empty' end
    -- Loading a mesh can honor an articulated autoplay setting. Disable every
    -- source clip first so the sample represents only the selected clip.
    for _, candidate in ipairs(report.clips) do
        call(preview, 'disableArticulatedAnimation', candidate.name)
    end
    local okPlay, playing = call(preview, 'playArticulatedAnimation', clip.name, 0, 0, 1)
    if not okPlay or playing ~= true then return nil, 'preview_play_failed' end
    local plan = {version=1, sourceClip=clip, generatedName=generatedName, bones={},
        keys={}, edits={}, duration=math.max(0, clip.duration), loop=clip.loop}
    for _, part in ipairs(report.parts) do
        plan.bones[#plan.bones + 1] = {part=part, name='art_' .. part.name,
            parent=0, translation=part.pivot, radius=part.radius, length=part.length}
        plan.keys[part.id] = {}
        for vertexIndex = 1, part.vertexCount do
            plan.edits[#plan.edits + 1] = {vertexIndex, part.name, 1.0, subset=part.subset}
        end
    end
    for _, time in ipairs(clip.times) do
        local okSeek, seeked = call(preview, 'seekArticulatedAnimation', clip.name, time)
        if not okSeek or seeked ~= true then
            call(preview, 'disableArticulatedAnimation', clip.name)
            return nil, 'preview_seek_failed'
        end
        for _, part in ipairs(report.parts) do
            local okPose, pose = call(preview, 'getArticulatedPartTransform', part.name, 'model')
            if not okPose or type(pose) ~= 'table' then
                call(preview, 'disableArticulatedAnimation', clip.name)
                return nil, 'pose_read_failed'
            end
            -- The bind bone is placed at the articulated pivot. Its animated root
            -- transform therefore needs the evaluated pivot position, not the
            -- transformed mesh-origin position plus the raw local pivot. The
            -- latter composes the translation in the wrong order for rotations.
            local pivotPosition = vector(pose.pivotPosition, part.pivot.x, part.pivot.y, part.pivot.z)
            local rotation = quaternion(pose.rotation)
            local scale = vector(pose.scale, 1, 1, 1)
            if not rotation or not finite(pivotPosition.x) or not finite(pivotPosition.y) or
                    not finite(pivotPosition.z) or
                    not finite(scale.x) or not finite(scale.y) or not finite(scale.z) or
                    scale.x <= EPSILON or scale.y <= EPSILON or scale.z <= EPSILON then
                call(preview, 'disableArticulatedAnimation', clip.name)
                return nil, 'unsupported_transform'
            end
            local easing, x1, y1, x2, y2 = sourceKeyParameters(part, clip, time)
            plan.keys[part.id][#plan.keys[part.id] + 1] = {time=time,
                translation=pivotPosition, rotation=rotation, scale=scale,
                easing=easing, bezier={x1=x1,y1=y1,x2=x2,y2=y2}}
        end
    end
    call(preview, 'disableArticulatedAnimation', clip.name)
    return plan
end

local function uniqueBoneName(name, used)
    local candidate = name
    local suffix = 2
    while used[candidate] do
        candidate = name .. '_' .. tostring(suffix)
        suffix = suffix + 1
    end
    used[candidate] = true
    return candidate
end

function M.apply(meshDebug, report, plan)
    if not meshDebug or not report or not plan then return false, 'invalid_apply_input' end
    local okBind, bindReport = call(meshDebug, 'getSkeletonBindReport', false)
    local hasSkeleton = okBind and type(bindReport) == 'table' and bindReport.canonical == true
    local used = {}
    if hasSkeleton then
        for _, bone in ipairs(bindReport.bones or {}) do used[bone.name] = true end
    end
    local indices = {}
    for _, entry in ipairs(plan.bones) do
        entry.name = uniqueBoneName(entry.name, used)
        for _, edit in ipairs(plan.edits) do
            if edit[2] == entry.part.name then edit[2] = entry.name end
        end
        local ok, index, boneError
        if not hasSkeleton and #indices == 0 then
            ok, _, boneError = call(meshDebug, 'initializeSkeletalSkeleton', entry.name,
                entry.translation.x, entry.translation.y, entry.translation.z,
                entry.radius, entry.length, true)
            index = 1
        else
            ok, index, boneError = call(meshDebug, 'addSkeletalBone', 0, entry.name,
                entry.translation.x, entry.translation.y, entry.translation.z,
                entry.radius, entry.length, true, false)
        end
        if not ok or (not hasSkeleton and #indices == 0 and not index) or
                (hasSkeleton and not tonumber(index)) then
            return false, 'add_bone_failed', boneError
        end
        index = tonumber(index) or 1
        indices[entry.part.id] = index
        entry.index = index
        hasSkeleton = true
    end

    if not report.hasWeights then
        local okInitialize, initializedVertexCount, initializeError = call(meshDebug,
            'initializeSkeletalVertexWeights', plan.bones[1].index)
        if not okInitialize or not tonumber(initializedVertexCount) then
            return false, 'initialize_weights_failed', initializeError
        end
    end

    local okClip, clipIndex, clipError = call(meshDebug, 'addSkeletalClip', plan.generatedName,
        math.max(plan.duration, 0.000001), plan.loop)
    if not okClip or not tonumber(clipIndex) then
        return false, 'add_clip_failed', clipError
    end
    for _, entry in ipairs(plan.bones) do
        local okTrack, trackIndex, trackError = call(meshDebug, 'addSkeletalTrack', clipIndex, entry.index, 7)
        if not okTrack or not tonumber(trackIndex) then
            return false, 'add_track_failed', trackError
        end
        for _, key in ipairs(plan.keys[entry.part.id] or {}) do
            -- addSkeletalTrack() already creates the required bind key at time zero.
            -- Replace that key with the sampled pose instead of inserting a duplicate.
            local keyIndex
            if math.abs(key.time) <= EPSILON then
                keyIndex = 1
            else
                local okKey, createdKeyIndex, keyError = call(meshDebug, 'addSkeletalKey',
                    clipIndex, trackIndex, key.time)
                if not okKey or not tonumber(createdKeyIndex) then
                    return false, 'add_key_failed', keyError
                end
                keyIndex = createdKeyIndex
            end
            local t, q, s, b = key.translation, key.rotation, key.scale, key.bezier
            local okUpdate, updateError = call(meshDebug, 'updateSkeletalKey', clipIndex, trackIndex,
                keyIndex, key.time, t.x, t.y, t.z, q.x, q.y, q.z, q.w, s.x, s.y, s.z,
                key.easing or 0, b.x1, b.y1, b.x2, b.y2)
            if not okUpdate then return false, 'update_key_failed', updateError end
        end
    end
    local okWeights, weightsChanged, weightsError = call(meshDebug, 'setSkeletalVertexWeightsBatch', plan.edits)
    if not okWeights or weightsChanged ~= true then
        return false, 'set_weights_failed', weightsError
    end
    return true, {clipIndex=tonumber(clipIndex), boneCount=#plan.bones,
        vertexCount=#plan.edits, replacedWeights=report.hasWeights == true}
end

function M.errorKey(code)
    return ({no_mesh='swl_articulated_convert_no_mesh', part_api='swl_articulated_convert_unavailable',
        part_read='swl_articulated_convert_read_failed', duplicate_part_name='swl_articulated_convert_duplicate_names',
        frame_not_supported='swl_articulated_convert_frame_unsupported', subset_shared='swl_articulated_convert_shared_subset',
        part_has_no_vertices='swl_articulated_convert_empty_part', vertex_read='swl_articulated_convert_geometry_failed',
        nonfinite_vertex='swl_articulated_convert_geometry_failed', clip_api='swl_articulated_convert_unavailable',
        clip_read='swl_articulated_convert_read_failed', track_api='swl_articulated_convert_read_failed',
        track_part_missing='swl_articulated_convert_read_failed', key_read='swl_articulated_convert_read_failed',
        no_parts='swl_articulated_convert_no_parts', no_clips='swl_articulated_convert_no_clips',
        invalid_report='swl_articulated_convert_read_failed', clip_missing='swl_articulated_convert_read_failed',
        preview_missing='swl_articulated_convert_preview_failed', clip_name_empty='swl_articulated_convert_name_required',
        preview_play_failed='swl_articulated_convert_preview_failed', preview_seek_failed='swl_articulated_convert_preview_failed',
        pose_read_failed='swl_articulated_convert_pose_failed', unsupported_transform='swl_articulated_convert_scale_unsupported',
        invalid_apply_input='swl_articulated_convert_failed', add_bone_failed='swl_articulated_convert_failed',
        initialize_weights_failed='swl_articulated_convert_failed',
        add_clip_failed='swl_articulated_convert_failed', add_track_failed='swl_articulated_convert_failed',
        add_key_failed='swl_articulated_convert_failed', update_key_failed='swl_articulated_convert_failed',
        set_weights_failed='swl_articulated_convert_failed'})[code] or 'swl_articulated_convert_failed'
end

return M
