--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to     |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR|
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Oriented volume constraints used by mesh morph transition authoring.
]]--

local M = {}
M.MAX_VOLUME_PAIRS = 16

local function finite(value)
    return type(value) == 'number' and value == value and
        value ~= math.huge and value ~= -math.huge
end

local function vector(x, y, z)
    return {x = x, y = y, z = z}
end

local function boundsFromPoints(points)
    local bounds = {minX = math.huge, minY = math.huge, minZ = math.huge,
        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge}
    for _, point in ipairs(points) do
        bounds.minX = math.min(bounds.minX, point.x)
        bounds.minY = math.min(bounds.minY, point.y)
        bounds.minZ = math.min(bounds.minZ, point.z)
        bounds.maxX = math.max(bounds.maxX, point.x)
        bounds.maxY = math.max(bounds.maxY, point.y)
        bounds.maxZ = math.max(bounds.maxZ, point.z)
    end
    return bounds
end

local function rotate(box, x, y, z)
    local rotation = box.rotation
    local rx, ry, rz = math.rad(rotation.x), math.rad(rotation.y), math.rad(rotation.z)
    local cx, sx = math.cos(rx), math.sin(rx)
    local cy, sy = math.cos(ry), math.sin(ry)
    local cz, sz = math.cos(rz), math.sin(rz)
    local y1, z1 = cx * y - sx * z, sx * y + cx * z
    local x2, z2 = cy * x + sy * z1, -sy * x + cy * z1
    return cz * x2 - sz * y1, sz * x2 + cz * y1, z2
end

function M.newBox(bounds)
    bounds = type(bounds) == 'table' and bounds or {}
    local minX, maxX = tonumber(bounds.minX) or -0.5, tonumber(bounds.maxX) or 0.5
    local minY, maxY = tonumber(bounds.minY) or -0.5, tonumber(bounds.maxY) or 0.5
    local minZ, maxZ = tonumber(bounds.minZ) or -0.5, tonumber(bounds.maxZ) or 0.5
    local sizeX, sizeY, sizeZ = math.max(0.001, maxX - minX),
        math.max(0.001, maxY - minY), math.max(0.001, maxZ - minZ)
    return {
        center = vector((minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5),
        size = vector(sizeX, sizeY, sizeZ),
        rotation = vector(0, 0, 0)
    }
end

function M.newPair(sourceBounds, destinationBounds, name)
    return {
        name = name or 'Region 1',
        source = M.newBox(sourceBounds),
        destination = M.newBox(destinationBounds)
    }
end

function M.copyPairs(pairs)
    local result = {}
    for index, pair in ipairs(pairs or {}) do
        local function copyBox(box)
            return {
                center = vector(box.center.x, box.center.y, box.center.z),
                size = vector(box.size.x, box.size.y, box.size.z),
                rotation = vector(box.rotation.x, box.rotation.y, box.rotation.z)
            }
        end
        result[index] = {
            name = pair.name,
            source = copyBox(pair.source),
            destination = copyBox(pair.destination)
        }
    end
    return result
end

function M.containsXYZ(box, x, y, z)
    if not box or not box.center or not box.size or not box.rotation or
            not finite(x) or not finite(y) or not finite(z) then return false end
    local center, size = box.center, box.size
    local localX, localY, localZ = x - center.x, y - center.y, z - center.z
    local rx, ry, rz = math.rad(box.rotation.x), math.rad(box.rotation.y),
        math.rad(box.rotation.z)
    local cx, sx = math.cos(rx), math.sin(rx)
    local cy, sy = math.cos(ry), math.sin(ry)
    local cz, sz = math.cos(rz), math.sin(rz)
    local x1, y1 = cz * localX + sz * localY, -sz * localX + cz * localY
    local x2, z2 = cy * x1 - sy * localZ, sy * x1 + cy * localZ
    local y3, z3 = cx * y1 + sx * z2, -sx * y1 + cx * z2
    return math.abs(x2) <= size.x * 0.5 and math.abs(y3) <= size.y * 0.5 and
        math.abs(z3) <= size.z * 0.5
end

function M.contains(box, point)
    return point and M.containsXYZ(box, point.x, point.y, point.z) or false
end

function M.edgeWeight(box,point,falloff)
    if not box or not box.center or not box.size or not box.rotation or
            not point or not finite(point.x) or not finite(point.y) or
            not finite(point.z) then return 0 end
    local center,size=box.center,box.size
    local localX,localY,localZ=point.x-center.x,point.y-center.y,point.z-center.z
    local rx,ry,rz=math.rad(box.rotation.x),math.rad(box.rotation.y),
        math.rad(box.rotation.z)
    local cx,sx=math.cos(rx),math.sin(rx)
    local cy,sy=math.cos(ry),math.sin(ry)
    local cz,sz=math.cos(rz),math.sin(rz)
    local x1,y1=cz*localX+sz*localY,-sz*localX+cz*localY
    local x2,z2=cy*x1-sy*localZ,sy*x1+cy*localZ
    local y3,z3=cx*y1+sx*z2,-sx*y1+cx*z2
    local halfX,halfY,halfZ=size.x*0.5,size.y*0.5,size.z*0.5
    local edgeDistance=math.min(halfX-math.abs(x2),halfY-math.abs(y3),
        halfZ-math.abs(z3))
    if edgeDistance<0 then return 0 end
    local falloffAmount=math.max(0,math.min(1,tonumber(falloff) or 0))
    local fadeWidth=math.min(size.x,size.y,size.z)*0.5*falloffAmount
    if fadeWidth<=1e-8 then return 1 end
    local ratio=math.max(0,math.min(1,edgeDistance/fadeWidth))
    return ratio*ratio*(3-2*ratio)
end

function M.volume(box)
    if not box or not box.size then return math.huge end
    return box.size.x * box.size.y * box.size.z
end

function M.findPairIndex(pairs, sourceSide, point)
    local bestIndex, bestVolume
    for index, pair in ipairs(pairs or {}) do
        local box = pair[sourceSide]
        if M.contains(box, point) then
            local volume = M.volume(box)
            if not bestVolume or volume < bestVolume then
                bestIndex, bestVolume = index, volume
            end
        end
    end
    return bestIndex
end

function M.resolveTarget(pairs, sourceSide, globalIndex, regionIndices,
        regionPointFilters, point)
    local pairIndex = M.findPairIndex(pairs, sourceSide, point)
    if not pairIndex then return globalIndex, nil, nil end
    return regionIndices[pairIndex] or false, regionPointFilters[pairIndex], pairIndex
end

function M.worldCorners(box)
    if not box or not box.center or not box.size or not box.rotation then return nil end
    local center, size = box.center, box.size
    local corners = {}
    for xSign = -1, 1, 2 do
        for ySign = -1, 1, 2 do
            for zSign = -1, 1, 2 do
                local x, y, z = rotate(box, size.x * 0.5 * xSign,
                    size.y * 0.5 * ySign, size.z * 0.5 * zSign)
                corners[#corners + 1] = vector(center.x + x, center.y + y, center.z + z)
            end
        end
    end
    return corners
end

function M.faceVertices(box)
    local corners = M.worldCorners(box)
    if not corners then return {} end
    -- worldCorners orders the corners as (-x,-y,-z), (-x,-y,+z), and so on.
    -- Keep each triangle wound outward so the shape renders with normal face culling.
    local faces = {
        {2, 6, 8}, {2, 8, 4}, -- +Z
        {1, 3, 7}, {1, 7, 5}, -- -Z
        {1, 2, 4}, {1, 4, 3}, -- -X
        {5, 7, 8}, {5, 8, 6}, -- +X
        {1, 5, 6}, {1, 6, 2}, -- -Y
        {3, 4, 8}, {3, 8, 7}  -- +Y
    }
    local vertices = {}
    for _, face in ipairs(faces) do
        for _, index in ipairs(face) do
            local corner = corners[index]
            vertices[#vertices + 1] = corner.x
            vertices[#vertices + 1] = corner.y
            vertices[#vertices + 1] = corner.z
        end
    end
    return vertices
end

function M.worldBounds(box)
    local corners = M.worldCorners(box)
    return corners and boundsFromPoints(corners) or nil
end

function M.containsBounds(box, bounds)
    if not box or not bounds then return false end
    for xSign = -1, 1, 2 do
        for ySign = -1, 1, 2 do
            for zSign = -1, 1, 2 do
                if not M.containsXYZ(box,
                        xSign < 0 and bounds.minX or bounds.maxX,
                        ySign < 0 and bounds.minY or bounds.maxY,
                        zSign < 0 and bounds.minZ or bounds.maxZ) then
                    return false
                end
            end
        end
    end
    return true
end

function M.triangleAabbOverlapsBounds(triangle, bounds)
    if not triangle or not bounds then return false end
    return triangle.minX <= bounds.maxX and triangle.maxX >= bounds.minX and
        triangle.minY <= bounds.maxY and triangle.maxY >= bounds.minY and
        triangle.minZ <= bounds.maxZ and triangle.maxZ >= bounds.minZ
end

function M.buildTargetIndexes(topology, pairs, targetSide, includeTriangle,
        buildSurfaceIndex, globalSurfaceIndex)
    local indexes, pointFilters = {}, {}
    for index, pair in ipairs(pairs or {}) do
        local box = pair[targetSide]
        local boxBounds = M.worldBounds(box)
        pointFilters[index] = function(x, y, z)
            return M.containsXYZ(box, x, y, z)
        end
        local function includeVolumeTriangle(triangle)
            return (not includeTriangle or includeTriangle(triangle)) and
                M.triangleAabbOverlapsBounds(triangle, boxBounds)
        end
        local surfaceIndex
        if globalSurfaceIndex and M.containsBounds(box, topology.bounds) then
            surfaceIndex = globalSurfaceIndex
        else
            surfaceIndex = buildSurfaceIndex(topology, 12, includeVolumeTriangle)
        end
        indexes[index] = surfaceIndex or false
    end
    return indexes, pointFilters
end

function M.wireSegments(box)
    local corners = M.worldCorners(box)
    if not corners then return {} end
    local byCode = {}
    for xIndex = 0, 1 do
        for yIndex = 0, 1 do
            for zIndex = 0, 1 do
                local code = xIndex * 4 + yIndex * 2 + zIndex
                local cornerIndex = (xIndex * 4 + yIndex * 2 + zIndex) + 1
                byCode[code] = corners[cornerIndex]
            end
        end
    end
    local segments = {}
    for code = 0, 7 do
        for _, bit in ipairs({1, 2, 4}) do
            local neighbor = code ~ bit
            if neighbor > code then
                local first, second = byCode[code], byCode[neighbor]
                segments[#segments + 1] = {
                    first.x, first.y, first.z, second.x, second.y, second.z
                }
            end
        end
    end
    return segments
end

return M
