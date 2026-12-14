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
|------------------------------------------------------------------------------------------------------------------------|
]]--

local M = {}

local function clone(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = clone(item) end
    return result
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function M.add(a, b)
    return {x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}
end

function M.subtract(a, b)
    return {x = a.x - b.x, y = a.y - b.y, z = a.z - b.z}
end

function M.scale(value, amount)
    return {x = value.x * amount, y = value.y * amount, z = value.z * amount}
end

function M.dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

function M.cross(a, b)
    return {
        x = a.y * b.z - a.z * b.y,
        y = a.z * b.x - a.x * b.z,
        z = a.x * b.y - a.y * b.x,
    }
end

function M.normalize(value, fallback)
    local length = math.sqrt(M.dot(value, value))
    if length <= 1e-8 then return clone(fallback) end
    return M.scale(value, 1 / length)
end

local function rotateByRows(matrix, value)
    return {
        x = matrix[1][1] * value.x + matrix[2][1] * value.y + matrix[3][1] * value.z,
        y = matrix[1][2] * value.x + matrix[2][2] * value.y + matrix[3][2] * value.z,
        z = matrix[1][3] * value.x + matrix[2][3] * value.y + matrix[3][3] * value.z,
    }
end

function M.rotate(axis, radians, value, axisRotation)
    return rotateByRows(axisRotation(axis, radians), value)
end

function M.inverseRotate(matrix, value)
    return {
        x = matrix[1][1] * value.x + matrix[1][2] * value.y + matrix[1][3] * value.z,
        y = matrix[2][1] * value.x + matrix[2][2] * value.y + matrix[2][3] * value.z,
        z = matrix[3][1] * value.x + matrix[3][2] * value.y + matrix[3][3] * value.z,
    }
end

function M.eventStartTime(event)
    if event.action == 'camera' and
        (event.operation == 'transform' or event.operation == 'restore') and
        event.transition == 'smooth' then
        return tonumber(event.transitionStart) or tonumber(event.time) or 0
    end
    return tonumber(event.time) or 0
end

function M.isTimed(event)
    return event.action == 'camera' and
        (event.operation == 'transform' or event.operation == 'restore') and
        event.transition == 'smooth'
end

local function actorPoseAt(id, atTime, events, context)
    local entry = context.actor(id)
    if not entry then return nil end
    local base = entry.previewBase or entry.base
    local pose = {x = base.x, y = base.y, z = base.z}
    local rotation = context.eulerRotation(
        math.rad(base.rx), math.rad(base.ry), math.rad(base.rz))
    local axes = context.interactionAxes()
    for _, event in ipairs(events) do
        if event.action == 'transform' and event.target == id and context.eventIsActive(event) then
            local progress
            if event.transition == 'instant' then
                progress = atTime >= (tonumber(event.time) or 0) and 1 or 0
            else
                progress = context.transformProgress(event, atTime)
            end
            local translation = progress > 0 and context.translationAtTime(event, atTime)
                or {x = 0, y = 0, z = 0}
            pose.x = pose.x + axes.x.x * translation.x + axes.y.x * translation.y + axes.z.x * translation.z
            pose.y = pose.y + axes.x.y * translation.x + axes.y.y * translation.y + axes.z.y * translation.z
            pose.z = pose.z + axes.x.z * translation.x + axes.y.z * translation.y + axes.z.z * translation.z
            rotation = context.multiplyRotation(rotation, context.anchorEulerRotation(
                (event.rx or 0) * progress, (event.ry or 0) * progress,
                (event.rz or 0) * progress))
        end
    end
    return pose, rotation
end

function M.actorPoseAt(id, atTime, events, context)
    return actorPoseAt(id, atTime, events, context)
end

function M.evaluate(base, events, time, context)
    local function poseAt(id, atTime)
        return actorPoseAt(id, atTime, events, context)
    end

    local function cameraPoseCopy(pose)
        return {
            position = clone(pose.position),
            focus = clone(pose.focus),
            up = clone(pose.up),
            fieldOfView = pose.fieldOfView,
        }
    end

    local function interpolate(from, to, progress)
        return {
            position = M.add(from.position, M.scale(M.subtract(to.position, from.position), progress)),
            focus = M.add(from.focus, M.scale(M.subtract(to.focus, from.focus), progress)),
            up = M.normalize(M.add(from.up, M.scale(M.subtract(to.up, from.up), progress)),
                {x = 0, y = 1, z = 0}),
            fieldOfView = from.fieldOfView + (to.fieldOfView - from.fieldOfView) * progress,
        }
    end

    local function transitionProgress(event, atTime)
        if event.transition == 'instant' then
            return atTime >= (tonumber(event.time) or 0) and 1 or 0
        end
        local start = tonumber(event.transitionStart) or tonumber(event.time) or 0
        local finish = tonumber(event.transitionEnd) or tonumber(event.time) or start
        if atTime < start then return 0 end
        if finish <= start then return atTime >= finish and 1 or 0 end
        local value = clamp((atTime - start) / (finish - start), 0, 1)
        return value * value * (3 - 2 * value)
    end

    local function transformPose(pose, event, atTime)
        local positionActor, positionRotation = poseAt(event.positionActor, atTime)
        local focusActor = poseAt(event.lookAtActor, atTime)
        if not positionActor or not focusActor then return cameraPoseCopy(pose) end
        local basis = context.identityRotation()
        if event.offsetSpace == 'actor' then
            basis = positionRotation
        elseif event.offsetSpace == 'anchor' then
            local _, anchorRotation = poseAt(context.anchorActor, atTime)
            basis = anchorRotation or basis
        end
        local positionOffset = event.positionOffset or {x = 0, y = 0, z = 0}
        local focusOffset = event.focusOffset or {x = 0, y = 0, z = 0}
        local target = cameraPoseCopy(pose)
        target.position = M.add(positionActor, rotateByRows(basis, positionOffset))
        target.focus = M.add(focusActor, rotateByRows(basis, focusOffset))
        if tonumber(event.fieldOfView) then target.fieldOfView = event.fieldOfView end
        return target
    end

    local function effectPose(pose, event, startPose, atTime)
        local duration = math.max(0.0001, tonumber(event.duration) or 0.1)
        local progress = clamp((atTime - event.time) / duration, 0, 1)
        local elapsed = atTime - event.time
        if event.effect == 'shake' then
            local forward = M.normalize(M.subtract(pose.focus, pose.position), {x = 0, y = 0, z = 1})
            local up = M.normalize(pose.up, {x = 0, y = 1, z = 0})
            local right = M.normalize(M.cross(forward, up), {x = 1, y = 0, z = 0})
            local envelope = math.sin(math.pi * progress)
            local amplitude = math.max(0, tonumber(event.amplitude) or 10)
            local frequency = math.max(0.01, tonumber(event.frequency) or 8)
            local horizontal = math.sin(2 * math.pi * frequency * elapsed) * amplitude * envelope
            local vertical = math.sin(2 * math.pi * frequency * 1.37 * elapsed + 0.9) * amplitude * envelope
            local offset = M.add(M.scale(right, horizontal), M.scale(up, vertical))
            pose.position = M.add(pose.position, offset)
            pose.focus = M.add(pose.focus, offset)
        elseif event.effect == 'orbit360' then
            local center = poseAt(event.centerActor, atTime)
            if center then
                local axis = event.axis == 'forward'
                    and M.normalize(M.subtract(startPose.focus, startPose.position), {x = 0, y = 0, z = 1})
                    or {x = 0, y = 1, z = 0}
                local rotated = M.rotate(axis, 2 * math.pi * progress,
                    M.subtract(startPose.position, center), context.axisRotation)
                pose.position = M.add(center, rotated)
                pose.focus = center
                pose.up = clone(startPose.up)
            end
        elseif event.effect == 'spin360' then
            pose = cameraPoseCopy(startPose)
            local angle = 2 * math.pi * progress
            if event.axis == 'forward' then
                local forward = M.normalize(M.subtract(startPose.focus, startPose.position), {x = 0, y = 0, z = 1})
                pose.up = M.rotate(forward, angle, startPose.up, context.axisRotation)
            else
                local up = M.normalize(startPose.up, {x = 0, y = 1, z = 0})
                local direction = M.rotate(up, angle,
                    M.subtract(startPose.focus, startPose.position), context.axisRotation)
                pose.focus = M.add(startPose.position, direction)
            end
        end
        return pose
    end

    local ordered = {}
    for index, event in ipairs(events) do
        if event.action == 'camera' and context.eventIsActive(event) then
            ordered[#ordered + 1] = {event = event, index = index, start = M.eventStartTime(event)}
        end
    end
    table.sort(ordered, function(left, right)
        if left.start ~= right.start then return left.start < right.start end
        return left.index < right.index
    end)

    local memo = {}
    local function evaluate(atTime, limit, depth, effectLimit)
        if depth > 64 then return cameraPoseCopy(base) end
        effectLimit = effectLimit or limit
        local key = string.format('%.9g:%d:%d', atTime, limit, effectLimit)
        if memo[key] then return cameraPoseCopy(memo[key]) end
        local result = cameraPoseCopy(base)
        local snapshots = {}
        local latestCameraStateOrder = 0
        for order = 1, limit do
            local event = ordered[order].event
            if event.operation == 'capture' and (event.time or 0) <= atTime then
                snapshots[event.snapshot] = evaluate(event.time or 0, order - 1, depth + 1)
            elseif event.operation == 'transform' or event.operation == 'restore' then
                local startTime = M.eventStartTime(event)
                if startTime <= atTime then
                    latestCameraStateOrder = order
                    local startPose = evaluate(startTime, order - 1, depth + 1)
                    local target
                    if event.operation == 'restore' then
                        target = event.snapshot == 'initial' and cameraPoseCopy(base)
                            or cameraPoseCopy(snapshots[event.snapshot] or startPose)
                    else
                        target = transformPose(startPose, event, atTime)
                    end
                    result = interpolate(startPose, target, transitionProgress(event, atTime))
                end
            end
        end
        for order = 1, effectLimit do
            local event = ordered[order].event
            if event.operation == 'effect' then
                local duration = tonumber(event.duration) or 0
                local effectEnd = (tonumber(event.time) or 0) + duration
                local effectActive = event.time <= atTime and atTime < effectEnd
                if event.restoreOnFinish == false and atTime == effectEnd and
                    order > latestCameraStateOrder then
                    effectActive = true
                end
                local holdTerminalPose = event.restoreOnFinish == false and
                    atTime > effectEnd and order > latestCameraStateOrder
                if effectActive then
                    local startPose = evaluate(event.time, order - 1, depth + 1)
                    result = effectPose(result, event, startPose, atTime)
                elseif holdTerminalPose then
                    result = evaluate(effectEnd, #ordered, depth + 1, order)
                end
            end
        end
        memo[key] = cameraPoseCopy(result)
        return result
    end
    return evaluate(time, #ordered, 0)
end

return M
