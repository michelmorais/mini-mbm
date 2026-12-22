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

   Mesh Frame Editor geometry operations.

]]--

local MeshTransform = require 'mesh_debug_transform'
local M = {}

function M.newTransform()
    return {
        frame = 0,
        subset = 0,
        rx = 0,
        ry = 0,
        rz = 0,
        sx = 1,
        sy = 1,
        sz = 1,
        dx = 0,
        dy = 0,
        dz = 0,
        invertX = false,
        invertY = false,
        invertZ = false,
    }
end

function M.copyTransform(transform)
    local result = {}
    for key, value in pairs(transform) do result[key] = value end
    return result
end

function M.isIdentity(transform)
    return transform.rx == 0 and transform.ry == 0 and transform.rz == 0 and
        transform.sx == 1 and transform.sy == 1 and transform.sz == 1 and
        transform.dx == 0 and transform.dy == 0 and transform.dz == 0 and
        not transform.invertX and not transform.invertY and not transform.invertZ
end

function M.apply(asset, transform)
    local effective = M.copyTransform(transform)
    if effective.invertX then effective.sx = -(effective.sx or 1) end
    if effective.invertY then effective.sy = -(effective.sy or 1) end
    if effective.invertZ then effective.sz = -(effective.sz or 1) end
    return MeshTransform.apply(asset, 'combined', effective)
end

function M.applyAll(asset, operations)
    for _, operation in ipairs(operations or {}) do M.apply(asset, operation) end
end

function M.wholeAssetUniformScale(asset, instances, sourcePath, frameOf, subsetOf, isRemoved)
    if type(instances) ~= 'table' or #instances == 0 then return nil end

    local slots = {}
    local expectedCount = 0
    for frame = 1, asset:getTotalFrame() or 0 do
        for subset = 1, asset:getTotalSubset(frame) or 0 do
            slots[frame .. ':' .. subset] = true
            expectedCount = expectedCount + 1
        end
    end
    if expectedCount == 0 or #instances ~= expectedCount then return nil end

    local common
    local function close(left, right)
        left, right = tonumber(left) or 0, tonumber(right) or 0
        return math.abs(left - right) <= math.max(1, math.abs(left), math.abs(right)) * 0.000001
    end
    local function finite(value)
        return type(value) == 'number' and value == value and math.abs(value) < math.huge
    end

    for _, instance in ipairs(instances) do
        local origin = instance.origin
        if isRemoved(instance) or type(origin) ~= 'table' or origin.group ~= 'base' or
                origin.path ~= sourcePath then
            return nil
        end

        local frame, subset = frameOf(instance), subsetOf(instance)
        local slot = tostring(frame) .. ':' .. tostring(subset)
        if not slots[slot] then return nil end
        slots[slot] = nil

        local transform = instance.transform or M.newTransform()
        local sx, sy, sz = transform.sx or 1, transform.sy or 1, transform.sz or 1
        local dx, dy, dz = transform.dx or 0, transform.dy or 0, transform.dz or 0
        local rx, ry, rz = transform.rx or 0, transform.ry or 0, transform.rz or 0
        if transform.invertX or transform.invertY or transform.invertZ or
                rx ~= 0 or ry ~= 0 or rz ~= 0 or
                not finite(sx) or not finite(sy) or not finite(sz) or
                not finite(dx) or not finite(dy) or not finite(dz) or
                sx <= 0 or sy <= 0 or sz <= 0 or
                not close(sx, sy) or not close(sx, sz) or
                (sx == 1 and sy == 1 and sz == 1 and dx == 0 and dy == 0 and dz == 0) then
            return nil
        end

        if not common then
            common = M.copyTransform(transform)
        elseif not close(common.sx, sx) or not close(common.sy, sy) or not close(common.sz, sz) or
                not close(common.dx, dx) or not close(common.dy, dy) or
                not close(common.dz, dz) then
            return nil
        end
    end

    if next(slots) ~= nil then return nil end
    common.frame, common.subset = 0, 0
    common.allowSkeletalWholeTransform = true
    return common
end

return M
