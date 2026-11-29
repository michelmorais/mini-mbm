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
local MATRIX_TOLERANCE = 0.00001
local PROXY_MIN_WEIGHT = 0.05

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

local function matrix(value)
    if type(value) ~= 'table' then return nil end
    local result = {}
    for index = 1, 16 do
        result[index] = tonumber(value[index])
        if not finite(result[index]) then return nil end
    end
    return result
end

local function multiplyMatrix(left, right)
    local result = {}
    for row = 0, 3 do
        for column = 0, 3 do
            local value = 0
            for inner = 0, 3 do
                value = value + left[row * 4 + inner + 1] * right[inner * 4 + column + 1]
            end
            result[row * 4 + column + 1] = value
        end
    end
    return result
end

local function matricesDiffer(left, right)
    if not left or not right then return true end
    for index = 1, 16 do
        if math.abs(left[index] - right[index]) > MATRIX_TOLERANCE then return true end
    end
    return false
end

local function determinant3(matrixValue)
    return matrixValue[1] * (matrixValue[6] * matrixValue[11] - matrixValue[7] * matrixValue[10]) -
        matrixValue[2] * (matrixValue[5] * matrixValue[11] - matrixValue[7] * matrixValue[9]) +
        matrixValue[3] * (matrixValue[5] * matrixValue[10] - matrixValue[6] * matrixValue[9])
end

local function quaternionFromRowRotation(matrixValue)
    local m00, m01, m02 = matrixValue[1], matrixValue[5], matrixValue[9]
    local m10, m11, m12 = matrixValue[2], matrixValue[6], matrixValue[10]
    local m20, m21, m22 = matrixValue[3], matrixValue[7], matrixValue[11]
    local trace = m00 + m11 + m22
    local q
    if trace > 0 then
        local scale = math.sqrt(trace + 1) * 2
        q = {x=(m21 - m12) / scale, y=(m02 - m20) / scale,
            z=(m10 - m01) / scale, w=0.25 * scale}
    elseif m00 > m11 and m00 > m22 then
        local scale = math.sqrt(1 + m00 - m11 - m22) * 2
        q = {x=0.25 * scale, y=(m01 + m10) / scale,
            z=(m02 + m20) / scale, w=(m21 - m12) / scale}
    elseif m11 > m22 then
        local scale = math.sqrt(1 + m11 - m00 - m22) * 2
        q = {x=(m01 + m10) / scale, y=0.25 * scale,
            z=(m12 + m21) / scale, w=(m02 - m20) / scale}
    else
        local scale = math.sqrt(1 + m22 - m00 - m11) * 2
        q = {x=(m02 + m20) / scale, y=(m12 + m21) / scale,
            z=0.25 * scale, w=(m10 - m01) / scale}
    end
    return quaternion(q)
end

local function decomposeMatrix(value)
    local matrixValue = matrix(value)
    if not matrixValue then return nil end
    local scale = {
        math.sqrt(matrixValue[1] * matrixValue[1] + matrixValue[2] * matrixValue[2] + matrixValue[3] * matrixValue[3]),
        math.sqrt(matrixValue[5] * matrixValue[5] + matrixValue[6] * matrixValue[6] + matrixValue[7] * matrixValue[7]),
        math.sqrt(matrixValue[9] * matrixValue[9] + matrixValue[10] * matrixValue[10] + matrixValue[11] * matrixValue[11]),
    }
    if scale[1] <= EPSILON or scale[2] <= EPSILON or scale[3] <= EPSILON then return nil end
    local rotation = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1}
    for column = 1, 3 do
        rotation[column] = matrixValue[column] / scale[1]
        rotation[4 + column] = matrixValue[4 + column] / scale[2]
        rotation[8 + column] = matrixValue[8 + column] / scale[3]
    end
    local dot01 = rotation[1] * rotation[5] + rotation[2] * rotation[6] + rotation[3] * rotation[7]
    local dot02 = rotation[1] * rotation[9] + rotation[2] * rotation[10] + rotation[3] * rotation[11]
    local dot12 = rotation[5] * rotation[9] + rotation[6] * rotation[10] + rotation[7] * rotation[11]
    if math.max(math.abs(dot01), math.abs(dot02), math.abs(dot12)) > MATRIX_TOLERANCE then return nil end
    if determinant3(rotation) < 0 then
        local axis = 1
        if scale[2] > scale[axis] then axis = 2 end
        if scale[3] > scale[axis] then axis = 3 end
        scale[axis] = -scale[axis]
        local offset = (axis - 1) * 4
        for column = 1, 3 do rotation[offset + column] = -rotation[offset + column] end
    end
    local rotationQuaternion = quaternionFromRowRotation(rotation)
    if not rotationQuaternion then return nil end
    return {translation={x=matrixValue[13], y=matrixValue[14], z=matrixValue[15]},
        rotation=rotationQuaternion, scale={x=scale[1], y=scale[2], z=scale[3]}}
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

local function readPartWeights(meshDebug, part, bonesByName)
    local vertexWeights, sourceNames = {}, {}
    for vertexIndex = 1, part.vertexCount do
        local ok, name1, weight1, name2, weight2, name3, weight3, name4, weight4 =
            call(meshDebug, 'getSkeletalVertexWeight', vertexIndex, part.subset)
        if not ok then return nil, nil, 'weight_read' end
        local names = {name1, name2, name3, name4}
        local weights = {weight1, weight2, weight3, weight4}
        local slots = {}
        for slot = 1, 4 do
            local name = names[slot]
            local weight = tonumber(weights[slot]) or 0
            if name and weight > EPSILON then
                if not bonesByName[name] then return nil, nil, 'weight_mapping' end
                slots[#slots + 1] = {name=name, weight=weight}
                sourceNames[name] = true
            end
        end
        if #slots == 0 then return nil, nil, 'weight_mapping' end
        vertexWeights[vertexIndex] = slots
    end
    local sourceBones = {}
    for name in pairs(sourceNames) do sourceBones[#sourceBones + 1] = bonesByName[name] end
    table.sort(sourceBones, function(left, right) return left.name < right.name end)
    return sourceBones, vertexWeights
end

local function prepareProxyWeights(part)
    local sourceByName = {}
    for _, sourceBone in ipairs(part.sourceBones or {}) do sourceByName[sourceBone.name] = sourceBone end
    local proxyWeights, proxyNames, dropped = {}, {}, 0
    for vertexIndex, slots in ipairs(part.vertexWeights or {}) do
        local strongest, kept, total = nil, {}, 0
        for _, source in ipairs(slots) do
            if not strongest or source.weight > strongest.weight then strongest = source end
            if source.weight >= PROXY_MIN_WEIGHT then
                kept[#kept + 1] = {name=source.name, weight=source.weight}
                total = total + source.weight
            else
                dropped = dropped + 1
            end
        end
        if #kept == 0 and strongest then
            kept[1] = {name=strongest.name, weight=1}
            total = 1
        elseif total > EPSILON then
            for _, source in ipairs(kept) do source.weight = source.weight / total end
        end
        proxyWeights[vertexIndex] = kept
        for _, source in ipairs(kept) do
            proxyNames[source.name] = true
        end
    end
    local proxyBones = {}
    for name in pairs(proxyNames) do
        if sourceByName[name] then proxyBones[#proxyBones + 1] = sourceByName[name] end
    end
    table.sort(proxyBones, function(left, right) return left.name < right.name end)
    return proxyBones, proxyWeights, dropped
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
    local bonesByName = {}
    if okBind and type(bindReport) == 'table' and bindReport.canonical == true then
        result.hasSkeleton = true
        result.skeletonBoneCount = #(bindReport.bones or {})
        for index, bone in ipairs(bindReport.bones or {}) do
            if type(bone.name) == 'string' and bone.name ~= '' then
                bonesByName[bone.name] = {index=index, name=bone.name,
                    globalBindMatrix=matrix(bone.globalBindMatrix),
                    inverseGlobalBindMatrix=matrix(bone.inverseGlobalBindMatrix)}
            end
        end
    end
    local okWeights, hasWeights = call(meshDebug, 'hasSkeletalVertexWeights')
    result.hasWeights = okWeights and hasWeights == true
    if result.hasWeights then
        result.warnings[#result.warnings + 1] = 'existing_weights_proxy'
        if not result.hasSkeleton then
            invalid(result, 'weight_mapping')
        else
            for _, part in ipairs(result.parts) do
                local sourceBones, vertexWeights, weightError = readPartWeights(meshDebug, part, bonesByName)
                if not sourceBones then
                    invalid(result, weightError or 'weight_mapping')
                else
                    local validMatrices = true
                    for _, sourceBone in ipairs(sourceBones) do
                        if not sourceBone.globalBindMatrix or not sourceBone.inverseGlobalBindMatrix then
                            validMatrices = false
                            break
                        end
                    end
                    if not validMatrices then
                        invalid(result, 'weight_mapping')
                    else
                        part.sourceBones = sourceBones
                        part.vertexWeights = vertexWeights
                    end
                end
            end
        end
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
        keys={}, edits={}, samples={}, proxyDroppedInfluences=0,
        duration=math.max(0, clip.duration), loop=clip.loop}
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
            local easing, x1, y1, x2, y2 = sourceKeyParameters(part, clip, time)
            local poseMatrix = matrix(pose.matrix)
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
            plan.samples[part.id] = plan.samples[part.id] or {}
            plan.samples[part.id][#plan.samples[part.id] + 1] = {time=time,
                poseMatrix=poseMatrix, pivotPosition=pivotPosition, rotation=rotation, scale=scale,
                easing=easing, bezier={x1=x1,y1=y1,x2=x2,y2=y2}}
        end
    end
    call(preview, 'disableArticulatedAnimation', clip.name)

    for _, part in ipairs(report.parts) do
        local samples = plan.samples[part.id] or {}
        local animated = not report.hasWeights
        if report.hasWeights then
            local firstMatrix = samples[1] and samples[1].poseMatrix
            for sampleIndex = 2, #samples do
                if matricesDiffer(firstMatrix, samples[sampleIndex].poseMatrix) then
                    animated = true
                    break
                end
            end
        end
        part.generatedEntries = {}
        part.articulatedAnimated = animated
        local proxyBones, proxyWeights, dropped = {}, nil, 0
        if report.hasWeights and animated then
            proxyBones, proxyWeights, dropped = prepareProxyWeights(part)
            plan.proxyDroppedInfluences = plan.proxyDroppedInfluences + dropped
        end
        local sourceBones = report.hasWeights and (animated and proxyBones or {}) or {false}
        for _, sourceBone in ipairs(sourceBones or {}) do
            local entry = {part=part, sourceBone=sourceBone,
                sourceName=sourceBone and sourceBone.name or nil,
                parent=sourceBone and sourceBone.index or 0,
                translation=sourceBone and {x=0,y=0,z=0} or part.pivot,
                radius=part.radius, length=part.length}
            entry.keyId = #plan.bones + 1
            plan.bones[#plan.bones + 1] = entry
            part.generatedEntries[#part.generatedEntries + 1] = entry
            plan.keys[entry.keyId] = {}
        end
        if report.hasWeights then
            if animated then
                for vertexIndex = 1, part.vertexCount do
                    local edit = {vertexIndex, subset=part.subset, part=part,
                        sourceWeights=proxyWeights[vertexIndex]}
                    plan.edits[#plan.edits + 1] = edit
                end
            end
        else
            for vertexIndex = 1, part.vertexCount do
                plan.edits[#plan.edits + 1] = {vertexIndex, subset=part.subset, part=part,
                    rigidEntry=part.generatedEntries[1]}
            end
        end
        for _, entry in ipairs(part.generatedEntries) do
            for _, sample in ipairs(samples) do
                local transform
                if entry.sourceBone then
                    if not sample.poseMatrix then return nil, 'unsupported_transform' end
                    local relative = multiplyMatrix(multiplyMatrix(entry.sourceBone.globalBindMatrix,
                        sample.poseMatrix), entry.sourceBone.inverseGlobalBindMatrix)
                    transform = decomposeMatrix(relative)
                    if not transform or transform.scale.x <= EPSILON or transform.scale.y <= EPSILON or
                            transform.scale.z <= EPSILON then
                        return nil, 'unsupported_transform'
                    end
                else
                    transform = {translation=sample.pivotPosition, rotation=sample.rotation, scale=sample.scale}
                end
                local keys = plan.keys[entry.keyId]
                keys[#keys + 1] = {time=sample.time, translation=transform.translation,
                    rotation=transform.rotation, scale=transform.scale,
                    easing=sample.easing, bezier=sample.bezier}
            end
        end
    end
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
    local firstBone = true
    for _, entry in ipairs(plan.bones) do
        local baseName = 'art_' .. entry.part.name
        if entry.sourceName then baseName = baseName .. '_' .. entry.sourceName end
        entry.name = uniqueBoneName(baseName, used)
        entry.part.generatedNames = entry.part.generatedNames or {}
        if entry.sourceName then entry.part.generatedNames[entry.sourceName] = entry.name end
        local ok, index, boneError
        if not hasSkeleton and firstBone then
            ok, _, boneError = call(meshDebug, 'initializeSkeletalSkeleton', entry.name,
                entry.translation.x, entry.translation.y, entry.translation.z,
                entry.radius, entry.length, true)
            index = 1
        else
            ok, index, boneError = call(meshDebug, 'addSkeletalBone', entry.parent or 0, entry.name,
                entry.translation.x, entry.translation.y, entry.translation.z,
                entry.radius, entry.length, true, false)
        end
        if not ok or (not hasSkeleton and firstBone and not index) or
                (hasSkeleton and not tonumber(index)) then
            return false, 'add_bone_failed', boneError
        end
        index = tonumber(index) or 1
        entry.index = index
        hasSkeleton = true
        firstBone = false
    end

    for _, edit in ipairs(plan.edits) do
        if edit.sourceWeights then
            for slot, source in ipairs(edit.sourceWeights) do
                if slot > 4 then return false, 'weight_mapping_failed' end
                local generatedName = edit.part.generatedNames[source.name]
                if not generatedName then return false, 'weight_mapping_failed' end
                edit[2 + (slot - 1) * 2] = generatedName
                edit[3 + (slot - 1) * 2] = source.weight
            end
        elseif edit.rigidEntry then
            edit[2] = edit.rigidEntry.name
            edit[3] = 1.0
        else
            return false, 'weight_mapping_failed'
        end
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
        for _, key in ipairs(plan.keys[entry.keyId] or {}) do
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
    if #plan.edits > 0 then
        local okWeights, weightsChanged, weightsError = call(meshDebug, 'setSkeletalVertexWeightsBatch', plan.edits)
        if not okWeights or weightsChanged ~= true then
            return false, 'set_weights_failed', weightsError
        end
    end
    return true, {clipIndex=tonumber(clipIndex), boneCount=#plan.bones,
        vertexCount=#plan.edits, replacedWeights=report.hasWeights == true,
        prunedInfluences=plan.proxyDroppedInfluences or 0}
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
        weight_read='swl_articulated_convert_weight_mapping', weight_mapping='swl_articulated_convert_weight_mapping',
        preview_missing='swl_articulated_convert_preview_failed', clip_name_empty='swl_articulated_convert_name_required',
        preview_play_failed='swl_articulated_convert_preview_failed', preview_seek_failed='swl_articulated_convert_preview_failed',
        pose_read_failed='swl_articulated_convert_pose_failed', unsupported_transform='swl_articulated_convert_scale_unsupported',
        invalid_apply_input='swl_articulated_convert_failed', add_bone_failed='swl_articulated_convert_failed',
        initialize_weights_failed='swl_articulated_convert_failed',
        add_clip_failed='swl_articulated_convert_failed', add_track_failed='swl_articulated_convert_failed',
        add_key_failed='swl_articulated_convert_failed', update_key_failed='swl_articulated_convert_failed',
        set_weights_failed='swl_articulated_convert_failed', weight_mapping_failed='swl_articulated_convert_weight_mapping'})[code]
        or 'swl_articulated_convert_failed'
end

return M
