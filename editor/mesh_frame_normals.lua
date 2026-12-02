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

   Mesh Frame Editor normal operations.

]]--

local Policy = require 'mesh_debug_normals'
local M = {}

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function unit(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    if not finite(length) or length <= 1e-8 then return nil end
    return x / length, y / length, z / length
end

function M.key(frame, subset, vertex)
    return tostring(frame) .. ':' .. tostring(subset) .. ':' .. tostring(vertex)
end

function M.normalFromVertex(vertex)
    return {nx = vertex.nx or 0, ny = vertex.ny or 0, nz = vertex.nz or 0}
end

function M.geometry(meshD, frame, subset)
    local count = meshD:getTotalVertex(frame, subset) or 0
    if count <= 0 then return {} end
    local loadedVertices = meshD:getVertex(frame, subset, 1, count)
    local vertices = count == 1 and loadedVertices and {loadedVertices} or loadedVertices or {}
    local indices = meshD:getIndex(frame, subset)
    if not indices then
        indices = {}
        for index = 1, count do indices[index] = index end
    end
    local sums = {}
    for at = 1, #indices - 2, 3 do
        local ia, ib, ic = indices[at], indices[at + 1], indices[at + 2]
        local a, b, c = vertices[ia], vertices[ib], vertices[ic]
        if a and b and c then
            local ux, uy, uz = b.x - a.x, b.y - a.y, b.z - a.z
            local vx, vy, vz = c.x - a.x, c.y - a.y, c.z - a.z
            local nx = uy * vz - uz * vy
            local ny = uz * vx - ux * vz
            local nz = ux * vy - uy * vx
            if finite(nx) and finite(ny) and finite(nz) then
                for _, vertexIndex in ipairs({ia, ib, ic}) do
                    local sum = sums[vertexIndex] or {x = 0, y = 0, z = 0}
                    sum.x, sum.y, sum.z = sum.x + nx, sum.y + ny, sum.z + nz
                    sums[vertexIndex] = sum
                end
            end
        end
    end
    local result = {}
    for vertex = 1, count do
        local sum = sums[vertex]
        if sum then
            local x, y, z = unit(sum.x, sum.y, sum.z)
            if x then result[vertex] = {x = x, y = y, z = z} end
        end
    end
    return result
end

local function loadVerticesAndGeometry(meshD, frame, subset, state)
    local count = meshD:getTotalVertex(frame, subset) or 0
    if count <= 0 then return {}, 0, {} end
    local loadedVertices = meshD:getVertex(frame, subset, 1, count)
    local vertices = count == 1 and loadedVertices and {loadedVertices} or loadedVertices or {}
    local geometry
    if (state.normalMethod or 1) == 3 then
        local indices = meshD:getIndex(frame, subset)
        if not indices then
            indices = {}
            for index = 1, count do indices[index] = index end
        end
        geometry = Policy.surfaces(vertices, indices, state.normalSurfaceAngle or 25)
    else
        geometry = M.geometry(meshD, frame, subset)
    end
    return vertices, count, geometry
end

function M.applySubset(meshD, frame, subset, state, action)
    local vertices, count, geometry = loadVerticesAndGeometry(meshD, frame, subset, state)
    if count <= 0 then return {}, 0 end
    local edits, changed = {}, 0
    for vertex = 1, count do
        local value = vertices[vertex]
        if value then
            local nx, ny, nz
            if action == 'flip' then
                nx, ny, nz = -(value.nx or 0), -(value.ny or 0), -(value.nz or 0)
            else
                nx, ny, nz = Policy.select(value, geometry[vertex], state.normalMethod or 1)
            end
            if nx then
                value.nx, value.ny, value.nz = nx, ny, nz
                meshD:setVertex(frame, subset, vertex, value)
                edits[#edits + 1] = {
                    frame = frame, subset = subset, vertex = vertex,
                    nx = nx, ny = ny, nz = nz,
                }
                changed = changed + 1
            end
        end
    end
    return edits, changed
end

function M.applyVertex(meshD, frame, subset, vertex, state)
    local vertices, count, geometry = loadVerticesAndGeometry(meshD, frame, subset, state)
    local value = vertices[vertex]
    if not value or vertex > count then return nil end
    local nx, ny, nz = Policy.select(value, geometry[vertex], state.normalMethod or 1)
    if not nx then return nil end
    value.nx, value.ny, value.nz = nx, ny, nz
    meshD:setVertex(frame, subset, vertex, value)
    return {frame = frame, subset = subset, vertex = vertex, nx = nx, ny = ny, nz = nz}
end

return M
