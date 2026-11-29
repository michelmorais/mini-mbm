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

    local cx = (bounds.minX + bounds.maxX) * 0.5 + (transform.dx or 0)
    local cy = (bounds.minY + bounds.maxY) * 0.5 + (transform.dy or 0)
    local cz = (bounds.minZ + bounds.maxZ) * 0.5 + (transform.dz or 0)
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
    if mode ~= 'position' then return nil end
    return TransformGizmo.hitTest(entry, x, y)
end

function M.beginDrag(entry, mode, axis, x, y, transform)
    if mode ~= 'position' then return false end
    return TransformGizmo.beginDrag(entry, axis, x, y, transform)
end

function M.updateDrag(entry, mode, drag, x, y, snapStep)
    if mode ~= 'position' then return nil end
    return TransformGizmo.updateDrag(drag, x, y, snapStep)
end

function M.setDragOffset(entry, mode, dx, dy, dz)
    if mode == 'position' then TransformGizmo.setDragOffset(entry, dx, dy, dz) end
end

return M
