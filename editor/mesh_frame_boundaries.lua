--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of the Software and associated           |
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

   Mesh Frame Editor boundary and physics helpers.

]]--

local M = {}

local BOX_KEYS = {'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'}
local BOX_EDGES = {
    {1, 2}, {2, 3}, {3, 4}, {4, 1},
    {5, 6}, {6, 7}, {7, 8}, {8, 5},
    {1, 5}, {2, 6}, {3, 7}, {4, 8},
}

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function point(value)
    value = type(value) == 'table' and value or {}
    return {x = value.x or 0, y = value.y or 0, z = value.z or 0}
end

local function addSegment(lineObject, first, second)
    lineObject:add({first.x, first.y, first.z, second.x, second.y, second.z})
end

local function addLoop(lineObject, points)
    if #points < 2 then return end
    for index, first in ipairs(points) do
        addSegment(lineObject, first, points[(index % #points) + 1])
    end
end

local function addBox(lineObject, corners)
    for _, edge in ipairs(BOX_EDGES) do
        addSegment(lineObject, corners[edge[1]], corners[edge[2]])
    end
end

local function addCircle(lineObject, center, radius, segments)
    local points = {}
    for index = 0, segments - 1 do
        local angle = index * math.pi * 2 / segments
        points[#points + 1] = {
            x = center.x + math.cos(angle) * radius,
            y = center.y + math.sin(angle) * radius,
            z = center.z,
        }
    end
    addLoop(lineObject, points)
end

local function cubeCorners(center, half)
    return {
        {x = center.x - half.x, y = center.y - half.y, z = center.z + half.z},
        {x = center.x - half.x, y = center.y + half.y, z = center.z + half.z},
        {x = center.x + half.x, y = center.y + half.y, z = center.z + half.z},
        {x = center.x + half.x, y = center.y - half.y, z = center.z + half.z},
        {x = center.x - half.x, y = center.y - half.y, z = center.z - half.z},
        {x = center.x - half.x, y = center.y + half.y, z = center.z - half.z},
        {x = center.x + half.x, y = center.y + half.y, z = center.z - half.z},
        {x = center.x + half.x, y = center.y - half.y, z = center.z - half.z},
    }
end

local function addShape(lineObject, shape)
    if type(shape) ~= 'table' then return false end
    if shape.type == 'cube' and (shape.center or shape.x ~= nil) then
        local center = point(shape.center or shape)
        local half = point(shape.half)
        if not shape.half then
            half.x = math.abs(shape.width or 0) * 0.5
            half.y = math.abs(shape.height or 0) * 0.5
            half.z = math.abs(shape.depth or 0) * 0.5
        end
        addBox(lineObject, cubeCorners(center, half))
        return true
    end
    if shape.type == 'sphere' and (shape.center or shape.x ~= nil) then
        local center = point(shape.center or shape)
        local radius = math.abs(shape.ray or shape.radius or 0)
        if radius <= 0 then return false end
        for index = 0, 23 do
            local first = index * math.pi * 2 / 24
            local second = (index + 1) * math.pi * 2 / 24
            addSegment(lineObject,
                {x = center.x + math.cos(first) * radius, y = center.y + math.sin(first) * radius, z = center.z},
                {x = center.x + math.cos(second) * radius, y = center.y + math.sin(second) * radius, z = center.z})
            addSegment(lineObject,
                {x = center.x + math.cos(first) * radius, y = center.y, z = center.z + math.sin(first) * radius},
                {x = center.x + math.cos(second) * radius, y = center.y, z = center.z + math.sin(second) * radius})
            addSegment(lineObject,
                {x = center.x, y = center.y + math.cos(first) * radius, z = center.z + math.sin(first) * radius},
                {x = center.x, y = center.y + math.cos(second) * radius, z = center.z + math.sin(second) * radius})
        end
        return true
    end
    if shape.type == 'triangle' and shape.a and shape.b and shape.c then
        addLoop(lineObject, {point(shape.a), point(shape.b), point(shape.c)})
        return true
    end
    if shape.type == 'convex_polyhedron_8' or shape.type == 'complex' then
        local corners = {}
        for _, key in ipairs(BOX_KEYS) do
            if shape[key] then corners[#corners + 1] = point(shape[key]) end
        end
        if #corners == 8 then addBox(lineObject, corners); return true end
    end
    if shape.type == 'convex_polyhedron' and type(shape.points) == 'table' then
        local points = {}
        for _, value in ipairs(shape.points) do points[#points + 1] = point(value) end
        if #points > 1 then addLoop(lineObject, points); return true end
    end
    return false
end

function M.copyShapes(shapes)
    if type(shapes) ~= 'table' then return {} end
    return copy(shapes)
end

function M.newState()
    return {shapes = {}, sources = {}}
end

function M.ensureState(project)
    if type(project.boundaries) ~= 'table' then project.boundaries = M.newState() end
    if type(project.boundaries.shapes) ~= 'table' then project.boundaries.shapes = {} end
    if type(project.boundaries.sources) ~= 'table' then project.boundaries.sources = {} end
    return project.boundaries
end

function M.fetch(asset, dpCall)
    local ok, shapes = dpCall(function() return asset:getPhysicsColliders() end)
    if not ok or type(shapes) ~= 'table' then return nil end
    return M.copyShapes(shapes)
end

function M.combined(state)
    local result = M.copyShapes(state and state.shapes or {})
    for _, source in pairs(state and state.sources or {}) do
        if type(source) == 'table' then
            local shapes = source.shapes or source
            for _, shape in ipairs(shapes) do result[#result + 1] = copy(shape) end
        end
    end
    return result
end

function M.equal(left, right)
    local function encode(value)
        if type(value) ~= 'table' then return tostring(value) end
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys, function(first, second) return tostring(first) < tostring(second) end)
        local parts = {}
        for _, key in ipairs(keys) do
            parts[#parts + 1] = tostring(key) .. '=' .. encode(value[key])
        end
        return '{' .. table.concat(parts, ';') .. '}'
    end
    return encode(left or {}) == encode(right or {})
end

function M.cubeFromBounds(bounds)
    if not bounds then return nil end
    return {{
        type = 'cube',
        x = (bounds.minX + bounds.maxX) * 0.5,
        y = (bounds.minY + bounds.maxY) * 0.5,
        z = (bounds.minZ + bounds.maxZ) * 0.5,
        width = math.max(bounds.maxX - bounds.minX, 0.001),
        height = math.max(bounds.maxY - bounds.minY, 0.001),
        depth = math.max(bounds.maxZ - bounds.minZ, 0.001),
    }}
end

function M.countTypes(shapes)
    local counts = {}
    for _, shape in ipairs(shapes or {}) do
        local kind = shape.type or 'unknown'
        counts[kind] = (counts[kind] or 0) + 1
    end
    return counts
end

function M.destroy(visual)
    if not visual or not visual.line then return end
    pcall(function() visual.line:destroy() end)
    visual.line = nil
end

function M.rebuild(visual, shapes)
    M.destroy(visual)
    visual.dirty = false
    if type(shapes) ~= 'table' or #shapes == 0 then return end
    local lineObject = line:new('3d', 0, 0, 0)
    lineObject:setColor(1, 0.85, 0.1, 1)
    local drawn = 0
    for _, shape in ipairs(shapes) do
        if addShape(lineObject, shape) then drawn = drawn + 1 end
    end
    if drawn == 0 then
        pcall(function() lineObject:destroy() end)
        return
    end
    visual.line = lineObject
    visual.count = drawn
end

return M
