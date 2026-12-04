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

   Infinite-plane mesh slicing for the Mesh Frame Editor.
]]--

local M = {}
local EPSILON = 1e-7

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function rotate(x, y, z, rx, ry, rz)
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

local function inverseRotate(x, y, z, rx, ry, rz)
    if rx ~= 0 then
        local c, s = math.cos(-rx), math.sin(-rx)
        y, z = y * c - z * s, y * s + z * c
    end
    if ry ~= 0 then
        local c, s = math.cos(-ry), math.sin(-ry)
        x, z = x * c + z * s, -x * s + z * c
    end
    if rz ~= 0 then
        local c, s = math.cos(-rz), math.sin(-rz)
        x, y = x * c - y * s, x * s + y * c
    end
    return x, y, z
end

local function operationAngles(operation)
    local volume = operation.volume or operation
    return math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0)
end

local function toLocal(vertex, operation)
    local volume = operation.volume or operation
    local rx, ry, rz = operationAngles(operation)
    local x, y, z = inverseRotate((vertex.x or 0) - (volume.x or 0),
        (vertex.y or 0) - (volume.y or 0), (vertex.z or 0) - (volume.z or 0), rx, ry, rz)
    return x, y, z
end

local function interpolate(left, right, amount)
    local result = {}
    for key, value in pairs(left) do
        if key ~= '_sliceLocalX' and key ~= '_sliceWeight' then
            local other = right[key]
            if type(value) == 'number' and type(other) == 'number' then
                result[key] = value + (other - value) * amount
            else
                result[key] = copy(value)
            end
        end
    end
    for key, value in pairs(right) do
        if result[key] == nil and key ~= '_sliceLocalX' and key ~= '_sliceWeight' then
            result[key] = copy(value)
        end
    end
    result.x = (left.x or 0) + ((right.x or 0) - (left.x or 0)) * amount
    result.y = (left.y or 0) + ((right.y or 0) - (left.y or 0)) * amount
    result.z = (left.z or 0) + ((right.z or 0) - (left.z or 0)) * amount
    if left._sliceLocalY and right._sliceLocalY then
        result._sliceLocalY = left._sliceLocalY + (right._sliceLocalY - left._sliceLocalY) * amount
        result._sliceLocalZ = left._sliceLocalZ + (right._sliceLocalZ - left._sliceLocalZ) * amount
    end
    result._sliceWeight = {}
    local a, b = left._sliceWeight, right._sliceWeight
    if a and b then
        local byName = {}
        for index = 1, 4 do
            if a[index * 2 - 1] then byName[a[index * 2 - 1]] = (byName[a[index * 2 - 1]] or 0) +
                (a[index * 2] or 0) * (1 - amount) end
            if b[index * 2 - 1] then byName[b[index * 2 - 1]] = (byName[b[index * 2 - 1]] or 0) +
                (b[index * 2] or 0) * amount end
        end
        local names = {}
        for name in pairs(byName) do names[#names + 1] = name end
        table.sort(names, function(one, two) return byName[one] > byName[two] end)
        local total = 0
        for index = 1, math.min(4, #names) do
            result._sliceWeight[index * 2 - 1] = names[index]
            result._sliceWeight[index * 2] = byName[names[index]]
            total = total + byName[names[index]]
        end
        if total > EPSILON then
            for index = 1, math.min(4, #names) do
                result._sliceWeight[index * 2] = result._sliceWeight[index * 2] / total
            end
        end
    elseif a then
        result._sliceWeight = copy(a)
    elseif b then
        result._sliceWeight = copy(b)
    end
    return result
end

local function stampLocal(vertex, operation)
    local x, y, z = toLocal(vertex, operation)
    vertex._sliceLocalX, vertex._sliceLocalY, vertex._sliceLocalZ = x, y, z
    return vertex
end

local function clipPolygon(polygon, boundary, keepLess)
    local output = {}
    local previous = polygon[#polygon]
    if not previous then return output end
    local previousInside
    if keepLess then
        previousInside = previous._sliceLocalX <= boundary + EPSILON
    else
        previousInside = previous._sliceLocalX >= boundary - EPSILON
    end
    for _, current in ipairs(polygon) do
        local currentInside
        if keepLess then
            currentInside = current._sliceLocalX <= boundary + EPSILON
        else
            currentInside = current._sliceLocalX >= boundary - EPSILON
        end
        if currentInside ~= previousInside then
            local denominator = current._sliceLocalX - previous._sliceLocalX
            local amount = math.abs(denominator) > EPSILON and
                (boundary - previous._sliceLocalX) / denominator or 0
            local crossing = interpolate(previous, current, math.max(0, math.min(1, amount)))
            crossing._sliceLocalX = boundary
            output[#output + 1] = crossing
        end
        if currentInside then output[#output + 1] = current end
        previous, previousInside = current, currentInside
    end
    return output
end

local function deduplicate(points)
    local result = {}
    for _, point in ipairs(points) do
        local duplicate = false
        for _, other in ipairs(result) do
            local dx, dy, dz = point.x - other.x, point.y - other.y, point.z - other.z
            if dx * dx + dy * dy + dz * dz <= EPSILON * EPSILON then duplicate = true; break end
        end
        if not duplicate then result[#result + 1] = point end
    end
    return result
end

local function edgeCrossing(left, right, boundary)
    local a, b = left._sliceLocalX - boundary, right._sliceLocalX - boundary
    if math.abs(a) <= EPSILON and math.abs(b) <= EPSILON then return nil end
    if math.abs(a) <= EPSILON then return copy(left) end
    if math.abs(b) <= EPSILON then return copy(right) end
    if a * b >= 0 then return nil end
    local amount = -a / (b - a)
    local result = interpolate(left, right, amount)
    result._sliceLocalX = boundary
    return result
end

local function collectSegments(triangle, boundary, segments)
    local points = {}
    for _, edge in ipairs({{triangle[1], triangle[2]}, {triangle[2], triangle[3]},
            {triangle[3], triangle[1]}}) do
        local point = edgeCrossing(edge[1], edge[2], boundary)
        if point then points[#points + 1] = point end
    end
    points = deduplicate(points)
    if #points == 2 then segments[#segments + 1] = points end
end

local function pointKey(point)
    -- Adjacent triangles can compute the same cut point with a few ulps of drift.
    -- Quantizing to 1e-5 keeps those endpoints in the same contour without
    -- making the geometric clipping tolerance itself overly permissive.
    return string.format('%.5f:%.5f:%.5f', point.x, point.y, point.z)
end

local function buildLoops(segments)
    local links, points = {}, {}
    local function addLink(left, right, segmentIndex)
        local a, b = pointKey(left), pointKey(right)
        points[a], points[b] = left, right
        links[a], links[b] = links[a] or {}, links[b] or {}
        links[a][#links[a] + 1] = {key = b, segment = segmentIndex}
        links[b][#links[b] + 1] = {key = a, segment = segmentIndex}
    end
    for segmentIndex, segment in ipairs(segments) do addLink(segment[1], segment[2], segmentIndex) end
    local used, loops = {}, {}
    for segmentIndex, segment in ipairs(segments) do
        if not used[segmentIndex] then
            used[segmentIndex] = true
            local first, current = pointKey(segment[1]), pointKey(segment[2])
            local loop = {segment[1], segment[2]}
            local guard = 0
            while current ~= first and guard < #segments + 2 do
                guard = guard + 1
                local nextLink
                for _, link in ipairs(links[current] or {}) do
                    if not used[link.segment] then nextLink = link; break end
                end
                if not nextLink then break end
                used[nextLink.segment] = true
                current = nextLink.key
                if current ~= first then loop[#loop + 1] = points[current] end
            end
            if #loop >= 3 and current == first then loops[#loops + 1] = loop end
        end
    end
    if #loops == 0 and #segments >= 2 then
        -- Some authored meshes have an open/non-manifold boundary. The cut
        -- still needs a drawable closure, so use the available contour points
        -- as a best-effort polygon instead of silently dropping the cap.
        local fallback = {}
        local centerY, centerZ = 0, 0
        for _, point in pairs(points) do
            fallback[#fallback + 1] = point
            centerY, centerZ = centerY + point._sliceLocalY, centerZ + point._sliceLocalZ
        end
        if #fallback >= 3 then
            centerY, centerZ = centerY / #fallback, centerZ / #fallback
            table.sort(fallback, function(left, right)
                return math.atan(left._sliceLocalZ - centerZ, left._sliceLocalY - centerY) <
                    math.atan(right._sliceLocalZ - centerZ, right._sliceLocalY - centerY)
            end)
            loops[1] = fallback
        end
    end
    return loops
end

local function area(loop)
    local result = 0
    for index, point in ipairs(loop) do
        local nextPoint = loop[index % #loop + 1]
        result = result + point._sliceLocalY * nextPoint._sliceLocalZ -
            nextPoint._sliceLocalY * point._sliceLocalZ
    end
    return result * 0.5
end

local function insideTriangle(point, a, b, c, sign)
    local ab = (b._sliceLocalY - a._sliceLocalY) * (point._sliceLocalZ - a._sliceLocalZ) -
        (b._sliceLocalZ - a._sliceLocalZ) * (point._sliceLocalY - a._sliceLocalY)
    local bc = (c._sliceLocalY - b._sliceLocalY) * (point._sliceLocalZ - b._sliceLocalZ) -
        (c._sliceLocalZ - b._sliceLocalZ) * (point._sliceLocalY - b._sliceLocalY)
    local ca = (a._sliceLocalY - c._sliceLocalY) * (point._sliceLocalZ - c._sliceLocalZ) -
        (a._sliceLocalZ - c._sliceLocalZ) * (point._sliceLocalY - c._sliceLocalY)
    return sign * ab >= -EPSILON and sign * bc >= -EPSILON and sign * ca >= -EPSILON
end

local function triangulate(loop)
    local indices = {}
    local polygon = {}
    for index = 1, #loop do polygon[index] = index end
    local sign = area(loop) >= 0 and 1 or -1
    while #polygon > 2 do
        local found = false
        for position = 1, #polygon do
            local previous = polygon[(position - 2) % #polygon + 1]
            local current = polygon[position]
            local nextPosition = position % #polygon + 1
            local nextIndex = polygon[nextPosition]
            local a, b, c = loop[previous], loop[current], loop[nextIndex]
            local cross = (b._sliceLocalY - a._sliceLocalY) * (c._sliceLocalZ - a._sliceLocalZ) -
                (b._sliceLocalZ - a._sliceLocalZ) * (c._sliceLocalY - a._sliceLocalY)
            if sign * cross > EPSILON then
                local ear = true
                for _, candidate in ipairs(polygon) do
                    if candidate ~= previous and candidate ~= current and candidate ~= nextIndex and
                            insideTriangle(loop[candidate], a, b, c, sign) then ear = false; break end
                end
                if ear then
                    indices[#indices + 1] = {previous, current, nextIndex}
                    table.remove(polygon, position)
                    found = true
                    break
                end
            end
        end
        if not found then
            for index = 2, #polygon - 1 do
                indices[#indices + 1] = {polygon[1], polygon[index], polygon[index + 1]}
            end
            break
        end
    end
    return indices
end

local function planarCapLoop(loop)
    local minY, maxY = math.huge, -math.huge
    local minZ, maxZ = math.huge, -math.huge
    for _, point in ipairs(loop) do
        minY, maxY = math.min(minY, point._sliceLocalY), math.max(maxY, point._sliceLocalY)
        minZ, maxZ = math.min(minZ, point._sliceLocalZ), math.max(maxZ, point._sliceLocalZ)
    end
    local sizeY = math.max(maxY - minY, EPSILON)
    local sizeZ = math.max(maxZ - minZ, EPSILON)
    local mapped = {}
    for index, point in ipairs(loop) do
        local copyPoint = copy(point)
        copyPoint.u = (point._sliceLocalY - minY) / sizeY
        copyPoint.v = (point._sliceLocalZ - minZ) / sizeZ
        mapped[index] = copyPoint
    end
    return mapped
end

local function appendTriangle(geometry, triangle, normal, isCap)
    local first = #geometry.vertices + 1
    for _, source in ipairs(triangle) do
        local vertex = copy(source)
        vertex._sliceLocalX, vertex._sliceLocalY, vertex._sliceLocalZ, vertex._sliceWeight = nil, nil, nil, nil
        if normal then vertex.nx, vertex.ny, vertex.nz = normal.x, normal.y, normal.z end
        geometry.vertices[#geometry.vertices + 1] = vertex
        geometry.weights[#geometry.weights + 1] = source._sliceWeight and copy(source._sliceWeight) or nil
    end
    geometry.indices[#geometry.indices + 1] = first
    geometry.indices[#geometry.indices + 1] = first + 1
    geometry.indices[#geometry.indices + 1] = first + 2
    if isCap then
        geometry.capFaces = geometry.capFaces + 1
        local capFirst = #geometry.capVertices + 1
        for index = first, first + 2 do geometry.capVertices[#geometry.capVertices + 1] = copy(geometry.vertices[index]) end
        geometry.capVertexRefs[#geometry.capVertexRefs + 1] = first
        geometry.capVertexRefs[#geometry.capVertexRefs + 1] = first + 1
        geometry.capVertexRefs[#geometry.capVertexRefs + 1] = first + 2
        geometry.capIndices[#geometry.capIndices + 1] = capFirst
        geometry.capIndices[#geometry.capIndices + 1] = capFirst + 1
        geometry.capIndices[#geometry.capIndices + 1] = capFirst + 2
    end
end

local function addCap(geometry, loop, operation, normalSign, useSourceUvs)
    if not useSourceUvs then loop = planarCapLoop(loop) end
    local triangles = triangulate(loop)
    local rx, ry, rz = operationAngles(operation)
    local nx, ny, nz = rotate(normalSign, 0, 0, rx, ry, rz)
    for _, triangle in ipairs(triangles) do
        local ordered = {loop[triangle[1]], loop[triangle[2]], loop[triangle[3]]}
        local signed = (ordered[2]._sliceLocalY - ordered[1]._sliceLocalY) *
            (ordered[3]._sliceLocalZ - ordered[1]._sliceLocalZ) -
            (ordered[2]._sliceLocalZ - ordered[1]._sliceLocalZ) *
            (ordered[3]._sliceLocalY - ordered[1]._sliceLocalY)
        if normalSign * signed < 0 then ordered[2], ordered[3] = ordered[3], ordered[2] end
        appendTriangle(geometry, ordered, {x = nx, y = ny, z = nz}, true)
    end
end

local function readWeights(asset, frame, subset, count, dpCall)
    local ok, hasWeights = dpCall(function() return asset:hasSkeletalVertexWeights() end)
    if not ok or not hasWeights then return nil end
    if frame ~= 1 then return nil, 'capture_weights_failed' end
    local weights = {}
    for vertex = 1, count do
        local called, name1, weight1, name2, weight2, name3, weight3, name4, weight4 = dpCall(function()
            return asset:getSkeletalVertexWeight(vertex, subset)
        end)
        if not called or not name1 then return nil, 'capture_weights_failed' end
        weights[vertex] = {name1, weight1, name2, weight2, name3, weight3, name4, weight4}
    end
    return weights
end

local function readSubset(asset, operation, dpCall)
    local frame, subset = operation.frame, operation.subset
    local okCount, count = dpCall(function() return asset:getTotalVertex(frame, subset) end)
    if not okCount or not count or count < 1 then return nil, 'slice_analysis_failed' end
    local vertices = {}
    for index = 1, count do
        local ok, vertex = dpCall(function() return asset:getVertex(frame, subset, index) end)
        if not ok or not vertex then return nil, 'slice_analysis_failed' end
        vertices[index] = stampLocal(vertex, operation)
    end
    local okIndices, totalIndices = dpCall(function() return asset:getTotalIndex(frame, subset) end)
    local indices = {}
    if okIndices and totalIndices and totalIndices > 0 then
        local ok, loaded = dpCall(function() return asset:getIndex(frame, subset) end)
        if not ok or type(loaded) ~= 'table' then return nil, 'slice_analysis_failed' end
        indices = loaded
    else
        for index = 1, count do indices[index] = index end
    end
    local weights, weightError = readWeights(asset, frame, subset, count, dpCall)
    if weightError then return nil, weightError end
    if weights then
        for index, vertex in ipairs(vertices) do vertex._sliceWeight = weights[index] end
    end
    local okTexture, texture = dpCall(function() return asset:getTexture(frame, subset) end)
    local materialTextures = {}
    for _, role in ipairs({'normal', 'specular', 'emissive', 'mask'}) do
        local called, value = dpCall(function() return asset:getMaterialTexture(frame, subset, role) end)
        if called and value and value ~= '' then materialTextures[role] = value end
    end
    local textureName = okTexture and texture or ''
    return {frame = frame, subset = subset, vertices = vertices, indices = indices,
        texture = textureName, hasSourceUvs = textureName ~= '', materialTextures = materialTextures,
        weights = weights}
end

local function countFaces(geometry)
    return math.floor(#geometry.indices / 3)
end

local function applyCapUvTransform(geometry, options)
    if type(options) ~= 'table' then return end
    local scaleU, scaleV = options.scaleU or 1, options.scaleV or 1
    local offsetU, offsetV = options.offsetU or 0, options.offsetV or 0
    local flipU, flipV = options.flipU == true, options.flipV == true
    local rotation = math.rad(options.rotation or 0)
    local c, s = math.cos(rotation), math.sin(rotation)
    for index, vertex in ipairs(geometry.capVertices) do
        local u, v = vertex.u or 0, vertex.v or 0
        if flipU then u = 1 - u end
        if flipV then v = 1 - v end
        u, v = (u - 0.5) * scaleU + 0.5, (v - 0.5) * scaleV + 0.5
        local centeredU, centeredV = u - 0.5, v - 0.5
        vertex.u = centeredU * c - centeredV * s + 0.5 + offsetU
        vertex.v = centeredU * s + centeredV * c + 0.5 + offsetV
        local target = geometry.vertices[geometry.capVertexRefs[index]]
        if target then target.u, target.v = vertex.u, vertex.v end
    end
end

function M.newOperation(frame, subset, volume, destinationFrame, uv)
    local source = copy(volume or {})
    source.type = 'slice'
    source.width = math.max(0, tonumber(source.width) or 0)
    source.height = math.max(0.01, tonumber(source.height) or 0.01)
    source.depth = math.max(0.01, tonumber(source.depth) or 0.01)
    source.x, source.y, source.z = tonumber(source.x) or 0, tonumber(source.y) or 0, tonumber(source.z) or 0
    source.rx, source.ry, source.rz = tonumber(source.rx) or 0, tonumber(source.ry) or 0, tonumber(source.rz) or 0
    return {kind = 'slice', frame = frame, subset = subset, destinationFrame = destinationFrame or frame,
        volume = source, uv = copy(uv), sourcePath = ''}
end

function M.analyze(asset, operation, dpCall)
    local data, errorMessage = readSubset(asset, operation, dpCall)
    if not data then return nil, errorMessage end
    local volume = operation.volume or operation
    local half = math.max(0, tonumber(volume.width) or 0) * 0.5
    local negative, positive = {
        vertices = {}, indices = {}, weights = {}, capVertices = {}, capIndices = {}, capVertexRefs = {}, capFaces = 0,
    }, {
        vertices = {}, indices = {}, weights = {}, capVertices = {}, capIndices = {}, capVertexRefs = {}, capFaces = 0,
    }
    local negativeSegments, positiveSegments = {}, {}
    for index = 1, #data.indices - 2, 3 do
        local triangle = {data.vertices[data.indices[index]], data.vertices[data.indices[index + 1]],
            data.vertices[data.indices[index + 2]]}
        if triangle[1] and triangle[2] and triangle[3] then
            local left = clipPolygon(clipPolygon(triangle, -half, true), half, true)
            local right = clipPolygon(clipPolygon(triangle, half, false), -half, false)
            if #left >= 3 then
                for item = 2, #left - 1 do appendTriangle(negative, {left[1], left[item], left[item + 1]}) end
            end
            if #right >= 3 then
                for item = 2, #right - 1 do appendTriangle(positive, {right[1], right[item], right[item + 1]}) end
            end
            collectSegments(triangle, -half, negativeSegments)
            collectSegments(triangle, half, positiveSegments)
        end
    end
    local negativeLoops = buildLoops(negativeSegments)
    local positiveLoops = buildLoops(positiveSegments)
    for _, loop in ipairs(negativeLoops) do addCap(negative, loop, operation, 1, data.hasSourceUvs) end
    for _, loop in ipairs(positiveLoops) do addCap(positive, loop, operation, -1, data.hasSourceUvs) end
    applyCapUvTransform(negative, operation.uv)
    applyCapUvTransform(positive, operation.uv)
    if countFaces(negative) == 0 or countFaces(positive) == 0 then return nil, 'slice_no_two_sides' end
    return {groups = {
        {frame = data.frame, subset = data.subset, vertices = negative.vertices, indices = negative.indices,
            weights = negative.weights, capVertices = negative.capVertices, capIndices = negative.capIndices,
            capFaces = negative.capFaces, texture = data.texture,
            materialTextures = data.materialTextures},
        {frame = data.frame, subset = data.subset, vertices = positive.vertices, indices = positive.indices,
            weights = positive.weights, capVertices = positive.capVertices, capIndices = positive.capIndices,
            capFaces = positive.capFaces, texture = data.texture,
            materialTextures = data.materialTextures},
    }, faces = countFaces(negative) + countFaces(positive), subsets = 2,
    caps = negative.capFaces + positive.capFaces,
    contours = #negativeLoops + #positiveLoops,
    discarded = math.max(0, #data.indices / 3 - countFaces(negative) - countFaces(positive))}
end

local function setTextures(asset, frame, subset, data)
    asset:setTexture(frame, subset, data.texture or '')
    for role, value in pairs(data.materialTextures or {}) do asset:setMaterialTexture(frame, subset, role, value) end
end

local function snapshotWeights(asset, dpCall)
    local ok, hasWeights = dpCall(function() return asset:hasSkeletalVertexWeights() end)
    if not ok or not hasWeights then return nil end
    local totalSubsets = asset:getTotalSubset(1) or 0
    local result = {}
    for subset = 1, totalSubsets do
        local count = asset:getTotalVertex(1, subset) or 0
        result[subset] = {}
        for vertex = 1, count do
            local called, n1, w1, n2, w2, n3, w3, n4, w4 = dpCall(function()
                return asset:getSkeletalVertexWeight(vertex, subset)
            end)
            if not called or not n1 then return nil, 'capture_weights_failed' end
            result[subset][vertex] = {n1, w1, n2, w2, n3, w3, n4, w4}
        end
    end
    return result
end

local function restoreWeights(asset, weights, dpCall)
    if not weights then return true end
    local ok = dpCall(function() return asset:initializeSkeletalVertexWeights(1) end)
    if not ok then return false end
    local edits = {}
    for subset, vertices in ipairs(weights) do
        for vertex, weight in ipairs(vertices) do
            edits[#edits + 1] = {subset = subset, [1] = vertex,
                [2] = weight[1], [3] = weight[2], [4] = weight[3], [5] = weight[4],
                [6] = weight[5], [7] = weight[6], [8] = weight[7], [9] = weight[8]}
        end
    end
    local called, result = dpCall(function() return asset:setSkeletalVertexWeightsBatch(edits) end)
    return called and result == true
end

function M.apply(asset, resolved, dpCall)
    if not resolved or not resolved.groups or #resolved.groups ~= 2 then return nil, 'slice_no_two_sides' end
    local source = resolved.groups[1]
    local beforeCount = asset:getTotalSubset(source.frame) or 0
    local allWeights, weightError = snapshotWeights(asset, dpCall)
    if weightError then return nil, weightError end
    if allWeights then
        local removed = dpCall(function() return asset:removeSkeletalVertexWeights() end)
        if not removed then return nil, 'capture_weights_failed' end
    end
    local frame, sourceSubset = source.frame, source.subset
    asset:removeSubset(frame, sourceSubset)
    local restored = {}
    if allWeights then
        for subset = 1, beforeCount do
            if subset ~= sourceSubset then
                restored[#restored + 1] = allWeights[subset]
            end
        end
    end
    local created = {}
    for _, group in ipairs(resolved.groups) do
        local subset = asset:addSubSet(frame)
        if not subset then return nil, 'slice_apply_failed' end
        local vertices = {}
        for _, vertex in ipairs(group.vertices) do vertices[#vertices + 1] = copy(vertex) end
        local added = asset:addVertex(frame, subset, vertices)
        local indexed = asset:addIndex(frame, subset, group.indices)
        if not added or not indexed then return nil, 'slice_apply_failed' end
        setTextures(asset, frame, subset, group)
        created[#created + 1] = subset
        if allWeights then restored[#restored + 1] = group.weights end
    end
    if allWeights and not restoreWeights(asset, restored, dpCall) then return nil, 'capture_weights_failed' end
    local checked, valid = dpCall(function() return asset:check() end)
    if not checked or not valid then return nil, 'slice_apply_failed' end
    return {created = created, beforeCount = beforeCount, faces = resolved.faces, subsets = 2}
end

function M.planeLines(volume, extent)
    local half = math.max(0, tonumber(volume.width) or 0) * 0.5
    local size = math.max(tonumber(extent) or 1, 1)
    return {
        {{-half, -size, 0, -half, size, 0}, {-half, 0, -size, -half, 0, size}},
        {{half, -size, 0, half, size, 0}, {half, 0, -size, half, 0, size}},
    }
end

return M
