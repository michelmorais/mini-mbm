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

   Mesh Frame Editor normal visualization.

]]--

local M = {}

local MAX_SEGMENTS = 500

local function unit(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    if length <= 1e-8 then return nil end
    return x / length, y / length, z / length
end

local function rotate(x, y, z, transform)
    x = x * (transform.sx or 1)
    y = y * (transform.sy or 1)
    z = z * (transform.sz or 1)
    local rx = math.rad(transform.rx or 0)
    local ry = math.rad(transform.ry or 0)
    local rz = math.rad(transform.rz or 0)
    if rz ~= 0 then
        local c, s = math.cos(rz), math.sin(rz)
        x, y = x * c - y * s, x * s + y * c
    end
    if ry ~= 0 then
        local c, s = math.cos(ry), math.sin(ry)
        x, z = x * c + z * s, -x * s + z * c
    end
    if rx ~= 0 then
        local c, s = math.cos(rx), math.sin(rx)
        y, z = y * c - z * s, y * s + z * c
    end
    return x, y, z
end

function M.destroy(state, dpCall)
    local visualization = state.normalViz
    if not visualization then
        state.normalViz = {objects = {}, dirty = true}
        return
    end
    for _, object in ipairs(visualization.objects or {}) do
        dpCall(function() object:destroy() end)
    end
    visualization.objects = {}
    visualization.dirty = true
    visualization.segments = 0
end

function M.rebuild(state, options)
    M.destroy(state, options.dpCall)
    if not options.hasNormals then
        state.normalViz = {objects = {}, dirty = false, segments = 0}
        return
    end

    local entries = {}
    local totalVertices = 0
    for _, instance in ipairs(options.project.instances or {}) do
        if options.instanceRenderable(instance) then
            local target = options.targetRef(options.instanceFrame(instance), options.instanceSubset(instance))
            if target then
                local okCount, count = options.dpCall(function()
                    return target.asset:getTotalVertex(target.sourceFrame, target.sourceSubset)
                end)
                if okCount and count and count > 0 then
                    entries[#entries + 1] = {instance = instance, target = target, count = count}
                    totalVertices = totalVertices + count
                end
            end
        end
    end
    if #entries == 0 then
        state.normalViz = {objects = {}, dirty = false, segments = 0}
        return
    end

    local good = line:new('3d', 0, 0, 0)
    local bad = line:new('3d', 0, 0, 0)
    good:setColor(0, 1, 0)
    bad:setColor(1, 0, 0)
    good.alwaysRender, bad.alwaysRender = true, true
    good.alwaysOnTop, bad.alwaysOnTop = true, true
    local sampleStride = math.max(1, math.ceil(totalVertices / MAX_SEGMENTS))
    local globalVertex = 0
    local segments = 0

    for _, entry in ipairs(entries) do
        if segments >= MAX_SEGMENTS then break end
        local target = entry.target
        local okVertices, vertices = options.dpCall(function()
            return target.asset:getVertex(target.sourceFrame, target.sourceSubset, 1, entry.count)
        end)
        if okVertices and vertices then
            local okGeometry, geometry = options.dpCall(function()
                return options.normalOps.geometry(target.asset, target.sourceFrame, target.sourceSubset)
            end)
            if not okGeometry then geometry = {} end
            local bounds = options.sourceBoundsForInstance(entry.instance) or {
                minX = 0, minY = 0, minZ = 0, maxX = 0, maxY = 0, maxZ = 0, diagonal = 50,
            }
            local diagonal = bounds and bounds.diagonal or 50
            local length = math.max(2, math.min(diagonal * 0.05, 500))
            local transform = options.effectiveInstanceTransform(entry.instance)
            for vertex, value in ipairs(vertices) do
                globalVertex = globalVertex + 1
                if segments < MAX_SEGMENTS and (globalVertex - 1) % sampleStride == 0 then
                    local nx, ny, nz = unit(value.nx or 0, value.ny or 0, value.nz or 0)
                    if nx then
                        local startX, startY, startZ = options.transformPoint(bounds,
                            value.x, value.y, value.z, transform)
                        local endNX, endNY, endNZ = rotate(nx, ny, nz, transform)
                        endNX, endNY, endNZ = unit(endNX, endNY, endNZ)
                        local targetLine = good
                        local face = geometry and geometry[vertex]
                        if face and endNX * face.x + endNY * face.y + endNZ * face.z <= 0 then
                            targetLine = bad
                        end
                        targetLine:add({startX, startY, startZ,
                            startX + endNX * length, startY + endNY * length, startZ + endNZ * length})
                        segments = segments + 1
                    end
                end
            end
        end
    end

    state.normalViz = {objects = {good, bad}, dirty = false, segments = segments}
end

return M
