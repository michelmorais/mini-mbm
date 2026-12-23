--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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
|-------------------------------------------------------------------------------------------------------------------------|

   Runtime pose binding for rig physics definitions.

   This module resolves stable rig targets and delegates body creation/update to a backend. It does
   not create Box2D/Bullet objects itself, so the pose lifecycle can be tested independently from a
   physics plugin.
]]--

local M = {}

M.VERSION = 2

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function key(value)
    return type(value) == 'string' and value or tostring(value)
end

-- Part ids are read from two Lua APIs with different representations. The
-- mesh API exposes the uint64 id as a fixed-width hexadecimal string, while
-- PHYSICS_RIG targets expose the same id as an integer. Keep the lookup
-- representation independent from that API detail.
local function partKey(value)
    if type(value) == 'number' then
        local integer = math.tointeger(value)
        return integer and string.format('%016x', integer) or tostring(value)
    end
    local text = tostring(value):lower()
    if text:match('^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return text
    end
    local integer = tonumber(text)
    if integer and math.tointeger(integer) then
        return string.format('%016x', math.tointeger(integer))
    end
    return text
end

local function motionProfile(definition)
    local motion = definition.motion or 'follow_pose'
    local authority = definition.authority or
        (motion == 'follow_pose' and 'pose' or motion == 'kinematic' and 'external' or 'solver')
    local bodyType = definition.bodyType or (authority == 'solver' and 'dynamic' or 'kinematic')
    return motion, authority, bodyType
end

local function vector(value)
    value = value or {}
    return {x=tonumber(value.x) or 0, y=tonumber(value.y) or 0, z=tonumber(value.z) or 0}
end

local function add(left, right)
    return {x=left.x+right.x, y=left.y+right.y, z=left.z+right.z}
end

local function scale(value, amount)
    return {x=value.x*amount, y=value.y*amount, z=value.z*amount}
end

local function midpoint(left, right)
    return scale(add(left, right), 0.5)
end

local function renderRotation(angle)
    return {x=0, y=0, z=angle or 0}
end

local function quaternionAngleZ(rotation)
    if type(rotation) ~= 'table' then return 0 end
    local x, y = rotation.x or 0, rotation.y or 0
    local z, w = rotation.z or 0, rotation.w or 1
    return math.atan(2 * (w * z + x * y), 1 - 2 * (y * y + z * z))
end

local function matrixPoint(matrix, point)
    return {
        x=point.x*(matrix[1] or 1) + point.y*(matrix[5] or 0) + point.z*(matrix[9] or 0) + (matrix[13] or 0),
        y=point.x*(matrix[2] or 0) + point.y*(matrix[6] or 1) + point.z*(matrix[10] or 0) + (matrix[14] or 0),
        z=point.x*(matrix[3] or 0) + point.y*(matrix[7] or 0) + point.z*(matrix[11] or 1) + (matrix[15] or 0),
    }
end

local function matrixVector(matrix, value)
    return {
        x=value.x*(matrix[1] or 1) + value.y*(matrix[5] or 0) + value.z*(matrix[9] or 0),
        y=value.x*(matrix[2] or 0) + value.y*(matrix[6] or 1) + value.z*(matrix[10] or 0),
        z=value.x*(matrix[3] or 0) + value.y*(matrix[7] or 0) + value.z*(matrix[11] or 1),
    }
end

local function normalize(value)
    local length = math.sqrt(value.x * value.x + value.y * value.y + value.z * value.z)
    if length <= 0.000001 then return nil end
    return scale(value, 1 / length)
end

local function colliderOffsetVector(start, finish, offset)
    -- Keep runtime visuals aligned with the editor: local Y follows the segment,
    -- local X is transverse width, and local Z is depth.
    local axis = normalize({x=finish.x-start.x,y=finish.y-start.y,z=finish.z-start.z}) or
        {x=0,y=1,z=0}
    local dot = axis.z
    local forward = normalize({x=-axis.x*dot,y=-axis.y*dot,z=1-axis.z*dot})
    if not forward then
        dot = axis.y
        forward = normalize({x=-axis.x*dot,y=1-axis.y*dot,z=-axis.z*dot})
    end
    local right = normalize({
        x=axis.y*forward.z-axis.z*forward.y,
        y=axis.z*forward.x-axis.x*forward.z,
        z=axis.x*forward.y-axis.y*forward.x,
    })
    return {
        x=right.x*offset.x+axis.x*offset.y+forward.x*offset.z,
        y=right.y*offset.x+axis.y*offset.y+forward.y*offset.z,
        z=right.z*offset.x+axis.z*offset.y+forward.z*offset.z,
    }
end

local function targetAxisAngleZ(target)
    if not target or type(target.matrix) ~= 'table' then return 0 end
    -- Bones are authored along their local +Y axis. A single-target collider has no
    -- targetEnd from which to derive a segment angle, so use that animated bone axis.
    -- This matches the skeletal editor's head-to-tail preview for the usual +Y tail.
    local localAxis = target.tailOffset
    if type(localAxis) ~= 'table' or
        math.abs(localAxis.x or 0) + math.abs(localAxis.y or 0) + math.abs(localAxis.z or 0) <= 0.000001 then
        localAxis = {x=0, y=1, z=0}
    end
    local axis = matrixVector(target.matrix, localAxis)
    if math.abs(axis.x) + math.abs(axis.y) <= 0.000001 then return 0 end
    return math.atan(axis.y, axis.x)
end

local function shapeAngle(shape, axisAngle)
    -- Rig authoring stores cube dimensions as x=transverse width and
    -- y=bone-axis length. Box2D rectangles use x as their local long axis,
    -- while capsules/cylinders are created with their length on local +X.
    if shape == 'cube' or shape == 'triangle' then return axisAngle - math.pi * 0.5 end
    return axisAngle
end

local function facingPoint(runtime, point)
    local objectScale = type(runtime.mesh.getScale) == 'function'
        and runtime.mesh:getScale() or nil
    local scaled = {
        x=point.x * (objectScale and objectScale.x or 1),
        y=point.y * (objectScale and objectScale.y or 1),
        z=point.z * (objectScale and objectScale.z or 1),
    }
    local rotationZ = runtime.worldRotationZ
    if rotationZ == nil then
        local angle = type(runtime.mesh.getAngle) == 'function'
            and runtime.mesh:getAngle() or nil
        rotationZ = angle and angle.z or 0
    end
    if runtime.facingAngleY == nil then
        local sineZ, cosineZ = math.sin(rotationZ), math.cos(rotationZ)
        scaled.x = scaled.x * (runtime.facing or 1)
        return {
            x=scaled.x*cosineZ - scaled.y*sineZ,
            y=scaled.x*sineZ + scaled.y*cosineZ,
            z=scaled.z,
        }
    end
    local sineY, cosineY = math.sin(runtime.facingAngleY), math.cos(runtime.facingAngleY)
    local rotated = {
        x=scaled.x*cosineY + scaled.z*sineY,
        y=scaled.y,
        z=-scaled.x*sineY + scaled.z*cosineY,
    }
    local sineZ, cosineZ = math.sin(rotationZ), math.cos(rotationZ)
    return {
        x=rotated.x*cosineZ - rotated.y*sineZ,
        y=rotated.x*sineZ + rotated.y*cosineZ,
        z=rotated.z,
    }
end

local function worldPoint(runtime, point)
    local currentPosition = type(runtime.mesh.getPos) == 'function'
        and vector(runtime.mesh:getPos()) or vector(nil)
    local initialPosition = runtime.initialMeshPosition or currentPosition
    local deltaPosition = {
        x=currentPosition.x - initialPosition.x,
        y=currentPosition.y - initialPosition.y,
        z=currentPosition.z - initialPosition.z,
    }
    return {
        x=initialPosition.x + deltaPosition.x + point.x,
        y=initialPosition.y + deltaPosition.y + point.y,
        z=initialPosition.z + deltaPosition.z + point.z,
    }
end

local function readPose(mesh)
    local pose = mesh:getSkeletalAnimationPose()
    if type(pose) ~= 'table' then return nil, 'rig_physics_pose_unavailable' end
    local result = {}
    for index, bone in ipairs(pose) do
        if type(bone) == 'table' and bone.boneId ~= nil and type(bone.globalMatrix) == 'table' then
            result[key(bone.boneId)] = {
                boneId=bone.boneId,
                parentIndex=bone.parentIndex,
                poseIndex=index,
                globalMatrix=bone.globalMatrix,
            }
        end
    end
    return result
end

local function readParts(mesh)
    local result = {}
    if type(mesh.getTotalArticulatedParts) ~= 'function' or
        type(mesh.getArticulatedPartInfo) ~= 'function' then
        return result
    end
    local total = tonumber(mesh:getTotalArticulatedParts()) or 0
    for index=1,total do
        local info = mesh:getArticulatedPartInfo(index)
        if type(info) == 'table' and info.partId ~= nil then
            result[partKey(info.partId)] = info.name or ''
        end
    end
    return result
end

local function readSockets(mesh)
    local result = {}
    if type(mesh.getSkeletalSocketReport) ~= 'function' then return result end
    local report = mesh:getSkeletalSocketReport()
    if type(report) ~= 'table' then return result end
    for _, socket in ipairs(report) do
        if type(socket) == 'table' and socket.socketId ~= nil and socket.name then
            result[key(socket.socketId)] = socket.name
        end
    end
    return result
end

local function appendNumber(values, value)
    values[#values + 1] = finite(value) and string.format('%.9g', value) or 'nil'
end

local function appendVector(values, value)
    value = value or {}
    appendNumber(values, value.x)
    appendNumber(values, value.y)
    appendNumber(values, value.z)
end

local function appendTarget(values, target)
    target = target or {}
    values[#values + 1] = tostring(target.kind or '')
    values[#values + 1] = key(target.id or '')
    appendVector(values, target.tailOffset)
end

local function copyTarget(target)
    if type(target) ~= 'table' then return nil end
    local result = {kind=target.kind, id=target.id}
    if target.tailOffset then result.tailOffset = vector(target.tailOffset) end
    return result
end

local function definitionSignature(rig)
    local values = {}
    for _, definition in ipairs(rig.colliders) do
        values[#values + 1] = key(definition.id or '')
        values[#values + 1] = definition.enabled == false and '0' or '1'
        values[#values + 1] = definition.shape or ''
        local motion, authority, bodyType = motionProfile(definition)
        values[#values + 1] = motion
        values[#values + 1] = authority
        values[#values + 1] = bodyType
        values[#values + 1] = definition.sensor == false and '0' or '1'
        appendTarget(values, definition.target)
        appendTarget(values, definition.targetEnd)
        local dimensions = definition.dimensions or {}
        appendNumber(values, dimensions.x)
        appendNumber(values, dimensions.y)
        appendNumber(values, dimensions.z)
        appendNumber(values, dimensions.radius)
        appendNumber(values, dimensions.length)
        appendVector(values, definition.offset)
        local rotation = definition.rotation or {}
        appendNumber(values, rotation.x)
        appendNumber(values, rotation.y)
        appendNumber(values, rotation.z)
        appendNumber(values, rotation.w)
        appendVector(values, definition.scale)
        local points = dimensions.points or {}
        values[#values + 1] = tostring(#points)
        for _, point in ipairs(points) do appendVector(values, point) end
    end
    return table.concat(values, '|')
end

local function poseToken(mesh, rig)
    local wantsSkeletal = false
    local needsBonePose = false
    local wantsArticulated = false
    for _, definition in ipairs(rig.colliders) do
        if definition.enabled ~= false then
            local target = definition.target
            local targetEnd = definition.targetEnd
            if (target and (target.kind == 'bone' or target.kind == 'socket')) or
                (targetEnd and (targetEnd.kind == 'bone' or targetEnd.kind == 'socket')) then
                wantsSkeletal = true
            end
            if (target and target.kind == 'bone') or (targetEnd and targetEnd.kind == 'bone') then
                needsBonePose = true
            end
            if (target and target.kind == 'part') or (targetEnd and targetEnd.kind == 'part') then
                wantsArticulated = true
            end
        end
    end

    local values = {}
    local cacheable = true
    if wantsSkeletal then
        local hasBaseClock = type(mesh.getSkeletalAnimationTime) == 'function'
        local hasLayerClock = type(mesh.getSkeletalAnimationAbsoluteLayerTime) == 'function'
        local time = hasBaseClock and mesh:getSkeletalAnimationTime() or nil
        local layerTime = hasLayerClock and mesh:getSkeletalAnimationAbsoluteLayerTime() or nil
        values[#values + 1] = 'skeletal'
        appendNumber(values, time)
        appendNumber(values, layerTime)
        cacheable = hasBaseClock and hasLayerClock
    end
    if wantsArticulated and type(mesh.getTotalArticulatedAnimations) == 'function' and
        type(mesh.getArticulatedAnimationName) == 'function' and
        type(mesh.getArticulatedAnimationTime) == 'function' then
        values[#values + 1] = 'articulated'
        local total = tonumber(mesh:getTotalArticulatedAnimations()) or 0
        for index = 1, total do
            local name = mesh:getArticulatedAnimationName(index)
            values[#values + 1] = name or ''
            appendNumber(values, name and mesh:getArticulatedAnimationTime(name) or nil)
        end
    elseif wantsArticulated then
        cacheable = false
    end
    return table.concat(values, '|'), needsBonePose, cacheable
end

local function objectToken(mesh)
    local values = {}
    appendVector(values, mesh:getPos())
    appendVector(values, mesh:getScale())
    appendVector(values, mesh:getAngle())
    return table.concat(values, '|')
end

local function targetTransform(runtime, target, bones, parts, sockets)
    if type(target) ~= 'table' or not target.kind or target.id == nil then
        return nil, 'rig_physics_invalid_target'
    end
    if target.kind == 'bone' then
        local pose = bones[key(target.id)]
        if not pose then return nil, 'rig_physics_bone_not_evaluated' end
        return {matrix=pose.globalMatrix, position=matrixPoint(pose.globalMatrix, {x=0,y=0,z=0}),
            parentIndex=pose.parentIndex, poseIndex=pose.poseIndex}
    elseif target.kind == 'part' then
        local name = parts[partKey(target.id)]
        if name == nil then return nil, 'rig_physics_part_not_found' end
        local pose
        if type(runtime.mesh.getArticulatedPartTransformById) == 'function' then
            pose = runtime.mesh:getArticulatedPartTransformById(target.id, 'model')
        elseif name ~= '' then
            pose = runtime.mesh:getArticulatedPartTransform(name, 'model')
        end
        if not pose then return nil, 'rig_physics_part_not_evaluated' end
        -- The articulated API exposes animation translation in `position`, but
        -- the spatial anchor used to render the subset is `pivotPosition`.
        -- A static part commonly has position == (0, 0, 0) even when its
        -- authored pivot is elsewhere in the mesh.
        return {matrix=pose.matrix, position=vector(pose.pivotPosition or pose.position)}
    elseif target.kind == 'socket' then
        local name = sockets[key(target.id)]
        if not name then return nil, 'rig_physics_socket_not_found' end
        local pose = runtime.mesh:getSkeletalSocketTransform(name, 'model')
        if not pose then return nil, 'rig_physics_socket_not_evaluated' end
        return {matrix=pose.matrix, position=vector(pose.position)}
    end
    return nil, 'rig_physics_invalid_target_kind'
end

local function singleTargetLength(definition)
    local dimensions = definition.dimensions or {}
    if definition.shape == 'cube' or definition.shape == 'triangle' then
        return tonumber(dimensions.y) or 0
    end
    if definition.shape == 'capsule' or definition.shape == 'cylinder' then
        return tonumber(dimensions.length) or 0
    end
    return 0
end

local function singleTargetFinish(definition, target, start, bones)
    if target and target.kind == 'bone' then
        local tailOffset = target.tailOffset
        if type(tailOffset) == 'table' and
            math.abs(tailOffset.x or 0) + math.abs(tailOffset.y or 0) + math.abs(tailOffset.z or 0) > 0.000001 then
            return {matrix=start.matrix,
                position=add(start.position, matrixVector(start.matrix, tailOffset))}
        end

        if start.poseIndex ~= nil then
            for _, candidate in pairs(bones) do
                if candidate.parentIndex == start.poseIndex then
                    return {matrix=start.matrix,
                        position=matrixPoint(candidate.globalMatrix, {x=0, y=0, z=0})}
                end
            end
        end
    end

    local length = singleTargetLength(definition)
    if length > 0 then
        return {matrix=start.matrix,
            position=add(start.position, matrixVector(start.matrix, {x=0, y=length, z=0}))}
    end
    -- Spheres have no meaningful axis, but still expose two coincident endpoints
    -- so every resolved collider has the same state shape.
    return {matrix=start.matrix, position=vector(start.position)}
end

local function resolveCollider(runtime, definition, bones, parts, sockets)
    local start, err = targetTransform(runtime, definition.target, bones, parts, sockets)
    if not start then return nil, err end
    local startTransform = start
    local finish = start
    if definition.targetEnd then
        finish, err = targetTransform(runtime, definition.targetEnd, bones, parts, sockets)
        if not finish then return nil, err end
    else
        finish = singleTargetFinish(definition, definition.target, startTransform, bones) or finish
    end
    local offset = vector(definition.offset)
    local offsetVector = colliderOffsetVector(start.position, finish.position, offset)
    start = add(start.position, offsetVector)
    finish = add(finish.position, offsetVector)
    local startProjected = facingPoint(runtime, start)
    local finishProjected = facingPoint(runtime, finish)
    local axisX,axisY,axisZ = finish.x-start.x,finish.y-start.y,finish.z-start.z
    local projectedAxisX = finishProjected.x-startProjected.x
    local projectedAxisY = finishProjected.y-startProjected.y
    local axisLength = math.sqrt(axisX*axisX+axisY*axisY+axisZ*axisZ)
    local projectedAxisLength = math.sqrt(projectedAxisX*projectedAxisX+
        projectedAxisY*projectedAxisY)
    local axisProjection = axisLength > 0.000001 and projectedAxisLength/axisLength or 1
    local dimensions = definition.dimensions or {}
    local motion, authority, bodyType = motionProfile(definition)
    local state = {
        id=definition.id,
        colliderId=key(definition.id),
        target=definition.target,
        targetEnd=definition.targetEnd,
        shape=definition.shape,
        motion=motion,
        authority=authority,
        bodyType=bodyType,
        sensor=definition.sensor ~= false,
        start=startProjected,
        finish=finishProjected,
        axisProjection=axisProjection,
        center=midpoint(startProjected, finishProjected),
        dimensions=dimensions,
        offset=offset,
        identity={
            colliderId=key(definition.id),
            target=copyTarget(definition.target),
            targetEnd=copyTarget(definition.targetEnd),
            shape=definition.shape,
        },
    }
    local worldCenter = worldPoint(runtime, state.center)
    local meshAngle = type(runtime.mesh.getAngle) == 'function'
        and vector(runtime.mesh:getAngle()) or vector(nil)
    local rotationZ = runtime.worldRotationZ ~= nil and runtime.worldRotationZ or meshAngle.z
    local axisAngle
    if runtime.facingAngleY ~= nil then
        -- Use the actual XY projection after facing. This is the angle the
        -- native Box2D fixture sees. If projection collapses the segment to a
        -- point, retain the authored XY axis as a stable fallback.
        local projectedDx = finishProjected.x - startProjected.x
        local projectedDy = finishProjected.y - startProjected.y
        if math.abs(projectedDx) + math.abs(projectedDy) > 0.000001 then
            axisAngle = math.atan(projectedDy, projectedDx)
            state.angle = shapeAngle(definition.shape, axisAngle) +
                quaternionAngleZ(definition.rotation)
        else
            local dx = finish.x - start.x
            local dy = finish.y - start.y
            axisAngle = math.abs(dx) + math.abs(dy) > 0.000001 and math.atan(dy, dx)
                or targetAxisAngleZ({matrix=startTransform.matrix,
                    tailOffset=definition.target and definition.target.tailOffset})
            state.angle = shapeAngle(definition.shape, axisAngle) +
                quaternionAngleZ(definition.rotation) + rotationZ
        end
    else
        -- Preserve the legacy mirror-only path for callers that do not provide a
        -- facing Y angle.
        local dx = finishProjected.x - startProjected.x
        local dy = finishProjected.y - startProjected.y
        axisAngle = math.abs(dx) + math.abs(dy) > 0.000001 and math.atan(dy, dx)
            or targetAxisAngleZ({matrix=startTransform.matrix,
                tailOffset=definition.target and definition.target.tailOffset})
        state.angle = shapeAngle(definition.shape, axisAngle) + quaternionAngleZ(definition.rotation)
    end
    state.physicsPosition = {x=worldCenter.x, y=worldCenter.y}
    state.renderPosition = worldCenter
    state.renderRotation = renderRotation(state.angle)
    -- Keep position as a compatibility alias for consumers that only need the visual
    -- position. New physics backends must use physicsPosition explicitly.
    state.position = state.renderPosition
    state.rotation = definition.rotation
    state.scale = definition.scale
    return state
end

local function signature(states)
    local values = {}
    for _, state in ipairs(states) do
        values[#values+1] = state.id
        values[#values+1] = state.shape or ''
        values[#values+1] = state.motion or ''
        values[#values+1] = state.authority or ''
        values[#values+1] = state.bodyType or ''
        values[#values+1] = state.sensor and '1' or '0'
        appendTarget(values, state.target)
        appendTarget(values, state.targetEnd)
        local physicsPosition, renderPosition = state.physicsPosition or {}, state.renderPosition or {}
        values[#values+1] = string.format('%.7g,%.7g,%.7g,%.7g,%.7g,%.7g',
            physicsPosition.x or 0, physicsPosition.y or 0,
            renderPosition.x or 0, renderPosition.y or 0, renderPosition.z or 0,
            state.angle or 0)
        values[#values+1] = string.format('%.7g,%.7g,%.7g,%.7g,%.7g,%.7g,%.7g',
            state.start.x, state.start.y, state.start.z,
            state.finish.x, state.finish.y, state.finish.z, state.axisProjection or 1)
        local dimensions, rotation, scaleValue = state.dimensions or {}, state.rotation or {}, state.scale or {}
        values[#values+1] = string.format('%.7g,%.7g,%.7g,%.7g,%.7g,%.7g,%.7g,%.7g,%.7g',
            dimensions.x or dimensions.radius or 0, dimensions.y or dimensions.length or 0,
            dimensions.z or 0, rotation.x or 0, rotation.y or 0, rotation.z or 0,
            scaleValue.x or 1, scaleValue.y or 1, scaleValue.z or 1)
    end
    return table.concat(values, '|')
end

local function defaultBackend()
    return {
        create=function(definition, state) return {definition=definition, state=state} end,
        update=function(handle, state) handle.state=state end,
        destroy=function() end,
    }
end

function M.new(mesh, rig, backend)
    local hasSkeletalPose = mesh and type(mesh.getSkeletalAnimationPose) == 'function'
    local hasArticulatedParts = mesh and type(mesh.getTotalArticulatedParts) == 'function' and
        type(mesh.getArticulatedPartInfo) == 'function'
    assert(mesh and (hasSkeletalPose or hasArticulatedParts), 'rig_physics_invalid_mesh')
    assert(type(rig) == 'table' and type(rig.colliders) == 'table', 'rig_physics_invalid_rig')
    backend = backend or defaultBackend()
    assert(type(backend.create) == 'function' and type(backend.update) == 'function' and
        type(backend.destroy) == 'function', 'rig_physics_invalid_backend')
    local initialMeshPosition = type(mesh.getPos) == 'function' and vector(mesh:getPos()) or vector(nil)
    local runtime = {
        mesh=mesh,
        rig=rig,
        backend=backend,
        initialMeshPosition=initialMeshPosition,
        facing=1,
        facingAngleY=nil,
        worldRotationZ=nil,
        handles={},
        states={},
        definitions={},
        dirty=true,
        lastPoseToken=nil,
        lastObjectToken=nil,
        lastDefinitionSignature=nil,
        lastSignature=nil,
        destroyed=false,
    }

    function runtime:update()
        assert(not self.destroyed, 'rig_physics_runtime_destroyed')
        local currentPoseToken, needsBonePose, poseTokenCacheable = poseToken(self.mesh, self.rig)
        local currentObjectToken = objectToken(self.mesh)
        local currentDefinitionSignature = definitionSignature(self.rig)
        if poseTokenCacheable and not self.dirty and currentPoseToken == self.lastPoseToken and
            currentObjectToken == self.lastObjectToken and
            currentDefinitionSignature == self.lastDefinitionSignature then
            return false, 'unchanged'
        end
        local bones = {}
        if needsBonePose then
            local err
            bones, err = readPose(self.mesh)
            if not bones then return false, err end
        end
        local parts = readParts(self.mesh)
        local sockets = readSockets(self.mesh)
        local nextStates = {}
        for _, definition in ipairs(self.rig.colliders) do
            if definition.enabled ~= false then
                local state, stateError = resolveCollider(self, definition, bones, parts, sockets)
                if not state then return false, stateError end
                nextStates[#nextStates+1] = state
            end
        end
        local nextSignature = signature(nextStates)
        if nextSignature == self.lastSignature then return false, 'unchanged' end

        local active = {}
        for _, state in ipairs(nextStates) do active[state.id] = true end
        for id, handle in pairs(self.handles) do
            if not active[id] then
                self.backend.destroy(handle, self.states[id])
                self.handles[id], self.states[id], self.definitions[id] = nil, nil, nil
            end
        end

        for _, definition in ipairs(self.rig.colliders) do
            local handle = self.handles[definition.id]
            if definition.enabled == false then
                if handle then
                    self.backend.destroy(handle, definition)
                    self.handles[definition.id], self.states[definition.id], self.definitions[definition.id] = nil, nil, nil
                end
            else
                local state
                for _, candidate in ipairs(nextStates) do
                    if candidate.id == definition.id then state=candidate; break end
                end
                local oldDefinition = self.definitions[definition.id]
                if handle and oldDefinition ~= definition then
                    self.backend.destroy(handle, self.states[definition.id])
                    handle = nil
                    self.handles[definition.id] = nil
                end
                if not handle then
                    self.handles[definition.id] = self.backend.create(definition, state)
                else
                    local replacement = self.backend.update(handle, state, definition)
                    if replacement ~= nil then self.handles[definition.id] = replacement end
                end
                self.definitions[definition.id] = definition
                self.states[definition.id] = state
            end
        end
        self.lastSignature = nextSignature
        self.lastPoseToken = currentPoseToken
        self.lastObjectToken = currentObjectToken
        self.lastDefinitionSignature = currentDefinitionSignature
        self.dirty = false
        return true
    end

    function runtime:invalidate()
        assert(not self.destroyed, 'rig_physics_runtime_destroyed')
        self.dirty = true
    end

    function runtime:setFacing(value, angleY)
        self.facing = tonumber(value) and tonumber(value) < 0 and -1 or 1
        self.facingAngleY = tonumber(angleY)
        self.dirty = true
    end

    function runtime:setWorldRotationZ(value)
        self.worldRotationZ = tonumber(value)
        self.dirty = true
    end

    function runtime:getFacing()
        return self.facing
    end

    function runtime:getState(id)
        return self.states[id]
    end

    function runtime:getColliderIdentity(id)
        local state = self.states[id]
        return state and state.identity or nil
    end

    function runtime:getHandle(id)
        return self.handles[id]
    end

    function runtime:destroy()
        if self.destroyed then return end
        for id, handle in pairs(self.handles) do
            self.backend.destroy(handle, self.states[id])
        end
        self.handles={}
        self.states={}
        self.definitions={}
        self.dirty=false
        self.destroyed=true
    end

    return runtime
end

return M
