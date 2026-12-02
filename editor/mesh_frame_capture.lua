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

   Project-side subset capture. Geometry is changed only on a working mesh supplied by the caller.
]]--

local Volume = require 'mesh_debug_capture_volume'
local Islands = require 'mesh_debug_islands'
local M = {}

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function positionKey(v)
    return string.format('%.9g:%.9g:%.9g', v.x or 0, v.y or 0, v.z or 0)
end

local function group(vertices, triangles)
    local outputVertices, outputIndices, sources, remap = {}, {}, {}, {}
    for _, triangle in ipairs(triangles or {}) do
        for _, oldIndex in ipairs(triangle) do
            local newIndex = remap[oldIndex]
            if not newIndex then
                newIndex = #outputVertices + 1
                remap[oldIndex] = newIndex
                outputVertices[newIndex] = copy(vertices[oldIndex])
                sources[newIndex] = oldIndex
            end
            outputIndices[#outputIndices + 1] = newIndex
        end
    end
    return outputVertices, outputIndices, sources
end

local function buildIslands(triangles, vertices, mode, tolerance)
    if Islands and Islands.build then return Islands.build(triangles, vertices, mode, tolerance) end
    local toleranceSquared = (tonumber(tolerance) or 0) ^ 2
    local tokens = {}
    local function addToken(token, face)
        tokens[token] = tokens[token] or {}
        tokens[token][#tokens[token] + 1] = face
    end
    local function vertexTokens(index)
        local value = vertices[index]
        if mode == 'indices' then return {'i:' .. tostring(index)} end
        local result = {'p:' .. positionKey(value)}
        if mode == 'edges' then result[#result + 1] = 'i:' .. tostring(index) end
        return result
    end
    for face, triangle in ipairs(triangles) do
        for _, index in ipairs(triangle) do
            for _, token in ipairs(vertexTokens(index)) do addToken(token, face) end
        end
    end
    local function closeEnough(left, right)
        if toleranceSquared <= 0 then return left.x == right.x and left.y == right.y and left.z == right.z end
        local dx, dy, dz = left.x - right.x, left.y - right.y, left.z - right.z
        return dx * dx + dy * dy + dz * dz <= toleranceSquared
    end
    if mode ~= 'indices' and toleranceSquared > 0 then
        for left = 1, #vertices do
            for right = left + 1, #vertices do
                if closeEnough(vertices[left], vertices[right]) then
                    local token = 'p:' .. positionKey(vertices[left])
                    addToken(token, 0)
                end
            end
        end
    end
    local visited, result = {}, {}
    for start = 1, #triangles do
        if not visited[start] then
            local island, queue, head = {}, {start}, 1
            visited[start] = true
            while head <= #queue do
                local face = queue[head]
                head = head + 1
                island[#island + 1] = triangles[face]
                for _, index in ipairs(triangles[face]) do
                    for _, token in ipairs(vertexTokens(index)) do
                        for _, neighbor in ipairs(tokens[token] or {}) do
                            if neighbor > 0 and not visited[neighbor] then
                                visited[neighbor] = true
                                queue[#queue + 1] = neighbor
                            end
                        end
                    end
                end
            end
            result[#result + 1] = island
        end
    end
    table.sort(result, function(left, right) return #left > #right end)
    return result
end

local function pointInside(point, box)
    if box.type and box.type ~= 'cube' then return Volume.contains(point, {
        volumeType = box.type,
        aabbMin = {x = box.x - box.width * 0.5, y = box.y - box.height * 0.5, z = box.z - box.depth * 0.5},
        aabbMax = {x = box.x + box.width * 0.5, y = box.y + box.height * 0.5, z = box.z + box.depth * 0.5},
    }) end
    return point.x >= box.x - box.width * 0.5 and point.x <= box.x + box.width * 0.5 and
        point.y >= box.y - box.height * 0.5 and point.y <= box.y + box.height * 0.5 and
        point.z >= box.z - box.depth * 0.5 and point.z <= box.z + box.depth * 0.5
end

local function intersects(a, b, c, box)
    if box.type and box.type ~= 'cube' then
        local minX, minY, minZ = box.x - box.width * 0.5, box.y - box.height * 0.5, box.z - box.depth * 0.5
        local maxX, maxY, maxZ = box.x + box.width * 0.5, box.y + box.height * 0.5, box.z + box.depth * 0.5
        return Volume.intersects(a, b, c, {volumeType = box.type,
            aabbMin = {x = minX, y = minY, z = minZ}, aabbMax = {x = maxX, y = maxY, z = maxZ}})
    end
    local minX, minY, minZ = box.x - box.width * 0.5, box.y - box.height * 0.5, box.z - box.depth * 0.5
    local maxX, maxY, maxZ = box.x + box.width * 0.5, box.y + box.height * 0.5, box.z + box.depth * 0.5
    return math.max(a.x, b.x, c.x) >= minX and math.min(a.x, b.x, c.x) <= maxX and
        math.max(a.y, b.y, c.y) >= minY and math.min(a.y, b.y, c.y) <= maxY and
        math.max(a.z, b.z, c.z) >= minZ and math.min(a.z, b.z, c.z) <= maxZ
end

local function readSubset(asset, frame, subset, dpCall)
    local okVertices, vertexCount = dpCall(function() return asset:getTotalVertex(frame, subset) end)
    if not okVertices or not vertexCount or vertexCount < 1 then return nil, 'capture_analysis_failed' end
    local vertices = {}
    for index = 1, vertexCount do
        local ok, value = dpCall(function() return asset:getVertex(frame, subset, index) end)
        if not ok or not value then return nil, 'capture_analysis_failed' end
        vertices[index] = value
    end
    local okIndices, indexCount = dpCall(function() return asset:getTotalIndex(frame, subset) end)
    local indices = {}
    if okIndices and indexCount and indexCount > 0 then
        local ok, value = dpCall(function() return asset:getIndex(frame, subset) end)
        if not ok or type(value) ~= 'table' then return nil, 'capture_analysis_failed' end
        indices = value
    else
        for index = 1, #vertices do indices[index] = index end
    end
    local okTexture, texture = dpCall(function() return asset:getTexture(frame, subset) end)
    local materialTextures = {}
    for _, role in ipairs({'normal', 'specular', 'emissive', 'mask'}) do
        local ok, value = dpCall(function() return asset:getMaterialTexture(frame, subset, role) end)
        if ok and value and value ~= '' then materialTextures[role] = value end
    end
    return {frame = frame, subset = subset, vertices = vertices, indices = indices,
        texture = okTexture and texture or '', materialTextures = materialTextures}
end

function M.measureScale(asset, frame, subset, dpCall)
    local okVertices, vertexCount = dpCall(function() return asset:getTotalVertex(frame, subset) end)
    if not okVertices or not vertexCount or vertexCount < 1 then return nil end
    local okData, loaded = dpCall(function()
        return asset:getVertex(frame, subset, 1, vertexCount)
    end)
    if not okData or not loaded then return nil end
    local vertices = vertexCount == 1 and {loaded} or loaded
    if type(vertices) ~= 'table' then return nil end
    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    for _, vertex in ipairs(vertices) do
        minX, minY, minZ = math.min(minX, vertex.x), math.min(minY, vertex.y), math.min(minZ, vertex.z)
        maxX, maxY, maxZ = math.max(maxX, vertex.x), math.max(maxY, vertex.y), math.max(maxZ, vertex.z)
    end
    local okIndices, indexCount = dpCall(function() return asset:getTotalIndex(frame, subset) end)
    local indices = {}
    if okIndices and indexCount and indexCount > 0 then
        local ok, value = dpCall(function() return asset:getIndex(frame, subset) end)
        if not ok or type(value) ~= 'table' then return nil end
        indices = value
    else
        for index = 1, #vertices do indices[index] = index end
    end
    local edgeTotal, edgeCount, edgeMinimum = 0, 0, math.huge
    local function addEdge(first, second)
        local a, b = vertices[first], vertices[second]
        if not a or not b then return end
        local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
        local length = math.sqrt(dx * dx + dy * dy + dz * dz)
        if length > 1e-9 then
            edgeTotal, edgeCount = edgeTotal + length, edgeCount + 1
            edgeMinimum = math.min(edgeMinimum, length)
        end
    end
    for index = 1, #indices - 2, 3 do
        addEdge(indices[index], indices[index + 1])
        addEdge(indices[index + 1], indices[index + 2])
        addEdge(indices[index + 2], indices[index])
    end
    local diagonal = math.sqrt((maxX - minX) ^ 2 + (maxY - minY) ^ 2 + (maxZ - minZ) ^ 2)
    return {
        diagonal = diagonal,
        edgeMean = edgeCount > 0 and edgeTotal / edgeCount or 0,
        edgeMinimum = edgeCount > 0 and edgeMinimum or 0,
    }
end

local function selectedTriangles(data, operation)
    local triangles = {}
    for index = 1, #data.indices - 2, 3 do
        local triangle = {data.indices[index], data.indices[index + 1], data.indices[index + 2]}
        local a, b, c = data.vertices[triangle[1]], data.vertices[triangle[2]], data.vertices[triangle[3]]
        if a and b and c then
            local center = {x = (a.x + b.x + c.x) / 3, y = (a.y + b.y + c.y) / 3,
                z = (a.z + b.z + c.z) / 3}
            local mode = operation.algorithm or 'center'
            local take = mode == 'intersect' and intersects(a, b, c, operation.volume) or
                mode == 'entire' and pointInside(a, operation.volume) and pointInside(b, operation.volume) and
                    pointInside(c, operation.volume) or mode == 'vertex' and
                    (pointInside(a, operation.volume) or pointInside(b, operation.volume) or pointInside(c, operation.volume)) or
                pointInside(center, operation.volume)
            if take then triangles[#triangles + 1] = triangle end
        end
    end
    return triangles
end

local function resolve(data, operation, triangles)
    local islands = buildIslands(triangles, data.vertices, operation.autoMode or 'edges', operation.tolerance or 0)
    local partitions, kept, removed = {}, {}, 0
    local largest = islands[1] and #islands[1] or 0
    for index, island in ipairs(islands) do
        local keep = not operation.filterIslands or index == 1 or
            #island >= largest * (operation.threshold or 10) * 0.01
        if operation.auto and #island < (operation.minFaces or 1) then keep = false end
        if keep then
            partitions[#partitions + 1] = island
            for _, triangle in ipairs(island) do kept[#kept + 1] = triangle end
        else
            removed = removed + 1
        end
    end
    if operation.auto and #partitions == 0 then return nil end
    local used = {}
    for _, triangle in ipairs(kept) do
        for _, index in ipairs(triangle) do used[index] = true end
    end
    local vertexCount = 0
    for _ in pairs(used) do vertexCount = vertexCount + 1 end
    return {groups = {{frame = data.frame, subset = data.subset, vertices = data.vertices,
        indices = data.indices, texture = data.texture, materialTextures = data.materialTextures,
        triangles = kept, partitions = operation.auto and partitions or nil}},
        faces = #kept, vertices = vertexCount, islands = #islands, removed = removed,
        subsets = operation.auto and #partitions or 1}
end

function M.newOperation(frame, subset, volume, destinationFrame)
    local safeVolume = copy(volume or {})
    safeVolume.type = safeVolume.type == 'sphere' and 'sphere' or
        safeVolume.type == 'cylinder' and 'cylinder' or 'cube'
    for _, field in ipairs({'width', 'height', 'depth'}) do
        safeVolume[field] = math.max(0.01, tonumber(safeVolume[field]) or 0.01)
    end
    return {frame = frame, subset = subset, destinationFrame = destinationFrame or frame,
        volume = safeVolume, algorithm = 'center',
        filterIslands = false, threshold = 10, auto = false, autoMode = 'edges',
        tolerance = 0, minFaces = 1}
end

function M.analyze(asset, operation, dpCall)
    if not asset or not operation or not operation.volume and not operation.auto then
        return nil, 'capture_analysis_failed'
    end
    local data, errorMessage = readSubset(asset, operation.frame, operation.subset, dpCall)
    if not data then return nil, errorMessage end
    local algorithms = {}
    if operation.auto then
        algorithms[1] = {id = 'auto', label = 'AutoCapture', groups = {}}
        local triangles = {}
        for index = 1, #data.indices - 2, 3 do
            triangles[#triangles + 1] = {data.indices[index], data.indices[index + 1], data.indices[index + 2]}
        end
        local result = resolve(data, operation, triangles)
        if result then algorithms[1].resolved = result end
    else
        local names = {
            {id = 'center', label = 'Face Center (default)'}, {id = 'entire', label = 'Entire Face'},
            {id = 'vertex', label = 'Any Vertex'}, {id = 'intersect', label = 'Intersecting Face'},
        }
        for _, item in ipairs(names) do
            local localOperation = copy(operation)
            localOperation.algorithm = item.id
            local triangles = selectedTriangles(data, localOperation)
            algorithms[#algorithms + 1] = {id = item.id, label = item.label, groups = {},
                resolved = resolve(data, localOperation, triangles)}
        end
    end
    return {algorithms = algorithms, selected = 1, data = data, auto = operation.auto == true}
end

local function setTextures(asset, frame, subset, data)
    asset:setTexture(frame, subset, data.texture or '')
    for role, value in pairs(data.materialTextures or {}) do asset:setMaterialTexture(frame, subset, role, value) end
end

function M.validateTopologySupport(asset, dpCall)
    local okFacial, facialTargets = dpCall(function() return asset:getTotalFacialTargets() end)
    if not okFacial then return false, 'mfe_capture_facial_unsupported' end
    if (tonumber(facialTargets) or 0) > 0 then return false, 'mfe_capture_facial_unsupported' end
    local okArticulated, articulatedParts = dpCall(function() return asset:getTotalArticulatedParts() end)
    if not okArticulated then return false, 'mfe_capture_articulated_unsupported' end
    if (tonumber(articulatedParts) or 0) > 0 then return false, 'mfe_capture_articulated_unsupported' end
    return true
end

local function snapshotSkeletalWeights(asset, dpCall)
    local okHas, hasWeights = dpCall(function() return asset:hasSkeletalVertexWeights() end)
    if not okHas then return nil, 'capture_weights_failed' end
    if not hasWeights then return nil end
    local okSubsets, totalSubsets = dpCall(function() return asset:getTotalSubset(1) end)
    if not okSubsets or not totalSubsets then return nil, 'capture_weights_failed' end
    local subsets = {}
    for subset = 1, totalSubsets do
        local weights = {}
        local okVertices, totalVertices = dpCall(function()
            return asset:getTotalVertex(1, subset)
        end)
        if not okVertices or not totalVertices then return nil, 'capture_weights_failed' end
        for vertex = 1, totalVertices do
            local okWeight, name1, weight1, name2, weight2, name3, weight3, name4, weight4 = dpCall(function()
                return asset:getSkeletalVertexWeight(vertex, subset)
            end)
            if not okWeight or not name1 then return nil, 'capture_weights_failed' end
            weights[vertex] = {
                [1] = name1, [2] = weight1, [3] = name2, [4] = weight2,
                [5] = name3, [6] = weight3, [7] = name4, [8] = weight4,
            }
        end
        subsets[subset] = weights
    end
    return subsets
end

local function restoreSkeletalWeights(asset, subsets, dpCall)
    if not subsets then return true end
    local okHas, hasWeights = dpCall(function() return asset:hasSkeletalVertexWeights() end)
    if not okHas then return false end
    if hasWeights then
        local okRemove = dpCall(function() return asset:removeSkeletalVertexWeights() end)
        if not okRemove then return false end
    end
    local okInitialize = dpCall(function() return asset:initializeSkeletalVertexWeights(1) end)
    if not okInitialize then return false end
    local edits = {}
    for subset, weights in ipairs(subsets) do
        for vertex, weight in ipairs(weights) do
            edits[#edits + 1] = {
                subset = subset, [1] = vertex,
                [2] = weight[1], [3] = weight[2], [4] = weight[3], [5] = weight[4],
                [6] = weight[5], [7] = weight[6], [8] = weight[7], [9] = weight[8],
            }
        end
    end
    local okSet, setResult = dpCall(function()
        return asset:setSkeletalVertexWeightsBatch(edits)
    end)
    return okSet and setResult == true
end

function M.apply(asset, resolved, dpCall)
    if not asset or not resolved or not resolved.groups or #resolved.groups == 0 then return nil, 'capture_no_faces' end
    local topologySupported, topologyError = M.validateTopologySupport(asset, dpCall)
    if not topologySupported then return nil, topologyError end
    local groupData = resolved.groups[1]
    local weightSubsets, weightError = snapshotSkeletalWeights(asset, dpCall)
    if weightError then return nil, weightError end
    if weightSubsets and groupData.frame ~= 1 then return nil, 'capture_weights_failed' end
    local selected = {}
    for _, triangle in ipairs(groupData.triangles or {}) do selected[table.concat(triangle, ':')] = true end
    local outside = {}
    for index = 1, #groupData.indices - 2, 3 do
        local triangle = {groupData.indices[index], groupData.indices[index + 1], groupData.indices[index + 2]}
        if not selected[table.concat(triangle, ':')] then outside[#outside + 1] = triangle end
    end
    local sourceWeights = weightSubsets and table.remove(weightSubsets, groupData.subset) or nil
    if weightSubsets and not sourceWeights then return nil, 'capture_weights_failed' end
    if weightSubsets then
        local okRemove = dpCall(function() return asset:removeSkeletalVertexWeights() end)
        if not okRemove then return nil, 'capture_weights_failed' end
    end
    local function append(triangles)
        local vertices, indices, sources = group(groupData.vertices, triangles)
        local subset = asset:addSubSet(groupData.frame)
        asset:addVertex(groupData.frame, subset, vertices)
        asset:addIndex(groupData.frame, subset, indices)
        setTextures(asset, groupData.frame, subset, groupData)
        if weightSubsets then
            local weights = {}
            for _, sourceIndex in ipairs(sources) do weights[#weights + 1] = sourceWeights[sourceIndex] end
            weightSubsets[#weightSubsets + 1] = weights
        end
        return subset
    end
    local sourceSubset = groupData.subset
    local partitions = groupData.partitions or {groupData.triangles}
    local beforeCount = asset:getTotalSubset(groupData.frame) or 0
    asset:removeSubset(groupData.frame, sourceSubset)
    if #outside > 0 then append(outside) end
    local created = {}
    for _, partition in ipairs(partitions) do created[#created + 1] = append(partition) end
    if weightSubsets and not restoreSkeletalWeights(asset, weightSubsets, dpCall) then
        return nil, 'capture_weights_failed'
    end
    local okValid, valid = dpCall(function() return asset:check() end)
    if not okValid or not valid then return nil, 'capture_analysis_failed' end
    return {created = created, beforeCount = beforeCount, faces = resolved.faces, subsets = #created}
end

function M.volumeGeometry(volume)
    local hw, hh, hd = math.max(volume.width, 0.01) * 0.5,
        math.max(volume.height, 0.01) * 0.5, math.max(volume.depth, 0.01) * 0.5
    return Volume.geometry(volume.type or 'cube', hw, hh, hd)
end

function M.doubleSided(vertices)
    return Volume.doubleSided(vertices)
end

function M.cubeGeometry(width, height, depth)
    local hw, hh, hd = width * 0.5, height * 0.5, depth * 0.5
    local corners = {
        {x = -hw, y = -hh, z = hd}, {x = -hw, y = hh, z = hd},
        {x = hw, y = hh, z = hd}, {x = hw, y = -hh, z = hd},
        {x = -hw, y = -hh, z = -hd}, {x = -hw, y = hh, z = -hd},
        {x = hw, y = hh, z = -hd}, {x = hw, y = -hh, z = -hd},
    }
    local faces = {{1, 2, 3}, {1, 3, 4}, {5, 7, 6}, {5, 8, 7},
        {5, 6, 2}, {5, 2, 1}, {4, 3, 7}, {4, 7, 8},
        {2, 6, 7}, {2, 7, 3}, {5, 1, 4}, {5, 4, 8}}
    local vertices = {}
    for _, face in ipairs(faces) do
        for _, index in ipairs(face) do
            local point = corners[index]
            vertices[#vertices + 1] = point.x
            vertices[#vertices + 1] = point.y
            vertices[#vertices + 1] = point.z
        end
    end
    return vertices
end

function M.volumeBounds(volume)
    return {x = volume.x, y = volume.y, z = volume.z,
        width = math.max(volume.width, 0.01), height = math.max(volume.height, 0.01),
        depth = math.max(volume.depth, 0.01)}
end

return M
