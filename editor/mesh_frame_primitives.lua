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

   Mesh Frame Editor primitive generation.

]]--

local M = {}

M.KIND_CUBE = 1
M.KIND_SPHERE = 2
M.KIND_CYLINDER = 3
M.KIND_CONE = 4
M.KIND_PYRAMID = 5
M.KIND_PLANE = 6
M.KIND_TORUS = 7
M.KIND_HEMISPHERE = 8
M.KIND_CAP = M.KIND_HEMISPHERE

M.MAX_VERTICES = 65535

local function number(value, fallback, minimum)
    value = tonumber(value) or fallback
    if minimum then value = math.max(minimum, value) end
    return value
end

local function integer(value, fallback, minimum, maximum)
    value = math.floor(number(value, fallback, minimum) + 0.5)
    if maximum then value = math.min(maximum, value) end
    return value
end

local function angle(value, fallback)
    value = tonumber(value) or fallback
    if value ~= value or math.abs(value) == math.huge then value = fallback end
    return math.max(-90, math.min(90, value))
end

local function isPole(value)
    return math.abs(math.abs(value) - 90) < 0.000001
end

local function sphericalAngles(kind, values)
    local startAngle = kind == M.KIND_SPHERE and -90 or angle(values.angleStart, 0)
    local endAngle = kind == M.KIND_SPHERE and 90 or angle(values.angleEnd, 90)
    if startAngle > endAngle then startAngle, endAngle = endAngle, startAngle end
    if endAngle - startAngle < 0.001 then
        if endAngle < 90 then endAngle = endAngle + 0.001 else startAngle = startAngle - 0.001 end
    end
    return startAngle, endAngle
end

function M.definition(kind, values)
    values = values or {}
    if kind == M.KIND_SPHERE or kind == M.KIND_HEMISPHERE then
        local startAngle, endAngle = sphericalAngles(kind, values)
        return {
            kind = kind,
            radius = number(values.radius, 50, 0.001),
            segments = integer(values.segments, 24, 3, 255),
            rings = integer(values.rings, 16, 2, 255),
            angleStart = startAngle,
            angleEnd = endAngle,
        }
    end
    if kind == M.KIND_CYLINDER or kind == M.KIND_CONE then
        return {
            kind = kind,
            radius = number(values.radius, 50, 0.001),
            height = number(values.height, 100, 0.001),
            segments = integer(values.segments, 24, 3, 256),
            cap = values.cap ~= false,
        }
    end
    if kind == M.KIND_PYRAMID then
        return {
            kind = M.KIND_PYRAMID,
            radius = number(values.radius, 50, 0.001),
            height = number(values.height, 100, 0.001),
            sides = integer(values.sides, 4, 3, 256),
            cap = values.cap ~= false,
        }
    end
    if kind == M.KIND_PLANE then
        return {
            kind = M.KIND_PLANE,
            width = number(values.width, 100, 0.001),
            height = number(values.height, 100, 0.001),
        }
    end
    return {
        kind = M.KIND_CUBE,
        width = number(values.width, 100, 0.001),
        height = number(values.height, 100, 0.001),
        depth = number(values.depth, 100, 0.001),
    }
end

local function addFace(vertices, indices, points)
    local first = #vertices + 1
    for _, point in ipairs(points) do vertices[#vertices + 1] = point end
    indices[#indices + 1] = first
    indices[#indices + 1] = first + 1
    indices[#indices + 1] = first + 2
    indices[#indices + 1] = first
    indices[#indices + 1] = first + 2
    indices[#indices + 1] = first + 3
end

local function uvPoint(x, y, z, u, v)
    return {x = x, y = y, z = z, u = u, v = v}
end

local function normalPoint(x, y, z, u, v, nx, ny, nz)
    local point = uvPoint(x, y, z, u, v)
    point.nx, point.ny, point.nz = nx, ny, nz
    return point
end

local function plane(definition)
    local halfWidth, halfHeight = definition.width * 0.5, definition.height * 0.5
    return {
        uvPoint(-halfWidth, -halfHeight, 0, 0, 1),
        uvPoint(halfWidth, -halfHeight, 0, 1, 1),
        uvPoint(halfWidth, halfHeight, 0, 1, 0),
        uvPoint(-halfWidth, halfHeight, 0, 0, 0),
    }, {1, 2, 3, 1, 3, 4}
end

local function cube(definition)
    local x, y, z = definition.width * 0.5, definition.height * 0.5, definition.depth * 0.5
    local vertices, indices = {}, {}
    addFace(vertices, indices, {
        uvPoint(-x, -y, z, 0, 1), uvPoint(x, -y, z, 1, 1),
        uvPoint(x, y, z, 1, 0), uvPoint(-x, y, z, 0, 0),
    })
    addFace(vertices, indices, {
        uvPoint(-x, -y, -z, 0, 1), uvPoint(-x, y, -z, 0, 0),
        uvPoint(x, y, -z, 1, 0), uvPoint(x, -y, -z, 1, 1),
    })
    addFace(vertices, indices, {
        uvPoint(x, -y, -z, 0, 1), uvPoint(x, y, -z, 0, 0),
        uvPoint(x, y, z, 1, 0), uvPoint(x, -y, z, 1, 1),
    })
    addFace(vertices, indices, {
        uvPoint(-x, -y, -z, 0, 1), uvPoint(-x, -y, z, 1, 1),
        uvPoint(-x, y, z, 1, 0), uvPoint(-x, y, -z, 0, 0),
    })
    addFace(vertices, indices, {
        uvPoint(-x, y, -z, 0, 1), uvPoint(-x, y, z, 0, 0),
        uvPoint(x, y, z, 1, 0), uvPoint(x, y, -z, 1, 1),
    })
    addFace(vertices, indices, {
        uvPoint(-x, -y, -z, 0, 0), uvPoint(x, -y, -z, 1, 0),
        uvPoint(x, -y, z, 1, 1), uvPoint(-x, -y, z, 0, 1),
    })
    return vertices, indices
end

local function addTriangle(indices, first, second, third)
    indices[#indices + 1] = first
    indices[#indices + 1] = second
    indices[#indices + 1] = third
end

local function addCylinderCap(vertices, indices, radius, y, segments, top)
    local center = #vertices + 1
    vertices[center] = uvPoint(0, y, 0, 0.5, 0.5)
    local ring = {}
    for index = 0, segments do
        local angle = (index / segments) * math.pi * 2
        local x, z = math.cos(angle) * radius, math.sin(angle) * radius
        ring[index] = #vertices + 1
        vertices[ring[index]] = uvPoint(x, y, z, 0.5 + x / (radius * 2), 0.5 + z / (radius * 2))
    end
    for index = 0, segments - 1 do
        if top then
            addTriangle(indices, center, ring[index + 1], ring[index])
        else
            addTriangle(indices, center, ring[index], ring[index + 1])
        end
    end
end

local function cylinder(definition)
    local radius, halfHeight, segments = definition.radius, definition.height * 0.5, definition.segments
    local vertices, indices = {}, {}
    local side = {}
    for index = 0, segments do
        local angle = (index / segments) * math.pi * 2
        local x, z = math.cos(angle) * radius, math.sin(angle) * radius
        local u = index / segments
        side[index] = {bottom = #vertices + 1, top = #vertices + 2}
        vertices[#vertices + 1] = uvPoint(x, -halfHeight, z, u, 1)
        vertices[#vertices + 1] = uvPoint(x, halfHeight, z, u, 0)
    end
    for index = 0, segments - 1 do
        local current, nextSide = side[index], side[index + 1]
        addTriangle(indices, current.bottom, current.top, nextSide.top)
        addTriangle(indices, current.bottom, nextSide.top, nextSide.bottom)
    end
    if definition.cap then
        addCylinderCap(vertices, indices, radius, -halfHeight, segments, false)
        addCylinderCap(vertices, indices, radius, halfHeight, segments, true)
    end
    return vertices, indices
end

local function cone(definition)
    local radius, halfHeight, segments = definition.radius, definition.height * 0.5, definition.segments
    local vertices, indices = {}, {}
    local bottom = {}
    for index = 0, segments do
        local angle = (index / segments) * math.pi * 2
        local x, z = math.cos(angle) * radius, math.sin(angle) * radius
        bottom[index] = #vertices + 1
        vertices[bottom[index]] = uvPoint(x, -halfHeight, z, index / segments, 1)
    end
    local apex = #vertices + 1
    vertices[apex] = uvPoint(0, halfHeight, 0, 0.5, 0)
    for index = 0, segments - 1 do
        addTriangle(indices, bottom[index], apex, bottom[index + 1])
    end
    if definition.cap then
        addCylinderCap(vertices, indices, radius, -halfHeight, segments, false)
    end
    return vertices, indices
end

local function normalize(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    if length < 0.000000001 then return 0, 1, 0 end
    return x / length, y / length, z / length
end

local function addPyramidSide(vertices, indices, radius, halfHeight, sides, side)
    local firstAngle = (side / sides) * math.pi * 2
    local nextAngle = ((side + 1) / sides) * math.pi * 2
    local baseX, baseZ = math.cos(firstAngle) * radius, math.sin(firstAngle) * radius
    local nextX, nextZ = math.cos(nextAngle) * radius, math.sin(nextAngle) * radius
    local edgeAX, edgeAY, edgeAZ = -baseX, 2 * halfHeight, -baseZ
    local edgeBX, edgeBY, edgeBZ = nextX - baseX, 0, nextZ - baseZ
    local nx, ny, nz = normalize(
        edgeAY * edgeBZ - edgeAZ * edgeBY,
        edgeAZ * edgeBX - edgeAX * edgeBZ,
        edgeAX * edgeBY - edgeAY * edgeBX)
    local first = #vertices + 1
    vertices[first] = normalPoint(baseX, -halfHeight, baseZ, 0, 1, nx, ny, nz)
    vertices[first + 1] = normalPoint(0, halfHeight, 0, 0.5, 0, nx, ny, nz)
    vertices[first + 2] = normalPoint(nextX, -halfHeight, nextZ, 1, 1, nx, ny, nz)
    addTriangle(indices, first, first + 1, first + 2)
end

local function addPyramidCap(vertices, indices, radius, y, sides)
    local center = #vertices + 1
    vertices[center] = normalPoint(0, y, 0, 0.5, 0.5, 0, -1, 0)
    local ring = {}
    for side = 0, sides do
        local angle = (side / sides) * math.pi * 2
        local x, z = math.cos(angle) * radius, math.sin(angle) * radius
        ring[side] = #vertices + 1
        vertices[ring[side]] = normalPoint(x, y, z, 0.5 + x / (radius * 2),
            0.5 + z / (radius * 2), 0, -1, 0)
    end
    for side = 0, sides - 1 do
        addTriangle(indices, center, ring[side], ring[side + 1])
    end
end

local function pyramid(definition)
    local halfHeight, sides = definition.height * 0.5, definition.sides
    local vertices, indices = {}, {}
    for side = 0, sides - 1 do
        addPyramidSide(vertices, indices, definition.radius, halfHeight, sides, side)
    end
    if definition.cap then addPyramidCap(vertices, indices, definition.radius, -halfHeight, sides) end
    return vertices, indices
end

local function sphereVertex(vertices, row, index, definition, latitude, segment)
    local latitudeRadians = math.rad(latitude)
    local longitude = (segment / definition.segments) * math.pi * 2
    local cosLatitude = math.cos(latitudeRadians)
    local sinLatitude = math.sin(latitudeRadians)
    local nx = cosLatitude * math.cos(longitude)
    local ny = sinLatitude
    local nz = cosLatitude * math.sin(longitude)
    local u = segment / definition.segments
    local v = 1 - (latitude - definition.angleStart) /
        (definition.angleEnd - definition.angleStart)
    local point = normalPoint(definition.radius * nx, definition.radius * ny,
        definition.radius * nz, u, v, nx, ny, nz)
    row[index] = #vertices + 1
    vertices[#vertices + 1] = point
end

local function sphericalSurface(definition)
    local vertices, indices, rows = {}, {}, {}
    local segments, rings = definition.segments, definition.rings
    local startAngle, endAngle = definition.angleStart, definition.angleEnd
    for ring = 0, rings do
        local latitude = startAngle + (endAngle - startAngle) * ring / rings
        local row = {}
        if ring == 0 and isPole(latitude) then
            local ny = latitude < 0 and -1 or 1
            row.pole = true
            row[0] = #vertices + 1
            vertices[#vertices + 1] = normalPoint(0, definition.radius * ny, 0, 0.5,
                ring == 0 and 1 or 0, 0, ny, 0)
        elseif ring == rings and isPole(latitude) then
            local ny = latitude < 0 and -1 or 1
            row.pole = true
            row[0] = #vertices + 1
            vertices[#vertices + 1] = normalPoint(0, definition.radius * ny, 0, 0.5,
                ring == 0 and 1 or 0, 0, ny, 0)
        else
            for segment = 0, segments do
                sphereVertex(vertices, row, segment, definition, latitude, segment)
            end
        end
        rows[ring] = row
    end

    for ring = 0, rings - 1 do
        local lower, upper = rows[ring], rows[ring + 1]
        for segment = 0, segments - 1 do
            if lower.pole then
                addTriangle(indices, lower[0], upper[segment], upper[segment + 1])
            elseif upper.pole then
                addTriangle(indices, lower[segment], upper[0], lower[segment + 1])
            else
                addTriangle(indices, lower[segment], upper[segment], upper[segment + 1])
                addTriangle(indices, lower[segment], upper[segment + 1], lower[segment + 1])
            end
        end
    end
    return vertices, indices
end

function M.vertexCount(definition)
    definition = M.definition(definition and definition.kind, definition)
    if definition.kind ~= M.KIND_SPHERE and definition.kind ~= M.KIND_HEMISPHERE then
        if definition.kind == M.KIND_PLANE then return 4 end
        if definition.kind == M.KIND_CUBE then return 24 end
        if definition.kind == M.KIND_CYLINDER then
            return (definition.segments + 1) * 2 +
                (definition.cap and (definition.segments + 2) * 2 or 0)
        end
        if definition.kind == M.KIND_CONE then
            return definition.segments + 2 + (definition.cap and definition.segments + 2 or 0)
        end
        if definition.kind == M.KIND_PYRAMID then
            return definition.sides * 3 + (definition.cap and definition.sides + 2 or 0)
        end
        return 0
    end
    local poles = (isPole(definition.angleStart) and 1 or 0) +
        (isPole(definition.angleEnd) and 1 or 0)
    return (definition.rings + 1 - poles) * (definition.segments + 1) + poles
end

function M.triangleCount(definition)
    definition = M.definition(definition and definition.kind, definition)
    if definition.kind == M.KIND_SPHERE or definition.kind == M.KIND_HEMISPHERE then
        local poles = (isPole(definition.angleStart) and 1 or 0) +
            (isPole(definition.angleEnd) and 1 or 0)
        return definition.segments * (definition.rings * 2 - poles)
    end
    if definition.kind == M.KIND_PLANE or definition.kind == M.KIND_CUBE then return 2 * (definition.kind == M.KIND_CUBE and 6 or 1) end
    if definition.kind == M.KIND_CYLINDER then
        return definition.segments * 2 + (definition.cap and definition.segments * 2 or 0)
    end
    if definition.kind == M.KIND_CONE then
        return definition.segments + (definition.cap and definition.segments or 0)
    end
    if definition.kind == M.KIND_PYRAMID then
        return definition.sides + (definition.cap and definition.sides or 0)
    end
    return 0
end

function M.estimate(definition)
    definition = M.definition(definition and definition.kind, definition)
    local vertices = M.vertexCount(definition)
    return {
        vertices = vertices,
        triangles = M.triangleCount(definition),
        withinLimit = vertices <= M.MAX_VERTICES,
    }
end

function M.generate(definition)
    definition = M.definition(definition and definition.kind, definition)
    local vertices, indices
    if definition.kind == M.KIND_PLANE then
        vertices, indices = plane(definition)
    elseif definition.kind == M.KIND_CYLINDER then
        vertices, indices = cylinder(definition)
    elseif definition.kind == M.KIND_CONE then
        vertices, indices = cone(definition)
    elseif definition.kind == M.KIND_PYRAMID then
        vertices, indices = pyramid(definition)
    elseif definition.kind == M.KIND_SPHERE or definition.kind == M.KIND_HEMISPHERE then
        vertices, indices = sphericalSurface(definition)
    else
        vertices, indices = cube(definition)
    end
    return vertices, indices, definition
end

function M.build(factory, definition)
    assert(type(factory) == 'function', 'mesh_frame_primitive_factory_missing')
    local vertices, indices = M.generate(definition)
    assert(#vertices <= M.MAX_VERTICES, 'mesh_frame_primitive_vertex_limit')
    local asset = factory()
    assert(asset:addFrame(3), 'mesh_frame_primitive_frame_failed')
    local subset = asset:addSubSet(1)
    assert(subset and subset > 0, 'mesh_frame_primitive_subset_failed')
    assert(asset:addVertex(1, subset, vertices), 'mesh_frame_primitive_vertex_failed')
    assert(asset:addIndex(1, subset, indices), 'mesh_frame_primitive_index_failed')
    asset:setType('mesh')
    asset:setModeDraw('TRIANGLES')
    asset:addNormals()
    for index, vertex in ipairs(vertices) do
        if vertex.nx then asset:setVertex(1, subset, index, vertex) end
    end
    return asset
end

return M
