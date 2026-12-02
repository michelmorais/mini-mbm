--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of the software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Mesh Frame Editor transform gizmos.

   Position uses the shared MeshDebug axis gizmo. Rotation and scale receive
   their own visual handles here so the active transform mode is always clear.

]]--

local TransformGizmo = require 'mesh_debug_transform_gizmo'
local M = {}

local AXES = {
    x = {x = 1, y = 0, z = 0, color = {1, 0.15, 0.15, 1}},
    y = {x = 0, y = 1, z = 0, color = {0.15, 1, 0.2, 1}},
    z = {x = 0, y = 0, z = 1, color = {0.2, 0.45, 1, 1}},
}

local function destroyObject(object)
    if object then pcall(function() object:destroy() end) end
end

local function destroyModeObjects(entry)
    for _, object in pairs(entry.modeObjects or {}) do destroyObject(object) end
    entry.modeObjects = nil
    entry.modeFingerprint = nil
end

local function makeLine(entry, name, points, color)
    local object = entry.modeObjects[name]
    if object then
        object:set(points, 1)
    else
        object = line:new('3d', 0, 0, 0)
        object:add(points)
        object.alwaysOnTop = true
        entry.modeObjects[name] = object
    end
    object:setColor(table.unpack(color))
    object.visible = true
    return object
end

local function rotationPoints(axis, radius)
    local points = {}
    for index = 0, 32 do
        local angle = index / 32 * math.pi * 2
        local c, s = math.cos(angle) * radius, math.sin(angle) * radius
        if axis == 'x' then
            points[#points + 1], points[#points + 2], points[#points + 3] = 0, c, s
        elseif axis == 'y' then
            points[#points + 1], points[#points + 2], points[#points + 3] = c, 0, s
        else
            points[#points + 1], points[#points + 2], points[#points + 3] = c, s, 0
        end
    end
    return points
end

local function scalePoints(axis, length, handle)
    local points = {0, 0, 0, axis.x * length, axis.y * length, axis.z * length}
    local endpoint = {x = axis.x * length, y = axis.y * length, z = axis.z * length}
    local cross = axis.x ~= 0 and {x = 0, y = handle, z = 0} or {x = handle, y = 0, z = 0}
    points[#points + 1], points[#points + 2], points[#points + 3] =
        endpoint.x - cross.x, endpoint.y - cross.y, endpoint.z - cross.z
    points[#points + 1], points[#points + 2], points[#points + 3] =
        endpoint.x + cross.x, endpoint.y + cross.y, endpoint.z + cross.z
    return points
end

local function pickRay(x, y)
    local ok, ox, oy, oz, dx, dy, dz = pcall(mbm.getPickRay, x, y)
    if not ok then return nil end
    return ox, oy, oz, dx, dy, dz
end

local function raySegmentDistance(ox, oy, oz, dx, dy, dz, a, b, radius)
    local sx, sy, sz = b.x - a.x, b.y - a.y, b.z - a.z
    local lengthSquared = sx * sx + sy * sy + sz * sz
    if lengthSquared < 1e-12 then return nil end
    local wx, wy, wz = ox - a.x, oy - a.y, oz - a.z
    local uv = dx * sx + dy * sy + dz * sz
    local uw = dx * wx + dy * wy + dz * wz
    local vw = sx * wx + sy * wy + sz * wz
    local denominator = lengthSquared - uv * uv
    local segmentT = math.abs(denominator) < 1e-12 and -vw / lengthSquared or
        (vw - uv * uw) / denominator
    segmentT = math.max(0, math.min(1, segmentT))
    local px = a.x + sx * segmentT
    local py = a.y + sy * segmentT
    local pz = a.z + sz * segmentT
    local rayT = (px - ox) * dx + (py - oy) * dy + (pz - oz) * dz
    if rayT < 0 then return nil end
    local qx, qy, qz = ox + dx * rayT, oy + dy * rayT, oz + dz * rayT
    local ex, ey, ez = px - qx, py - qy, pz - qz
    if ex * ex + ey * ey + ez * ez > radius * radius then return nil end
    return rayT
end

local function rayAxisParameter(x, y, origin, axis)
    local ox, oy, oz, dx, dy, dz = pickRay(x, y)
    if not ox then return nil end
    local wx, wy, wz = ox - origin.x, oy - origin.y, oz - origin.z
    local dot = dx * axis.x + dy * axis.y + dz * axis.z
    local denominator = 1 - dot * dot
    if math.abs(denominator) < 0.05 then return nil end
    return ((axis.x * wx + axis.y * wy + axis.z * wz) -
        dot * (dx * wx + dy * wy + dz * wz)) / denominator
end

local function rayPlanePoint(x, y, origin, normal)
    local ox, oy, oz, dx, dy, dz = pickRay(x, y)
    if not ox then return nil end
    local denominator = dx * normal.x + dy * normal.y + dz * normal.z
    if math.abs(denominator) < 1e-6 then return nil end
    local distance = ((origin.x - ox) * normal.x + (origin.y - oy) * normal.y +
        (origin.z - oz) * normal.z) / denominator
    if distance < 0 then return nil end
    return ox + dx * distance, oy + dy * distance, oz + dz * distance
end

local function angleOnPlane(axisName, origin, x, y, z)
    local px, py, pz = x - origin.x, y - origin.y, z - origin.z
    if axisName == 'x' then return math.atan(pz, py) end
    if axisName == 'y' then return math.atan(pz, px) end
    return math.atan(py, px)
end

local function angleDelta(current, start)
    local delta = current - start
    while delta > math.pi do delta = delta - math.pi * 2 end
    while delta < -math.pi do delta = delta + math.pi * 2 end
    return delta
end

local function ringSegment(axisName, origin, radius, index)
    local a = index / 32 * math.pi * 2
    local b = (index + 1) / 32 * math.pi * 2
    local function point(angle)
        local c, s = math.cos(angle) * radius, math.sin(angle) * radius
        if axisName == 'x' then return {x = origin.x, y = origin.y + c, z = origin.z + s} end
        if axisName == 'y' then return {x = origin.x + c, y = origin.y, z = origin.z + s} end
        return {x = origin.x + c, y = origin.y + s, z = origin.z}
    end
    return point(a), point(b)
end

function M.destroy(entry)
    if not entry then return end
    TransformGizmo.destroy(entry)
    destroyModeObjects(entry)
    entry.mode = nil
end

function M.rebuild(entry, bounds, transform, mode, visible)
    if not visible or not bounds then M.destroy(entry); return end
    mode = mode or 'position'
    if entry.mode ~= mode then
        destroyModeObjects(entry)
        TransformGizmo.destroy(entry)
        entry.mode = mode
    end
    if mode == 'position' then
        TransformGizmo.rebuild(entry, bounds, transform, true)
        return
    end

    local cx = (bounds.minX + bounds.maxX) * 0.5 * (transform.sx or 1) + (transform.dx or 0)
    local cy = (bounds.minY + bounds.maxY) * 0.5 * (transform.sy or 1) + (transform.dy or 0)
    local cz = (bounds.minZ + bounds.maxZ) * 0.5 * (transform.sz or 1) + (transform.dz or 0)
    local extent = math.max(bounds.maxX - bounds.minX, bounds.maxY - bounds.minY, bounds.maxZ - bounds.minZ)
    local radius = math.max(extent * 0.65, 0.05)
    local fingerprint = string.format('%s|%.6g|%.6g|%.6g|%.6g', mode, cx, cy, cz, radius)
    if entry.modeFingerprint == fingerprint then return end
    entry.modeFingerprint = fingerprint
    entry.origin = {x = cx, y = cy, z = cz}
    entry.length = radius
    entry.modeObjects = entry.modeObjects or {}
    for name, axis in pairs(AXES) do
        local points = mode == 'rotation' and rotationPoints(name, radius) or
            scalePoints(axis, radius, radius * 0.08)
        local object = makeLine(entry, name, points, axis.color)
        object:setPos(cx, cy, cz)
    end
end

function M.hitTest(entry, mode, x, y)
    if mode == 'position' then return TransformGizmo.hitTest(entry, x, y) end
    if not entry or not entry.origin or not entry.length then return nil end
    local ox, oy, oz, dx, dy, dz = pickRay(x, y)
    if not ox then return nil end
    local radius = math.max(entry.length * 0.11, 0.01)
    local best, bestDistance = nil, math.huge
    for name, axis in pairs(AXES) do
        if mode == 'scale' then
            local a = {
                x = entry.origin.x + axis.x * entry.length * 0.2,
                y = entry.origin.y + axis.y * entry.length * 0.2,
                z = entry.origin.z + axis.z * entry.length * 0.2,
            }
            local b = {
                x = entry.origin.x + axis.x * entry.length,
                y = entry.origin.y + axis.y * entry.length,
                z = entry.origin.z + axis.z * entry.length,
            }
            local distance = raySegmentDistance(ox, oy, oz, dx, dy, dz, a, b, radius)
            if distance and distance < bestDistance then best, bestDistance = name, distance end
        elseif mode == 'rotation' then
            for index = 0, 31 do
                local a, b = ringSegment(name, entry.origin, entry.length, index)
                local distance = raySegmentDistance(ox, oy, oz, dx, dy, dz, a, b, radius)
                if distance and distance < bestDistance then best, bestDistance = name, distance end
            end
        end
    end
    return best
end

function M.beginDrag(entry, mode, axis, x, y, transform)
    if mode == 'position' then return TransformGizmo.beginDrag(entry, axis, x, y, transform) end
    if not entry or not entry.origin or not AXES[axis] then return false end
    if mode == 'scale' then
        local parameter = rayAxisParameter(x, y, entry.origin, AXES[axis])
        if not parameter then return false end
        entry.tXformSubsetDrag = {
            mode = 'gizmo_scale', axisName = axis, axis = AXES[axis], origin = entry.origin,
            startParameter = parameter, reference = math.max(entry.length, 0.05),
            initialSx = transform.sx, initialSy = transform.sy, initialSz = transform.sz,
        }
        return true
    end
    if mode == 'rotation' then
        local px, py, pz = rayPlanePoint(x, y, entry.origin, AXES[axis])
        if not px then return false end
        entry.tXformSubsetDrag = {
            mode = 'gizmo_rotate', axisName = axis, axis = AXES[axis], origin = entry.origin,
            startAngle = angleOnPlane(axis, entry.origin, px, py, pz),
            initialRx = transform.rx, initialRy = transform.ry, initialRz = transform.rz,
        }
        return true
    end
    return false
end

function M.updateDrag(entry, mode, drag, x, y, snapStep)
    if mode == 'position' then return TransformGizmo.updateDrag(drag, x, y, snapStep) end
    if not drag then return nil end
    if mode == 'scale' then
        local parameter = rayAxisParameter(x, y, drag.origin, drag.axis)
        if not parameter then return nil end
        local delta = (parameter - drag.startParameter) / drag.reference
        return drag.axisName, delta
    end
    if mode == 'rotation' then
        local px, py, pz = rayPlanePoint(x, y, drag.origin, drag.axis)
        if not px then return nil end
        return drag.axisName, math.deg(angleDelta(
            angleOnPlane(drag.axisName, drag.origin, px, py, pz), drag.startAngle))
    end
    return nil
end

function M.setDragOffset(entry, mode, dx, dy, dz)
    if mode == 'position' then TransformGizmo.setDragOffset(entry, dx, dy, dz) end
end

return M
