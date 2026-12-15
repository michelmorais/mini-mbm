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
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Offline surface correspondence for the mesh morph transformation prototype.
]]--

local M = {}
local DEFAULT_LEAF_TRIANGLES = 12
local DEGENERATE_AREA_SQUARED = 1e-20

local function finite(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

local function pointFinite(point)
    return point and finite(point.x) and finite(point.y) and finite(point.z)
end

local function subtract(a, b)
    return {x = a.x - b.x, y = a.y - b.y, z = a.z - b.z}
end

local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

local function cross(a, b)
    return {
        x = a.y * b.z - a.z * b.y,
        y = a.z * b.x - a.x * b.z,
        z = a.x * b.y - a.y * b.x
    }
end

local function pointBoundsDistanceSquared(point, bounds)
    local dx = point.x < bounds.minX and bounds.minX - point.x or
        (point.x > bounds.maxX and point.x - bounds.maxX or 0)
    local dy = point.y < bounds.minY and bounds.minY - point.y or
        (point.y > bounds.maxY and point.y - bounds.maxY or 0)
    local dz = point.z < bounds.minZ and bounds.minZ - point.z or
        (point.z > bounds.maxZ and point.z - bounds.maxZ or 0)
    return dx * dx + dy * dy + dz * dz
end

local function closestPointOnTriangle(point, triangle)
    local a, b, c = triangle.a, triangle.b, triangle.c
    local abx,aby,abz=b.x-a.x,b.y-a.y,b.z-a.z
    local acx,acy,acz=c.x-a.x,c.y-a.y,c.z-a.z
    local apx,apy,apz=point.x-a.x,point.y-a.y,point.z-a.z
    local d1,d2=abx*apx+aby*apy+abz*apz,acx*apx+acy*apy+acz*apz
    if d1 <= 0 and d2 <= 0 then return a.x, a.y, a.z, 1, 0, 0 end

    local bpx,bpy,bpz=point.x-b.x,point.y-b.y,point.z-b.z
    local d3,d4=abx*bpx+aby*bpy+abz*bpz,acx*bpx+acy*bpy+acz*bpz
    if d3 >= 0 and d4 <= d3 then return b.x, b.y, b.z, 0, 1, 0 end

    local vc = d1 * d4 - d3 * d2
    if vc <= 0 and d1 >= 0 and d3 <= 0 then
        local weightB = d1 / (d1 - d3)
        local weightA = 1 - weightB
        return a.x * weightA + b.x * weightB,
            a.y * weightA + b.y * weightB,
            a.z * weightA + b.z * weightB,
            weightA, weightB, 0
    end

    local cpx,cpy,cpz=point.x-c.x,point.y-c.y,point.z-c.z
    local d5,d6=abx*cpx+aby*cpy+abz*cpz,acx*cpx+acy*cpy+acz*cpz
    if d6 >= 0 and d5 <= d6 then return c.x, c.y, c.z, 0, 0, 1 end

    local vb = d5 * d2 - d1 * d6
    if vb <= 0 and d2 >= 0 and d6 <= 0 then
        local weightC = d2 / (d2 - d6)
        local weightA = 1 - weightC
        return a.x * weightA + c.x * weightC,
            a.y * weightA + c.y * weightC,
            a.z * weightA + c.z * weightC,
            weightA, 0, weightC
    end

    local va = d3 * d6 - d5 * d4
    if va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0 then
        local weightC = (d4 - d3) / ((d4 - d3) + (d5 - d6))
        local weightB = 1 - weightC
        return b.x * weightB + c.x * weightC,
            b.y * weightB + c.y * weightC,
            b.z * weightB + c.z * weightC,
            0, weightB, weightC
    end

    local denominator = va + vb + vc
    if math.abs(denominator) <= 1e-20 then return nil end
    local inverse = 1 / denominator
    local weightB, weightC = vb * inverse, vc * inverse
    local weightA = 1 - weightB - weightC
    return a.x * weightA + b.x * weightB + c.x * weightC,
        a.y * weightA + b.y * weightB + c.y * weightC,
        a.z * weightA + b.z * weightB + c.z * weightC,
        weightA, weightB, weightC
end

local function triangleRecord(topology, indices, ordinal)
    if type(indices) ~= 'table' then return nil end
    local ia, ib, ic = tonumber(indices[1]), tonumber(indices[2]), tonumber(indices[3])
    if not ia or not ib or not ic then return nil end
    ia, ib, ic = math.floor(ia), math.floor(ib), math.floor(ic)
    local a, b, c = topology.vertices[ia], topology.vertices[ib], topology.vertices[ic]
    if not pointFinite(a) or not pointFinite(b) or not pointFinite(c) then return nil end
    local ab, ac = subtract(b, a), subtract(c, a)
    local normal = cross(ab, ac)
    local normalLengthSquared = dot(normal, normal)
    if not finite(normalLengthSquared) or normalLengthSquared <= DEGENERATE_AREA_SQUARED then return nil end
    local normalLength = math.sqrt(normalLengthSquared)
    normal = {x = normal.x / normalLength, y = normal.y / normalLength, z = normal.z / normalLength}
    return {
        indices = {ia, ib, ic}, ordinal = ordinal, a = a, b = b, c = c, normal = normal,
        minX = math.min(a.x, b.x, c.x), minY = math.min(a.y, b.y, c.y), minZ = math.min(a.z, b.z, c.z),
        maxX = math.max(a.x, b.x, c.x), maxY = math.max(a.y, b.y, c.y), maxZ = math.max(a.z, b.z, c.z),
        cx = (a.x + b.x + c.x) / 3, cy = (a.y + b.y + c.y) / 3, cz = (a.z + b.z + c.z) / 3
    }
end

local function boundsForTriangles(triangles)
    local bounds = {minX = math.huge, minY = math.huge, minZ = math.huge,
        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge}
    for _, triangle in ipairs(triangles) do
        bounds.minX = math.min(bounds.minX, triangle.minX)
        bounds.minY = math.min(bounds.minY, triangle.minY)
        bounds.minZ = math.min(bounds.minZ, triangle.minZ)
        bounds.maxX = math.max(bounds.maxX, triangle.maxX)
        bounds.maxY = math.max(bounds.maxY, triangle.maxY)
        bounds.maxZ = math.max(bounds.maxZ, triangle.maxZ)
    end
    return bounds
end

local function buildBvh(triangles, leafSize)
    if #triangles == 0 then return nil end
    local bounds = boundsForTriangles(triangles)
    if #triangles <= leafSize then return {bounds = bounds, triangles = triangles} end

    local dx, dy, dz = bounds.maxX - bounds.minX, bounds.maxY - bounds.minY, bounds.maxZ - bounds.minZ
    local axis = dx >= dy and dx >= dz and 'cx' or (dy >= dz and 'cy' or 'cz')
    table.sort(triangles, function(left, right) return left[axis] < right[axis] end)
    local middle = math.floor(#triangles / 2)
    local left, right = {}, {}
    for index, triangle in ipairs(triangles) do
        if index <= middle then left[#left + 1] = triangle else right[#right + 1] = triangle end
    end
    return {bounds = bounds, left = buildBvh(left, leafSize), right = buildBvh(right, leafSize)}
end

function M.buildSurfaceIndex(topology, leafSize, includeTriangle)
    if type(topology) ~= 'table' or type(topology.vertices) ~= 'table' or
            type(topology.triangles) ~= 'table' then
        return nil, 'invalid-surface-topology'
    end
    local triangles, rejected = {}, 0
    for ordinal, indices in ipairs(topology.triangles) do
        local triangle = triangleRecord(topology, indices, ordinal)
        if triangle and (not includeTriangle or includeTriangle(triangle)) then
            triangles[#triangles + 1] = triangle
        else
            rejected = rejected + 1
        end
    end
    if #triangles == 0 then return nil, 'surface-has-no-valid-triangles' end
    leafSize = math.max(1, math.floor(tonumber(leafSize) or DEFAULT_LEAF_TRIANGLES))
    return {
        root = buildBvh(triangles, leafSize),
        triangleCount = #triangles,
        rejectedTriangleCount = rejected,
        vertexCount = #topology.vertices,
        topologySignature = topology.signature
    }
end

local function visitClosest(node,context)
    if not node or pointBoundsDistanceSquared(context.point,node.bounds)>
            context.bestDistanceSquared then return end
    if node.triangles then
        for _,triangle in ipairs(node.triangles) do
            if not context.allowTriangle or context.allowTriangle(triangle) then
                local x,y,z,wa,wb,wc=closestPointOnTriangle(context.point,triangle)
                local withinOriginLimit=true
                if x and context.originPoint then
                    local dx,dy,dz=x-context.originPoint.x,y-context.originPoint.y,
                        z-context.originPoint.z
                    withinOriginLimit=dx*dx+dy*dy+dz*dz<=context.originDistanceSquared
                end
                if x and withinOriginLimit and (not context.allowPoint or
                        context.allowPoint(x,y,z,triangle)) then
                    local dx,dy,dz=context.point.x-x,context.point.y-y,context.point.z-z
                    local distanceSquared=dx*dx+dy*dy+dz*dz
                    if distanceSquared<context.bestDistanceSquared or
                            (not context.bestTriangle and distanceSquared<=context.bestDistanceSquared) then
                        context.bestDistanceSquared=distanceSquared
                        context.bestTriangle,context.bestX,context.bestY,context.bestZ=triangle,x,y,z
                        context.bestA,context.bestB,context.bestC=wa,wb,wc
                    end
                end
            end
        end
        return
    end

    local leftDistance=node.left and pointBoundsDistanceSquared(context.point,node.left.bounds) or math.huge
    local rightDistance=node.right and pointBoundsDistanceSquared(context.point,node.right.bounds) or math.huge
    if leftDistance<=rightDistance then
        visitClosest(node.left,context)
        visitClosest(node.right,context)
    else
        visitClosest(node.right,context)
        visitClosest(node.left,context)
    end
end

local function closestSurfacePoint(surfaceIndex,point,maxDistance,allowTriangle,allowPoint,context,
        originPoint,originMaxDistance)
    if not surfaceIndex or not surfaceIndex.root or not pointFinite(point) then return nil end
    local distanceLimit = tonumber(maxDistance)
    if not finite(distanceLimit) or distanceLimit < 0 then distanceLimit = math.huge end
    context=context or {}
    context.point=point
    context.bestDistanceSquared=distanceLimit*distanceLimit
    context.bestTriangle=nil
    context.bestX,context.bestY,context.bestZ=nil,nil,nil
    context.bestA,context.bestB,context.bestC=nil,nil,nil
    context.allowTriangle=allowTriangle
    context.allowPoint=allowPoint
    context.originPoint=originPoint
    local originLimit=tonumber(originMaxDistance)
    context.originDistanceSquared=finite(originLimit) and originLimit>=0 and
        originLimit*originLimit or math.huge
    visitClosest(surfaceIndex.root,context)
    if not context.bestTriangle then return nil end
    return context.bestTriangle,context.bestX,context.bestY,context.bestZ,
        context.bestA,context.bestB,context.bestC,math.sqrt(context.bestDistanceSquared)
end

function M.closestPoint(surfaceIndex, point, maxDistance, allowTriangle, allowPoint)
    local triangle,x,y,z,wa,wb,wc,distance=
        closestSurfacePoint(surfaceIndex,point,maxDistance,allowTriangle,allowPoint)
    if not triangle then return nil end
    return {
        point={x=x,y=y,z=z},
        normal=triangle.normal,
        triangle=triangle.indices,
        triangleOrdinal=triangle.ordinal,
        barycentric={wa,wb,wc},
        distance=distance
    }
end

function M.closestPointGuided(surfaceIndex,originPoint,queryPoint,maxOriginDistance,
        allowTriangle,allowPoint,context)
    local triangle,x,y,z,wa,wb,wc=closestSurfacePoint(surfaceIndex,queryPoint,math.huge,
        allowTriangle,allowPoint,context,originPoint,maxOriginDistance)
    if not triangle then return nil end
    local dx,dy,dz=x-originPoint.x,y-originPoint.y,z-originPoint.z
    return {
        point={x=x,y=y,z=z},
        normal=triangle.normal,
        triangle=triangle.indices,
        triangleOrdinal=triangle.ordinal,
        barycentric={wa,wb,wc},
        distance=math.sqrt(dx*dx+dy*dy+dz*dz)
    }
end

function M.closestPointUv(surfaceIndex,point,uvs,maxDistance,allowTriangle,context,allowPoint)
    if type(uvs)~='table' then return nil end
    local triangle,_,_,_,wa,wb,wc=
        closestSurfacePoint(surfaceIndex,point,maxDistance,allowTriangle,allowPoint,context)
    if not triangle then return nil end
    local indices=triangle.indices
    local offsetA=(indices[1]-1)*2+1
    local offsetB=(indices[2]-1)*2+1
    local offsetC=(indices[3]-1)*2+1
    local u1,v1=tonumber(uvs[offsetA]),tonumber(uvs[offsetA+1])
    local u2,v2=tonumber(uvs[offsetB]),tonumber(uvs[offsetB+1])
    local u3,v3=tonumber(uvs[offsetC]),tonumber(uvs[offsetC+1])
    if not finite(u1) or not finite(v1) or not finite(u2) or not finite(v2) or
            not finite(u3) or not finite(v3) then return nil end
    return u1*wa+u2*wb+u3*wc,v1*wa+v2*wb+v3*wc
end

function M.newMappingJob(sourceTopology, targetIndex, options)
    if type(sourceTopology) ~= 'table' or type(sourceTopology.vertices) ~= 'table' or
            not targetIndex or not targetIndex.root then
        return nil, 'invalid-mapping-input'
    end
    options = type(options) == 'table' and options or {}
    return {
        sourceTopology = sourceTopology,
        targetIndex = targetIndex,
        options = options,
        mapping = {},
        nextVertex = 1,
        totalVertices = #sourceTopology.vertices,
        done = false,
        cancelled = false,
        guideSearchContext = options.applyGuide and {} or nil,
        stats = {eligible = 0, matched = 0, unmatched = 0, maxDistance = 0,
            sumDistance = 0, sumDistanceSquared = 0},
        distances = {}
    }
end

function M.cancelMapping(job)
    if not job or job.done then return false end
    job.cancelled = true
    job.done = true
    job.distances = {}
    return true
end

local function finishMapping(job)
    local stats = job.stats
    if stats.matched > 0 then
        stats.meanDistance = stats.sumDistance / stats.matched
        stats.rmsDistance = math.sqrt(stats.sumDistanceSquared / stats.matched)
        table.sort(job.distances)
        local percentileIndex = math.max(1, math.ceil(#job.distances * 0.95))
        stats.p95Distance = job.distances[percentileIndex]
    else
        stats.meanDistance, stats.rmsDistance, stats.p95Distance = 0, 0, 0
    end
    job.distances = nil
    job.done = true
end

function M.stepMapping(job, vertexBudget)
    if not job then return false, 0, nil, 'invalid-mapping-job' end
    if job.cancelled then return true, 1, job.stats, 'cancelled' end
    if job.done then return true, 1, job.stats end
    vertexBudget = math.max(1, math.floor(tonumber(vertexBudget) or 256))
    local stopVertex = math.min(job.totalVertices, job.nextVertex + vertexBudget - 1)
    local options, stats = job.options, job.stats
    for vertexIndex = job.nextVertex, stopVertex do
        local sourcePoint = job.sourceTopology.vertices[vertexIndex]
        local selected = pointFinite(sourcePoint) and
            (not options.includeSourceVertex or options.includeSourceVertex(vertexIndex, sourcePoint))
        if selected then
            stats.eligible = stats.eligible + 1
            local targetIndex,allowPoint,volumePairIndex=job.targetIndex,options.allowPoint,nil
            if options.resolveTarget then
                targetIndex,allowPoint,volumePairIndex=options.resolveTarget(vertexIndex,sourcePoint)
            end
            local match
            if targetIndex and targetIndex~=false then
                match=M.closestPoint(targetIndex,sourcePoint,options.maxDistance,
                    options.allowTriangle,allowPoint)
            end
            if match and options.applyGuide then
                local offset=options.applyGuide(vertexIndex,sourcePoint,match)
                if pointFinite(offset) then
                    local queryPoint={x=sourcePoint.x+offset.x,
                        y=sourcePoint.y+offset.y,z=sourcePoint.z+offset.z}
                    local guidedMatch=M.closestPointGuided(targetIndex,sourcePoint,queryPoint,
                        options.maxDistance,options.allowTriangle,allowPoint,
                        job.guideSearchContext)
                    if guidedMatch then
                        guidedMatch.volumePairIndex=volumePairIndex
                        guidedMatch.guidePairIndex=offset.pairIndex
                        match=guidedMatch
                    end
                end
            end
            if match then
                match.volumePairIndex=volumePairIndex
                job.mapping[vertexIndex] = match
                stats.matched = stats.matched + 1
                stats.maxDistance = math.max(stats.maxDistance, match.distance)
                stats.sumDistance = stats.sumDistance + match.distance
                stats.sumDistanceSquared = stats.sumDistanceSquared + match.distance * match.distance
                job.distances[#job.distances + 1] = match.distance
            else
                stats.unmatched = stats.unmatched + 1
            end
        end
    end
    job.nextVertex = stopVertex + 1
    if job.nextVertex > job.totalVertices then finishMapping(job) end
    return job.done, job.done and 1 or (job.totalVertices == 0 and 1 or (job.nextVertex - 1) / job.totalVertices), stats
end

function M.buildDenseDeltas(sourceTopology, mapping, vertexWeights)
    if type(sourceTopology) ~= 'table' or type(sourceTopology.vertices) ~= 'table' or type(mapping) ~= 'table' then
        return nil, 'invalid-delta-input'
    end
    local deltas = {}
    for vertexIndex, sourcePoint in ipairs(sourceTopology.vertices) do
        local match = mapping[vertexIndex]
        local weight = type(vertexWeights) == 'table' and tonumber(vertexWeights[vertexIndex]) or 1
        if not finite(weight) then weight = 0 end
        weight = math.max(0, math.min(1, weight))
        if match and pointFinite(match.point) and weight > 0 then
            deltas[vertexIndex] = {
                x = (match.point.x - sourcePoint.x) * weight,
                y = (match.point.y - sourcePoint.y) * weight,
                z = (match.point.z - sourcePoint.z) * weight
            }
        else
            deltas[vertexIndex] = {x = 0, y = 0, z = 0}
        end
    end
    return deltas
end

return M
