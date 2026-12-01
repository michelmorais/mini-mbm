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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Mesh Frame Editor UV operations.

]]--

local M = {}

M.MAPPING_EXISTING = 'existing'
M.MAPPING_PLANAR = 'planar'
M.MAPPING_CYLINDRICAL = 'cylindrical'
M.MAPPING_SPHERICAL = 'spherical'
M.MAPPING_TOROIDAL = 'toroidal'

local tau = math.pi * 2

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

M.copy = copy

function M.new()
    return {
        mapping = M.MAPPING_EXISTING,
        scaleU = 1,
        scaleV = 1,
        offsetU = 0,
        offsetV = 0,
        rotation = 0,
        flipU = false,
        flipV = false,
    }
end

function M.isIdentity(options)
    options = options or M.new()
    return (options.mapping or M.MAPPING_EXISTING) == M.MAPPING_EXISTING and
        (options.scaleU or 1) == 1 and (options.scaleV or 1) == 1 and
        (options.offsetU or 0) == 0 and (options.offsetV or 0) == 0 and
        (options.rotation or 0) == 0 and not options.flipU and not options.flipV
end

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function range(value, minimum, maximum)
    if maximum - minimum <= 1e-8 then return 0.5 end
    return (value - minimum) / (maximum - minimum)
end

local function geometry(meshD, frame, subset)
    local count = meshD:getTotalVertex(frame, subset) or 0
    if count <= 0 then return {}, 0, nil end
    local loaded = meshD:getVertex(frame, subset, 1, count)
    local vertices = count == 1 and loaded and {loaded} or loaded or {}
    local bounds = {
        minX = math.huge, minY = math.huge, minZ = math.huge,
        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge,
    }
    for _, vertex in ipairs(vertices) do
        if vertex and finite(vertex.x) and finite(vertex.y) and finite(vertex.z) then
            bounds.minX = math.min(bounds.minX, vertex.x)
            bounds.minY = math.min(bounds.minY, vertex.y)
            bounds.minZ = math.min(bounds.minZ, vertex.z)
            bounds.maxX = math.max(bounds.maxX, vertex.x)
            bounds.maxY = math.max(bounds.maxY, vertex.y)
            bounds.maxZ = math.max(bounds.maxZ, vertex.z)
        end
    end
    if bounds.minX == math.huge then return vertices, count, nil end
    bounds.centerX = (bounds.minX + bounds.maxX) * 0.5
    bounds.centerY = (bounds.minY + bounds.maxY) * 0.5
    bounds.centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    bounds.radius = math.max(
        math.sqrt((bounds.maxX - bounds.minX) ^ 2 + (bounds.maxY - bounds.minY) ^ 2 +
            (bounds.maxZ - bounds.minZ) ^ 2) * 0.5, 1e-8)
    return vertices, count, bounds
end

local function generatedUv(vertex, bounds, mapping)
    local x, y, z = vertex.x, vertex.y, vertex.z
    if mapping == M.MAPPING_PLANAR then
        return range(x, bounds.minX, bounds.maxX), 1 - range(y, bounds.minY, bounds.maxY)
    end
    if mapping == M.MAPPING_CYLINDRICAL then
        return math.atan(z - bounds.centerZ, x - bounds.centerX) / tau + 0.5,
            range(y, bounds.minY, bounds.maxY)
    end
    local nx = (x - bounds.centerX) / bounds.radius
    local ny = (y - bounds.centerY) / bounds.radius
    local nz = (z - bounds.centerZ) / bounds.radius
    if mapping == M.MAPPING_SPHERICAL then
        local length = math.sqrt(nx * nx + ny * ny + nz * nz)
        if length > 1e-8 then nx, ny, nz = nx / length, ny / length, nz / length end
        return math.atan(nz, nx) / tau + 0.5, 0.5 - math.asin(math.max(-1, math.min(1, ny))) / math.pi
    end
    if mapping == M.MAPPING_TOROIDAL then
        local angleU = math.atan(z - bounds.centerZ, x - bounds.centerX)
        local radial = math.sqrt((x - bounds.centerX) ^ 2 + (z - bounds.centerZ) ^ 2)
        local angleV = math.atan(y - bounds.centerY, radial - math.max(bounds.radius * 0.5, 1e-8))
        return angleU / tau + 0.5, angleV / tau + 0.5
    end
    return vertex.u or 0, vertex.v or 0
end

local function editUv(u, v, options)
    if options.flipU then u = 1 - u end
    if options.flipV then v = 1 - v end
    u = (u - 0.5) * (options.scaleU or 1) + 0.5
    v = (v - 0.5) * (options.scaleV or 1) + 0.5
    local rotation = math.rad(options.rotation or 0)
    if rotation ~= 0 then
        local c, s = math.cos(rotation), math.sin(rotation)
        local x, y = u - 0.5, v - 0.5
        u, v = x * c - y * s + 0.5, x * s + y * c + 0.5
    end
    return u + (options.offsetU or 0), v + (options.offsetV or 0)
end

function M.hasUvs(meshD, frame, subset)
    local count = meshD:getTotalVertex(frame, subset) or 0
    if count <= 0 then return false end
    local loaded = meshD:getVertex(frame, subset, 1, 1)
    local vertex = type(loaded) == 'table' and loaded[1] or loaded
    return vertex and finite(vertex.u) and finite(vertex.v) or false
end

function M.applySubset(meshD, frame, subset, options)
    options = options or M.new()
    local vertices, count, bounds = geometry(meshD, frame, subset)
    if count <= 0 or not bounds then return 0 end
    local mapping = options.mapping or M.MAPPING_EXISTING
    local changed = 0
    for index, vertex in ipairs(vertices) do
        if vertex then
            local u, v = generatedUv(vertex, bounds, mapping)
            u, v = editUv(u, v, options)
            if finite(u) and finite(v) then
                vertex.u, vertex.v = u, v
                meshD:setVertex(frame, subset, index, vertex)
                changed = changed + 1
            end
        end
    end
    return changed
end

return M
