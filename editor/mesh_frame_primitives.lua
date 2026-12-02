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
M.KIND_CAPSULE = 9
M.KIND_FRUSTUM = 10
M.KIND_TUBE = 11
M.KIND_REVOLUTION = 12
M.KIND_EXTRUSION = 13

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

local function copyPlanePoints(points)
    if type(points) ~= 'table' then return nil end
    local result = {}
    for index, point in ipairs(points) do
        if type(point) == 'table' then
            result[#result + 1] = {
                x = number(point.x, 0),
                y = number(point.y, 0),
            }
        end
    end
    return #result > 0 and result or nil
end

local function copyRevolutionProfile(points)
    if type(points) ~= 'table' then return nil end
    local result = {}
    for _, point in ipairs(points) do
        if type(point) == 'table' then
            result[#result + 1] = {
                radius = number(point.radius, 25, 0),
                y = number(point.y, 0),
            }
        end
    end
    return #result >= 2 and result or nil
end

local function copyExtrusionProfile(points)
    if type(points) ~= 'table' then return nil end
    local result = {}
    for _, point in ipairs(points) do
        if type(point) == 'table' then
            result[#result + 1] = {
                x = number(point.x, 0),
                y = number(point.y, 0),
            }
        end
    end
    return #result >= 3 and result or nil
end

local function defaultRevolutionProfile()
    return {
        {radius = 25, y = -50},
        {radius = 50, y = 0},
        {radius = 25, y = 50},
    }
end

local function defaultExtrusionProfile()
    return {
        {x = -50, y = -50}, {x = 50, y = -50},
        {x = 50, y = 50}, {x = -50, y = 50},
    }
end

local function copyPoint3(point, defaults)
    point = type(point) == 'table' and point or {}
    defaults = defaults or {x = 0, y = 0, z = 0}
    return {
        x = number(point.x, defaults.x),
        y = number(point.y, defaults.y),
        z = number(point.z, defaults.z),
    }
end

local function copyPoint2(point, defaults)
    point = type(point) == 'table' and point or {}
    defaults = defaults or {x = 0, y = 0}
    return {
        x = number(point.x, defaults.x),
        y = number(point.y, defaults.y),
    }
end

local function defaultRectanglePoints(width, height, segmentsX, segmentsY)
    local halfWidth, halfHeight = width * 0.5, height * 0.5
    local points = {}
    for row = 0, segmentsY do
        local y = -halfHeight + height * row / segmentsY
        for column = 0, segmentsX do
            points[#points + 1] = {
                x = -halfWidth + width * column / segmentsX,
                y = y,
            }
        end
    end
    return points
end

local function defaultCirclePoints(radius, segments)
    local points = {{x = 0, y = 0}}
    for index = 0, segments - 1 do
        local angle = index / segments * math.pi * 2
        points[#points + 1] = {x = math.cos(angle) * radius, y = math.sin(angle) * radius}
    end
    return points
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
        local radius = number(values.radius, 50, 0.001)
        local height = number(values.height, 100, 0.001)
        return {
            kind = kind,
            radius = radius,
            height = height,
            segments = integer(values.segments, 24, 3, 256),
            cap = values.cap ~= false,
            bevel = kind == M.KIND_CYLINDER and values.bevel == true,
            bevelInward = values.bevelInward == true,
            bevelWidth = number(values.bevelWidth, math.min(radius, height) * 0.1, 0.001),
            bevelRounded = values.bevelRounded == true,
            bevelSegments = integer(values.bevelSegments, 3, 1, 8),
        }
    end
    if kind == M.KIND_TORUS then
        return {
            kind = M.KIND_TORUS,
            majorRadius = number(values.majorRadius, 75, 0.001),
            minorRadius = number(values.minorRadius, 20, 0.001),
            majorSegments = integer(values.majorSegments, 32, 3, 255),
            minorRings = integer(values.minorRings, 16, 3, 255),
        }
    end
    if kind == M.KIND_CAPSULE then
        local radius = number(values.capsuleRadius or values.radius, 30, 0.001)
        local height = number(values.capsuleHeight or values.height, 120, 0.001)
        return {
            kind = M.KIND_CAPSULE,
            radius = radius,
            height = math.max(height, radius * 2),
            segments = integer(values.segments, 24, 3, 255),
            rings = integer(values.rings, 12, 2, 128),
        }
    end
    if kind == M.KIND_FRUSTUM then
        local radius = number(values.radius, 50, 0.001)
        local topRadius = number(values.topRadius, 25, 0.001)
        local height = number(values.height, 100, 0.001)
        return {
            kind = M.KIND_FRUSTUM,
            radius = radius,
            topRadius = topRadius,
            height = height,
            segments = integer(values.segments, 24, 3, 256),
            cap = values.cap ~= false,
            bevel = values.bevel == true,
            bevelInward = values.bevelInward == true,
            bevelWidth = number(values.bevelWidth, math.min(radius, topRadius, height) * 0.1, 0.001),
            bevelRounded = values.bevelRounded == true,
            bevelSegments = integer(values.bevelSegments, 3, 1, 8),
        }
    end
    if kind == M.KIND_TUBE then
        local outerRadius = number(values.outerRadius, 50, 0.001)
        local innerRadius = math.min(number(values.innerRadius, 25, 0.001), outerRadius * 0.99)
        local height = number(values.height, 100, 0.001)
        return {
            kind = M.KIND_TUBE,
            outerRadius = outerRadius,
            innerRadius = innerRadius,
            height = height,
            segments = integer(values.segments, 24, 3, 256),
            cap = values.cap ~= false,
            bevel = values.bevel == true,
            bevelInward = values.bevelInward == true,
            bevelWidth = number(values.bevelWidth, math.min(outerRadius - innerRadius, height) * 0.1, 0.001),
            bevelRounded = values.bevelRounded == true,
            bevelSegments = integer(values.bevelSegments, 3, 1, 8),
        }
    end
    if kind == M.KIND_REVOLUTION then
        local profile = copyRevolutionProfile(values.revolutionProfile) or defaultRevolutionProfile()
        local angleStart = number(values.revolutionAngleStart, 0)
        local angleEnd = number(values.revolutionAngleEnd, 360)
        if angleStart > angleEnd then angleStart, angleEnd = angleEnd, angleStart end
        if math.abs(angleEnd - angleStart) < 0.001 then angleEnd = angleStart + 0.001 end
        return {
            kind = M.KIND_REVOLUTION,
            profile = profile,
            axis = values.revolutionAxis == 'x' and 'x' or values.revolutionAxis == 'z' and 'z' or 'y',
            angleStart = angleStart,
            angleEnd = angleEnd,
            segments = integer(values.revolutionSegments, 32, 3, 255),
            capStart = values.revolutionCapStart ~= false,
            capEnd = values.revolutionCapEnd ~= false,
        }
    end
    if kind == M.KIND_EXTRUSION then
        return {
            kind = M.KIND_EXTRUSION,
            profile = copyExtrusionProfile(values.extrusionProfile) or defaultExtrusionProfile(),
            axis = values.extrusionAxis == 'x' and 'x' or values.extrusionAxis == 'y' and 'y' or 'z',
            depth = number(values.extrusionDepth, 100, 0.001),
            cap = values.extrusionCap ~= false,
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
        local shape = values.planeShape == 'circle' and 'circle' or 'rectangle'
        local width = number(values.width, 100, 0.001)
        local height = number(values.height, 100, 0.001)
        local radius = number(values.planeRadius or values.radius, 50, 0.001)
        local segments = integer(values.planeSegments or values.segments, 32, 3, 256)
        local segmentsX = integer(values.planeSegmentsX, 1, 1, 64)
        local segmentsY = integer(values.planeSegmentsY, 1, 1, 64)
        local points = copyPlanePoints(values.planePoints or values.points)
        if shape == 'circle' then
            if not points or #points < 4 then points = defaultCirclePoints(radius, segments) end
        elseif not points or #points < 4 then
            points = defaultRectanglePoints(width, height, segmentsX, segmentsY)
        end
        local extrusionValues = type(values.extrusion) == 'table' and values.extrusion or {}
        local revolutionValues = type(values.revolution) == 'table' and values.revolution or {}
        local extrusionEnabled = values.planeExtrusion == true or extrusionValues.enabled == true
        local revolutionEnabled = values.planeRevolution == true or revolutionValues.enabled == true
        local extrusionEnd = copyPoint3(extrusionValues.endPoint or values.planeExtrusionEnd,
            {x = 0, y = 0, z = 100})
        local extrusionScale = number(extrusionValues.scale or values.planeExtrusionScale, 1, 0)
        local revolutionStart = copyPoint2(revolutionValues.start or values.planeRevolutionStart,
            {x = -width * 0.5, y = height * 0.5 + 10})
        local revolutionEnd = copyPoint2(revolutionValues['end'] or values.planeRevolutionEnd,
            {x = width * 0.5, y = height * 0.5 + 10})
        local revolutionAngle = number(revolutionValues.angle or values.planeRevolutionAngle, 360)
        revolutionAngle = math.max(0.001, math.min(360, revolutionAngle))
        local revolutionSegments = integer(revolutionValues.segments or values.planeRevolutionSegments, 32, 3, 255)
        return {
            kind = M.KIND_PLANE,
            planeShape = shape,
            width = width,
            height = height,
            planeRadius = radius,
            planeSegments = segments,
            planeSegmentsX = segmentsX,
            planeSegmentsY = segmentsY,
            points = points,
            extrusion = {enabled = extrusionEnabled, endPoint = extrusionEnd, scale = extrusionScale},
            revolution = {
                enabled = revolutionEnabled, start = revolutionStart, ['end'] = revolutionEnd,
                angle = revolutionAngle, segments = revolutionSegments,
            },
        }
    end
    return {
        kind = M.KIND_CUBE,
        width = number(values.width, 100, 0.001),
        height = number(values.height, 100, 0.001),
        depth = number(values.depth, 100, 0.001),
        bevel = values.bevel == true,
        bevelInward = values.bevelInward == true,
        bevelWidth = number(values.bevelWidth, 1, 0.001),
        bevelRounded = values.bevelRounded == true,
        bevelSegments = integer(values.bevelSegments, 4, 2, 8),
        bevelFront = values.bevelFront ~= false,
        bevelBack = values.bevelBack ~= false,
        bevelCorners = values.bevelCorners ~= false,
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

local function planeIndices(definition)
    local indices = {}
    if definition.planeShape == 'circle' then
        for index = 2, #definition.points - 1 do
            indices[#indices + 1] = 1
            indices[#indices + 1] = index
            indices[#indices + 1] = index + 1
        end
        indices[#indices + 1] = 1
        indices[#indices + 1] = #definition.points
        indices[#indices + 1] = 2
        return indices
    end
    local columns = definition.planeSegmentsX + 1
    for row = 0, definition.planeSegmentsY - 1 do
        for column = 0, definition.planeSegmentsX - 1 do
            local first = row * columns + column + 1
            local second = first + 1
            local third = first + columns + 1
            local fourth = first + columns
            indices[#indices + 1] = first
            indices[#indices + 1] = second
            indices[#indices + 1] = third
            indices[#indices + 1] = first
            indices[#indices + 1] = third
            indices[#indices + 1] = fourth
        end
    end
    return indices
end

local function planeBoundaryEdges(definition)
    local indices = planeIndices(definition)
    local edges, order = {}, {}
    for index = 1, #indices, 3 do
        local triangle = {indices[index], indices[index + 1], indices[index + 2]}
        for edgeIndex = 1, 3 do
            local first = triangle[edgeIndex]
            local second = triangle[edgeIndex == 3 and 1 or edgeIndex + 1]
            local low, high = math.min(first, second), math.max(first, second)
            local key = tostring(low) .. ':' .. tostring(high)
            if edges[key] then edges[key].count = edges[key].count + 1
            else
                edges[key] = {first = first, second = second, count = 1}
                order[#order + 1] = key
            end
        end
    end
    local boundary = {}
    for _, key in ipairs(order) do
        if edges[key].count == 1 then boundary[#boundary + 1] = edges[key] end
    end
    return indices, boundary
end

local function plane(definition)
    local points = definition.points
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(points) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local width = math.max(maxX - minX, 0.001)
    local height = math.max(maxY - minY, 0.001)
    local vertices = {}
    for _, point in ipairs(points) do
        vertices[#vertices + 1] = uvPoint(point.x, point.y, 0,
            (point.x - minX) / width, 1 - (point.y - minY) / height)
    end
    return vertices, planeIndices(definition)
end

local addTriangle

local function normalized3(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    if length < 0.000000001 then return 0, 0, 0 end
    return x / length, y / length, z / length
end

local function addOrientedTriangle(vertices, indices, first, second, third, nx, ny, nz)
    local a, b, c = vertices[first], vertices[second], vertices[third]
    local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
    local acx, acy, acz = c.x - a.x, c.y - a.y, c.z - a.z
    local faceX = aby * acz - abz * acy
    local faceY = abz * acx - abx * acz
    local faceZ = abx * acy - aby * acx
    if faceX * nx + faceY * ny + faceZ * nz < 0 then second, third = third, second end
    addTriangle(indices, first, second, third)
end

local function planeUv(points)
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(points) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local width, height = math.max(maxX - minX, 0.001), math.max(maxY - minY, 0.001)
    local values = {}
    for index, point in ipairs(points) do
        values[index] = {
            u = (point.x - minX) / width,
            v = 1 - (point.y - minY) / height,
        }
    end
    return values
end

local function planeExtrusion(definition)
    local points, endPoint = definition.points, definition.extrusion.endPoint
    local extrusionScale = math.max(0, tonumber(definition.extrusion.scale) or 1)
    local count = #points
    local uv = planeUv(points)
    local indices, boundary = planeBoundaryEdges(definition)
    local vx, vy, vz = normalized3(endPoint.x, endPoint.y, endPoint.z)
    if vx == 0 and vy == 0 and vz == 0 then vz = 1 end
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(points) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local centerX, centerY = (minX + maxX) * 0.5, (minY + maxY) * 0.5
    local function finalPoint(point)
        return endPoint.x + (point.x - centerX) * extrusionScale,
            endPoint.y + (point.y - centerY) * extrusionScale, endPoint.z
    end
    local vertices = {}
    for index, point in ipairs(points) do
        vertices[#vertices + 1] = normalPoint(point.x, point.y, 0, uv[index].u, uv[index].v, -vx, -vy, -vz)
    end
    for index, point in ipairs(points) do
        local x, y, z = finalPoint(point)
        vertices[#vertices + 1] = normalPoint(x, y, z,
            uv[index].u, uv[index].v, vx, vy, vz)
    end
    local result = {}
    for index = 1, #indices, 3 do
        addTriangle(result, indices[index] + count, indices[index + 1] + count, indices[index + 2] + count)
        addTriangle(result, indices[index + 2], indices[index + 1], indices[index])
    end
    for _, edge in ipairs(boundary) do
        local first, second = points[edge.first], points[edge.second]
        local firstX, firstY, firstZ = finalPoint(first)
        local secondX, secondY, secondZ = finalPoint(second)
        local ex, ey, ez = second.x - first.x, second.y - first.y, 0
        local nx, ny, nz = normalized3(ey * endPoint.z, -ex * endPoint.z,
            ex * endPoint.y - ey * endPoint.x)
        local base = #vertices + 1
        vertices[#vertices + 1] = normalPoint(first.x, first.y, 0, 0, 1, nx, ny, nz)
        vertices[#vertices + 1] = normalPoint(second.x, second.y, 0, 1, 1, nx, ny, nz)
        vertices[#vertices + 1] = normalPoint(secondX, secondY, secondZ,
            1, 0, nx, ny, nz)
        vertices[#vertices + 1] = normalPoint(firstX, firstY, firstZ,
            0, 0, nx, ny, nz)
        addTriangle(result, base, base + 1, base + 2)
        addTriangle(result, base, base + 2, base + 3)
    end
    return vertices, result
end

local function planeRevolution(definition)
    local points, revolution = definition.points, definition.revolution
    local segments = revolution.segments
    local start, finish = revolution.start, revolution['end']
    local dx, dy = finish.x - start.x, finish.y - start.y
    local axisLength = math.sqrt(dx * dx + dy * dy)
    if axisLength < 0.000000001 then dx, dy, axisLength = 1, 0, 1 end
    dx, dy = dx / axisLength, dy / axisLength
    local nx, ny = -dy, dx
    local uv = planeUv(points)
    local indices, boundary = planeBoundaryEdges(definition)
    local centroidX, centroidY = 0, 0
    for _, point in ipairs(points) do
        centroidX, centroidY = centroidX + point.x, centroidY + point.y
    end
    centroidX, centroidY = centroidX / #points, centroidY / #points
    local boundaryArea2 = 0
    for _, edge in ipairs(boundary) do
        local first, second = points[edge.first], points[edge.second]
        boundaryArea2 = boundaryArea2 + first.x * second.y - second.x * first.y
    end
    local boundaryCounterClockwise = boundaryArea2 >= 0
    local centroidRadial = (centroidX - start.x) * nx + (centroidY - start.y) * ny
    local radialSign = centroidRadial < 0 and -1 or 1
    local angleSpan = math.rad(revolution.angle)
    local vertices, result = {}, {}
    local function transformed(point, angle, u, v, normal)
        local relativeX, relativeY = point.x - start.x, point.y - start.y
        local axial = relativeX * dx + relativeY * dy
        local radial = relativeX * nx + relativeY * ny
        local cosine, sine = math.cos(angle), math.sin(angle)
        local x = start.x + dx * axial + nx * radial * cosine
        local y = start.y + dy * axial + ny * radial * cosine
        local z = radial * sine
        return normalPoint(x, y, z, u, v, normal.x, normal.y, normal.z)
    end
    local function angleNormal(angle, outward)
        local cosine, sine = math.cos(angle), math.sin(angle)
        return {
            x = -outward * (nx * sine),
            y = -outward * (ny * sine),
            z = outward * cosine,
        }
    end
    local function edgeOutwardNormal(first, second, angle)
        local edgeX, edgeY = second.x - first.x, second.y - first.y
        local leftX, leftY = -edgeY, edgeX
        local outwardX, outwardY
        if boundaryCounterClockwise then
            outwardX, outwardY = -leftX, -leftY
        else
            outwardX, outwardY = leftX, leftY
        end
        local axial = outwardX * dx + outwardY * dy
        local radial = outwardX * nx + outwardY * ny
        local cosine, sine = math.cos(angle), math.sin(angle)
        local normalX, normalY, normalZ = normalized3(
            axial * dx + radial * nx * cosine,
            axial * dy + radial * ny * cosine,
            radial * sine)
        return {x = normalX, y = normalY, z = normalZ}
    end
    for _, edge in ipairs(boundary) do
        local first, second = points[edge.first], points[edge.second]
        for segment = 0, segments - 1 do
            local t0, t1 = segment / segments, (segment + 1) / segments
            local a0, a1 = angleSpan * t0, angleSpan * t1
            local base = #vertices + 1
            local normalA = edgeOutwardNormal(first, second, a0)
            local normalB = edgeOutwardNormal(first, second, a0)
            local normalC = edgeOutwardNormal(first, second, a1)
            local normalD = edgeOutwardNormal(first, second, a1)
            local expectedNormal = edgeOutwardNormal(first, second, (a0 + a1) * 0.5)
            vertices[#vertices + 1] = transformed(first, a0, t0, uv[edge.first].v, normalA)
            vertices[#vertices + 1] = transformed(second, a0, t0, uv[edge.second].v, normalB)
            vertices[#vertices + 1] = transformed(second, a1, t1, uv[edge.second].v, normalC)
            vertices[#vertices + 1] = transformed(first, a1, t1, uv[edge.first].v, normalD)
            addOrientedTriangle(vertices, result, base, base + 1, base + 2,
                expectedNormal.x, expectedNormal.y, expectedNormal.z)
            addOrientedTriangle(vertices, result, base, base + 2, base + 3,
                expectedNormal.x, expectedNormal.y, expectedNormal.z)
        end
    end
    if revolution.angle < 359.999 then
        local function addEndCap(angle, outward)
            local base = #vertices + 1
            local normal = angleNormal(angle, outward)
            for index, point in ipairs(points) do
                vertices[#vertices + 1] = transformed(point, angle, point.x, point.y, normal)
            end
            for index = 1, #indices, 3 do
                if outward < 0 then
                    addOrientedTriangle(vertices, result, base + indices[index] - 1,
                        base + indices[index + 2] - 1, base + indices[index + 1] - 1,
                        normal.x, normal.y, normal.z)
                else
                    addOrientedTriangle(vertices, result, base + indices[index] - 1,
                        base + indices[index + 1] - 1, base + indices[index + 2] - 1,
                        normal.x, normal.y, normal.z)
                end
            end
        end
        addEndCap(0, -radialSign)
        addEndCap(angleSpan, radialSign)
    end
    return vertices, result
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

addTriangle = function(indices, first, second, third)
    indices[#indices + 1] = first
    indices[#indices + 1] = second
    indices[#indices + 1] = third
end

local function revolutionPoint(axis, radial, angle, axial, radialNormal, axialNormal, u, v)
    local cosine, sine = math.cos(angle), math.sin(angle)
    if axis == 'x' then
        return normalPoint(axial, radial * cosine, radial * sine, u, v,
            axialNormal, radialNormal * cosine, radialNormal * sine)
    end
    if axis == 'z' then
        return normalPoint(radial * cosine, radial * sine, axial, u, v,
            radialNormal * cosine, radialNormal * sine, axialNormal)
    end
    return normalPoint(radial * cosine, axial, radial * sine, u, v,
        radialNormal * cosine, axialNormal, radialNormal * sine)
end

local function revolutionCapPoint(axis, radial, angle, axial, nx, ny, nz, u, v)
    local cosine, sine = math.cos(angle), math.sin(angle)
    if axis == 'x' then
        return normalPoint(axial, radial * cosine, radial * sine, u, v, nx, ny, nz)
    end
    if axis == 'z' then
        return normalPoint(radial * cosine, radial * sine, axial, u, v, nx, ny, nz)
    end
    return normalPoint(radial * cosine, axial, radial * sine, u, v, nx, ny, nz)
end

local function revolution(definition)
    local profile = definition.profile
    local segments = definition.segments
    local angleStart = math.rad(definition.angleStart)
    local angleEnd = math.rad(definition.angleEnd)
    local angleSpan = angleEnd - angleStart
    local vertices, indices = {}, {}
    local rows = {}

    for rowIndex, point in ipairs(profile) do
        local previous = profile[rowIndex == 1 and 1 or rowIndex - 1]
        local nextPoint = profile[rowIndex == #profile and #profile or rowIndex + 1]
        local radialNormal, axialNormal = nextPoint.y - previous.y, previous.radius - nextPoint.radius
        local normalLength = math.sqrt(radialNormal * radialNormal + axialNormal * axialNormal)
        if normalLength < 0.000000001 then radialNormal, axialNormal = 1, 0
        else radialNormal, axialNormal = radialNormal / normalLength, axialNormal / normalLength end
        local row = {}
        for segment = 0, segments do
            local t = segment / segments
            row[#row + 1] = #vertices + 1
            vertices[#vertices + 1] = revolutionPoint(definition.axis, point.radius,
                angleStart + angleSpan * t, point.y, radialNormal, axialNormal, t, 1 -
                (rowIndex - 1) / (#profile - 1))
        end
        rows[rowIndex] = row
    end

    for rowIndex = 1, #profile - 1 do
        for segment = 0, segments - 1 do
            local first, nextFirst = rows[rowIndex][segment + 1], rows[rowIndex][segment + 2]
            local second, nextSecond = rows[rowIndex + 1][segment + 1], rows[rowIndex + 1][segment + 2]
            addTriangle(indices, first, second, nextSecond)
            addTriangle(indices, first, nextSecond, nextFirst)
        end
    end

    local function addCap(rowIndex, outward)
        local point = profile[rowIndex]
        if point.radius <= 0.000001 then return end
        local axial = point.y
        local nx, ny, nz = 0, 0, 0
        if definition.axis == 'x' then nx = outward else
            if definition.axis == 'z' then nz = outward else ny = outward end
        end
        local center = #vertices + 1
        vertices[#vertices + 1] = revolutionCapPoint(definition.axis, 0, 0, axial, nx, ny, nz, 0.5, 0.5)
        local ring = {}
        for segment = 0, segments do
            local t = segment / segments
            local angle = angleStart + angleSpan * t
            ring[#ring + 1] = #vertices + 1
            vertices[#vertices + 1] = revolutionCapPoint(definition.axis, point.radius, angle, axial,
                nx, ny, nz, 0.5 + math.cos(angle) * 0.5, 0.5 + math.sin(angle) * 0.5)
        end
        for segment = 0, segments - 1 do
            if outward > 0 then
                addTriangle(indices, center, ring[segment + 1], ring[segment + 2])
            else
                addTriangle(indices, center, ring[segment + 2], ring[segment + 1])
            end
        end
    end
    if definition.capStart then addCap(1, -1) end
    if definition.capEnd then addCap(#profile, 1) end
    return vertices, indices
end

local function extrusionPoint(axis, x, y, depth, nx, ny, nz, u, v)
    if axis == 'x' then return normalPoint(depth, x, y, u, v, nx, ny, nz) end
    if axis == 'y' then return normalPoint(x, depth, y, u, v, nx, ny, nz) end
    return normalPoint(x, y, depth, u, v, nx, ny, nz)
end

local function extrusion(definition)
    local profile = definition.profile
    local count = #profile
    local halfDepth = definition.depth * 0.5
    local vertices, indices = {}, {}
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(profile) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local width, height = math.max(maxX - minX, 0.001), math.max(maxY - minY, 0.001)
    local function addCap(depth, outward, reverse)
        local nx, ny, nz = 0, 0, 0
        if definition.axis == 'x' then nx = outward elseif definition.axis == 'y' then ny = outward else nz = outward end
        local center = #vertices + 1
        vertices[#vertices + 1] = extrusionPoint(definition.axis, (minX + maxX) * 0.5,
            (minY + maxY) * 0.5, depth, nx, ny, nz, 0.5, 0.5)
        local ring = {}
        for _, point in ipairs(profile) do
            ring[#ring + 1] = #vertices + 1
            vertices[#vertices + 1] = extrusionPoint(definition.axis, point.x, point.y, depth,
                nx, ny, nz, (point.x - minX) / width, 1 - (point.y - minY) / height)
        end
        for index = 1, count do
            local nextIndex = index == count and 1 or index + 1
            if reverse then addTriangle(indices, center, ring[nextIndex], ring[index])
            else addTriangle(indices, center, ring[index], ring[nextIndex]) end
        end
    end
    if definition.cap then
        addCap(-halfDepth, -1, true)
        addCap(halfDepth, 1, false)
    end

    local walked, perimeter = 0, 0
    for index, point in ipairs(profile) do
        local nextPoint = profile[index == count and 1 or index + 1]
        perimeter = perimeter + math.sqrt((nextPoint.x - point.x) ^ 2 + (nextPoint.y - point.y) ^ 2)
    end
    for index, point in ipairs(profile) do
        local nextPoint = profile[index == count and 1 or index + 1]
        local dx, dy = nextPoint.x - point.x, nextPoint.y - point.y
        local length = math.sqrt(dx * dx + dy * dy)
        local nx, ny = length > 0.000000001 and dy / length or 0, length > 0.000000001 and -dx / length or 0
        local sideNX, sideNY, sideNZ = nx, ny, 0
        if definition.axis == 'x' then sideNX, sideNY, sideNZ = 0, nx, ny
        elseif definition.axis == 'y' then sideNX, sideNY, sideNZ = nx, 0, ny end
        local u0 = perimeter > 0 and walked / perimeter or 0
        walked = walked + length
        local u1 = perimeter > 0 and walked / perimeter or 1
        local first = #vertices + 1
        vertices[#vertices + 1] = extrusionPoint(definition.axis, point.x, point.y, -halfDepth,
            sideNX, sideNY, sideNZ, u0, 1)
        vertices[#vertices + 1] = extrusionPoint(definition.axis, nextPoint.x, nextPoint.y, -halfDepth,
            sideNX, sideNY, sideNZ, u1, 1)
        vertices[#vertices + 1] = extrusionPoint(definition.axis, nextPoint.x, nextPoint.y, halfDepth,
            sideNX, sideNY, sideNZ, u1, 0)
        vertices[#vertices + 1] = extrusionPoint(definition.axis, point.x, point.y, halfDepth,
            sideNX, sideNY, sideNZ, u0, 0)
        addTriangle(indices, first, first + 1, first + 2)
        addTriangle(indices, first, first + 2, first + 3)
    end
    return vertices, indices
end

local function addRadialTriangle(vertices, indices, first, second, third, outward)
    local a, b, c = vertices[first], vertices[second], vertices[third]
    local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
    local acx, acy, acz = c.x - a.x, c.y - a.y, c.z - a.z
    local nx = aby * acz - abz * acy
    local nz = abx * acy - aby * acx
    local radialX = (a.x + b.x + c.x) / 3
    local radialZ = (a.z + b.z + c.z) / 3
    local dot = nx * radialX + nz * radialZ
    if (outward and dot < 0) or (not outward and dot > 0) then
        second, third = third, second
    end
    addTriangle(indices, first, second, third)
end

local function addTrianglePoints(vertices, indices, first, second, third)
    local index = #vertices + 1
    vertices[index], vertices[index + 1], vertices[index + 2] = first, second, third
    addTriangle(indices, index, index + 1, index + 2)
end

local function normalize2(x, y)
    local length = math.sqrt(x * x + y * y)
    if length < 0.000000001 then return 0, 0 end
    return x / length, y / length
end

local function cubeLoop(halfWidth, halfHeight, radius, cornerSegments)
    local points = {}
    if cornerSegments <= 0 or radius <= 0 then
        local corners = {
            {-halfWidth, -halfHeight, -1, -1},
            {halfWidth, -halfHeight, 1, -1},
            {halfWidth, halfHeight, 1, 1},
            {-halfWidth, halfHeight, -1, 1},
        }
        for _, corner in ipairs(corners) do
            local nx, ny = normalize2(corner[3], corner[4])
            points[#points + 1] = {x = corner[1], y = corner[2], nx = nx, ny = ny}
        end
    else
        local corners = {
            {halfWidth - radius, -halfHeight + radius, -math.pi * 0.5, 0},
            {halfWidth - radius, halfHeight - radius, 0, math.pi * 0.5},
            {-halfWidth + radius, halfHeight - radius, math.pi * 0.5, math.pi},
            {-halfWidth + radius, -halfHeight + radius, math.pi, math.pi * 1.5},
        }
        for _, corner in ipairs(corners) do
            for step = 0, cornerSegments do
                local t = step / cornerSegments
                local currentAngle = corner[3] + (corner[4] - corner[3]) * t
                local nx, ny = math.cos(currentAngle), math.sin(currentAngle)
                points[#points + 1] = {
                    x = corner[1] + radius * nx,
                    y = corner[2] + radius * ny,
                    nx = nx,
                    ny = ny,
                }
            end
        end
    end
    local perimeter = 0
    for index, point in ipairs(points) do
        local nextPoint = points[index == #points and 1 or index + 1]
        perimeter = perimeter + math.sqrt((nextPoint.x - point.x) ^ 2 + (nextPoint.y - point.y) ^ 2)
    end
    local walked = 0
    for index, point in ipairs(points) do
        point.u = perimeter > 0 and walked / perimeter or 0
        local nextPoint = points[index == #points and 1 or index + 1]
        walked = walked + math.sqrt((nextPoint.x - point.x) ^ 2 + (nextPoint.y - point.y) ^ 2)
    end
    return points
end

local function cubeHasBevel(definition)
    return definition.bevel and (definition.bevelFront or definition.bevelBack or definition.bevelCorners)
end

local function cubeBevelWidth(definition)
    local halfWidth, halfHeight, halfDepth = definition.width * 0.5,
        definition.height * 0.5, definition.depth * 0.5
    return math.min(definition.bevelWidth, halfWidth * 0.49, halfHeight * 0.49, halfDepth * 0.49)
end

local function cubeRing(halfWidth, halfHeight, radius, cornerSegments, z)
    local ring = cubeLoop(halfWidth, halfHeight, radius, cornerSegments)
    for _, point in ipairs(ring) do point.z = z end
    return ring
end

local function cubeEdgeSteps(definition, enabled)
    if not enabled then return 0 end
    return definition.bevelRounded and definition.bevelSegments or 1
end

local function cubeProfile(definition, face, halfWidth, halfHeight, halfDepth, bevelWidth,
        cornerSegments, edgeSteps)
    local rings = {}
    if edgeSteps == 0 then
        rings[1] = cubeRing(halfWidth, halfHeight,
            cornerSegments > 0 and bevelWidth or 0, cornerSegments, face * halfDepth)
        return rings
    end
    for step = 0, edgeSteps do
        local t = step / edgeSteps
        local angle = math.pi * 0.5 * t
        local horizontal, vertical
        if definition.bevelRounded and definition.bevelInward then
            horizontal, vertical = 1 - math.cos(angle), math.sin(angle)
        else
            horizontal = definition.bevelRounded and math.sin(angle) or t
            vertical = definition.bevelRounded and 1 - math.cos(angle) or t
        end
        local ringWidth = halfWidth - bevelWidth + bevelWidth * horizontal
        local ringHeight = halfHeight - bevelWidth + bevelWidth * horizontal
        local z
        z = face > 0 and halfDepth - bevelWidth * vertical or
            -halfDepth + bevelWidth * vertical
        rings[#rings + 1] = cubeRing(ringWidth, ringHeight,
            cornerSegments > 0 and bevelWidth or 0, cornerSegments, z)
    end
    return rings
end

local function cubeFacePoint(point, z, halfWidth, halfHeight, normalZ, back)
    local u = back and 0.5 - point.x / (halfWidth * 2) or 0.5 + point.x / (halfWidth * 2)
    local v = 0.5 - point.y / (halfHeight * 2)
    return normalPoint(point.x, point.y, z, u, v, 0, 0, normalZ)
end

local function cubeBevelPoint(point, z, face, step, steps, rounded)
    local angle = math.pi * 0.5 * step / steps
    local horizontal = rounded and math.sin(angle) or step / steps
    local normalZ = face > 0 and math.cos(angle) or -math.cos(angle)
    return normalPoint(point.x, point.y, z, point.u, horizontal,
        point.nx * horizontal, point.ny * horizontal, normalZ)
end

local function cubeSidePoint(point, z, halfDepth)
    return normalPoint(point.x, point.y, z, point.u, 0.5 + z / (halfDepth * 2),
        point.nx, point.ny, 0)
end

local function addCubeFace(vertices, indices, ring, z, halfWidth, halfHeight, normalZ, back)
    local center = normalPoint(0, 0, z, 0.5, 0.5, 0, 0, normalZ)
    for index, point in ipairs(ring) do
        local nextPoint = ring[index == #ring and 1 or index + 1]
        local first = cubeFacePoint(point, z, halfWidth, halfHeight, normalZ, back)
        local second = cubeFacePoint(nextPoint, z, halfWidth, halfHeight, normalZ, back)
        if back then
            addTrianglePoints(vertices, indices, center, second, first)
        else
            addTrianglePoints(vertices, indices, center, first, second)
        end
    end
end

local function addCubeFrontBevel(vertices, indices, current, nextRing, face, step, steps, rounded)
    for index, point in ipairs(current) do
        local nextIndex = index == #current and 1 or index + 1
        local nextPoint = current[nextIndex]
        local nextRingPoint = nextRing[index]
        local nextRingNextPoint = nextRing[nextIndex]
        local first = cubeBevelPoint(point, point.z, face, step - 1, steps, rounded)
        local second = cubeBevelPoint(nextRingPoint, nextRingPoint.z, face, step, steps, rounded)
        local third = cubeBevelPoint(nextRingNextPoint, nextRingNextPoint.z, face, step, steps, rounded)
        local fourth = cubeBevelPoint(nextPoint, nextPoint.z, face, step - 1, steps, rounded)
        if face > 0 then
            addTrianglePoints(vertices, indices, first, second, third)
            addTrianglePoints(vertices, indices, first, third, fourth)
        else
            addTrianglePoints(vertices, indices, first, fourth, third)
            addTrianglePoints(vertices, indices, first, third, second)
        end
    end
end

local function addCubeSideWalls(vertices, indices, front, back, halfDepth)
    for index, point in ipairs(front) do
        local nextIndex = index == #front and 1 or index + 1
        local nextPoint = front[nextIndex]
        local backPoint = back[index]
        local backNextPoint = back[nextIndex]
        local first = cubeSidePoint(point, point.z, halfDepth)
        local second = cubeSidePoint(backPoint, backPoint.z, halfDepth)
        local third = cubeSidePoint(backNextPoint, backNextPoint.z, halfDepth)
        local fourth = cubeSidePoint(nextPoint, nextPoint.z, halfDepth)
        addTrianglePoints(vertices, indices, first, second, third)
        addTrianglePoints(vertices, indices, first, third, fourth)
    end
end

local function beveledCube(definition)
    local halfWidth, halfHeight, halfDepth = definition.width * 0.5,
        definition.height * 0.5, definition.depth * 0.5
    local bevelWidth = cubeBevelWidth(definition)
    local cornerSegments = definition.bevelCorners and
        (definition.bevelRounded and definition.bevelSegments or 1) or 0
    local frontSteps = cubeEdgeSteps(definition, definition.bevelFront)
    local backSteps = cubeEdgeSteps(definition, definition.bevelBack)
    local front = cubeProfile(definition, 1, halfWidth, halfHeight, halfDepth,
        bevelWidth, cornerSegments, frontSteps)
    local back = cubeProfile(definition, -1, halfWidth, halfHeight, halfDepth,
        bevelWidth, cornerSegments, backSteps)
    local vertices, indices = {}, {}
    addCubeFace(vertices, indices, front[1], front[1][1].z, halfWidth, halfHeight, 1, false)
    addCubeFace(vertices, indices, back[1], back[1][1].z, halfWidth, halfHeight, -1, true)
    for step = 1, frontSteps do
        addCubeFrontBevel(vertices, indices, front[step], front[step + 1], 1, step,
            frontSteps, definition.bevelRounded)
    end
    for step = 1, backSteps do
        addCubeFrontBevel(vertices, indices, back[step], back[step + 1], -1, step,
            backSteps, definition.bevelRounded)
    end
    addCubeSideWalls(vertices, indices, front[#front], back[#back], halfDepth)
    return vertices, indices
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

local function bevelStepCount(definition)
    if not definition.bevel then return 0 end
    return definition.bevelRounded and definition.bevelSegments or 1
end

local function bevelSurfacePoint(base, width, t, rounded, inward, top, inner)
    if not rounded then
        local radius
        if top then
            radius = inner and base + width * t or base - width * t
        else
            radius = inner and base + width * (1 - t) or base - width * (1 - t)
        end
        return radius, t
    end
    local angle = t * math.pi * 0.5
    local sine, cosine = math.sin(angle), math.cos(angle)
    local radial, vertical
    if top then
        radial = inward and sine or cosine
        vertical = inward and (1 - cosine) or sine
    else
        radial = inward and (1 - cosine) or sine
        vertical = inward and sine or (1 - cosine)
    end
    local radius
    if top and inward then
        radius = inner and base + width * radial or base - width * radial
    else
        radius = inner and base + width - width * radial or base - width + width * radial
    end
    return radius, vertical
end

local function cylinder(definition)
    local radius, halfHeight, segments = definition.radius, definition.height * 0.5, definition.segments
    local vertices, indices = {}, {}
    local profile = {}
    local bevelWidth = 0
    if definition.bevel then
        bevelWidth = math.min(definition.bevelWidth, radius * 0.49, halfHeight * 0.98)
    end
    local profileCount = bevelStepCount(definition)
    local function addProfilePoint(profileRadius, y)
        profile[#profile + 1] = {radius = profileRadius, y = y}
    end
    if profileCount > 0 then
        for step = 0, profileCount do
            local t = step / profileCount
            local profileRadius, heightOffset = bevelSurfacePoint(radius, bevelWidth, t,
                definition.bevelRounded, definition.bevelInward, false, false)
            addProfilePoint(profileRadius, -halfHeight + bevelWidth * heightOffset)
        end
        addProfilePoint(radius, halfHeight - bevelWidth)
        for step = 1, profileCount do
            local t = step / profileCount
            local profileRadius, heightOffset = bevelSurfacePoint(radius, bevelWidth, t,
                definition.bevelRounded, definition.bevelInward, true, false)
            addProfilePoint(profileRadius, halfHeight - bevelWidth + bevelWidth * heightOffset)
        end
    else
        addProfilePoint(radius, -halfHeight)
        addProfilePoint(radius, halfHeight)
    end
    local rows = {}
    for rowIndex, rowProfile in ipairs(profile) do
        local row = {}
        for index = 0, segments do
            local angle = (index / segments) * math.pi * 2
            local x, z = math.cos(angle) * rowProfile.radius, math.sin(angle) * rowProfile.radius
            row[index] = #vertices + 1
            vertices[#vertices + 1] = uvPoint(x, rowProfile.y, z, index / segments,
                1 - (rowProfile.y + halfHeight) / (halfHeight * 2))
        end
        rows[rowIndex] = row
    end
    for rowIndex = 1, #rows - 1 do
        local current, nextRow = rows[rowIndex], rows[rowIndex + 1]
        for index = 0, segments - 1 do
            addRadialTriangle(vertices, indices, current[index], nextRow[index + 1],
                current[index + 1], true)
            addRadialTriangle(vertices, indices, current[index], nextRow[index],
                nextRow[index + 1], true)
        end
    end
    if definition.cap then
        local capRadius = profile[1].radius
        addCylinderCap(vertices, indices, capRadius, -halfHeight, segments, false)
        addCylinderCap(vertices, indices, capRadius, halfHeight, segments, true)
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

local function frustum(definition)
    local halfHeight, segments = definition.height * 0.5, definition.segments
    local vertices, indices = {}, {}
    local rows, profile = {}, {}
    local bevelSteps = bevelStepCount(definition)
    local bevelWidth = bevelSteps > 0 and math.min(definition.bevelWidth,
        definition.radius * 0.49, definition.topRadius * 0.49, halfHeight * 0.98) or 0
    local function addProfilePoint(radius, y)
        profile[#profile + 1] = {radius = radius, y = y}
    end
    if bevelSteps > 0 then
        for step = 0, bevelSteps do
            local t = step / bevelSteps
            local profileRadius, heightOffset = bevelSurfacePoint(definition.radius, bevelWidth,
                t, definition.bevelRounded, definition.bevelInward, false, false)
            addProfilePoint(profileRadius, -halfHeight + bevelWidth * heightOffset)
        end
        addProfilePoint(definition.topRadius, halfHeight - bevelWidth)
        for step = 1, bevelSteps do
            local t = step / bevelSteps
            local profileRadius, heightOffset = bevelSurfacePoint(definition.topRadius,
                bevelWidth, t, definition.bevelRounded, definition.bevelInward, true, false)
            addProfilePoint(profileRadius, halfHeight - bevelWidth + bevelWidth * heightOffset)
        end
    else
        addProfilePoint(definition.radius, -halfHeight)
        addProfilePoint(definition.topRadius, halfHeight)
    end
    for rowIndex, yAndRadius in ipairs(profile) do
        local row = {}
        for index = 0, segments do
            local angle = (index / segments) * math.pi * 2
            row[index] = #vertices + 1
            vertices[#vertices + 1] = uvPoint(
                math.cos(angle) * yAndRadius.radius, yAndRadius.y,
                math.sin(angle) * yAndRadius.radius, index / segments,
                rowIndex == 1 and 1 or 0)
        end
        rows[rowIndex] = row
    end
    for rowIndex = 1, #rows - 1 do
        local current, nextRow = rows[rowIndex], rows[rowIndex + 1]
        for index = 0, segments - 1 do
            addRadialTriangle(vertices, indices, current[index], nextRow[index + 1],
                current[index + 1], true)
            addRadialTriangle(vertices, indices, current[index], nextRow[index],
                nextRow[index + 1], true)
        end
    end
    if definition.cap then
        addCylinderCap(vertices, indices, profile[1].radius, -halfHeight, segments, false)
        addCylinderCap(vertices, indices, profile[#profile].radius, halfHeight, segments, true)
    end
    return vertices, indices
end

local function addCapsuleRing(vertices, row, radius, centerY, latitude, segments, v)
    local latitudeRadians = math.rad(latitude)
    local cosLatitude, sinLatitude = math.cos(latitudeRadians), math.sin(latitudeRadians)
    for segment = 0, segments do
        local longitude = (segment / segments) * math.pi * 2
        local cosLongitude, sinLongitude = math.cos(longitude), math.sin(longitude)
        local nx, ny, nz = cosLatitude * cosLongitude, sinLatitude, cosLatitude * sinLongitude
        row[segment] = #vertices + 1
        vertices[#vertices + 1] = normalPoint(
            radius * nx, centerY + radius * sinLatitude, radius * nz,
            segment / segments, v, nx, ny, nz)
    end
end

local function capsule(definition)
    local radius, segments, rings = definition.radius, definition.segments, definition.rings
    local halfBody = math.max(definition.height * 0.5 - radius, 0)
    local bottomY, topY = -halfBody - radius, halfBody + radius
    local vertices, indices, rows = {}, {}, {}
    local function addPole(y, ny, v)
        rows[#rows + 1] = {pole = #vertices + 1}
        vertices[#vertices + 1] = normalPoint(0, y, 0, 0.5, v, 0, ny, 0)
    end
    local function rowV(y)
        return 1 - (y - bottomY) / math.max(topY - bottomY, 0.001)
    end
    addPole(bottomY, -1, 1)
    for ring = 1, rings do
        local latitude = -90 + 90 * ring / rings
        local centerY = -halfBody
        local y = centerY + radius * math.sin(math.rad(latitude))
        local row = {}
        addCapsuleRing(vertices, row, radius, centerY, latitude, segments, rowV(y))
        rows[#rows + 1] = row
    end
    if halfBody > 0 then
        local row = {}
        addCapsuleRing(vertices, row, radius, halfBody, 0, segments, rowV(halfBody))
        rows[#rows + 1] = row
    end
    for ring = 1, rings - 1 do
        local latitude = 90 * ring / rings
        local centerY = halfBody
        local y = centerY + radius * math.sin(math.rad(latitude))
        local row = {}
        addCapsuleRing(vertices, row, radius, centerY, latitude, segments, rowV(y))
        rows[#rows + 1] = row
    end
    addPole(topY, 1, 0)
    for rowIndex = 1, #rows - 1 do
        local lower, upper = rows[rowIndex], rows[rowIndex + 1]
        if lower.pole then
            for segment = 0, segments - 1 do
                addTriangle(indices, lower.pole, upper[segment], upper[segment + 1])
            end
        elseif upper.pole then
            for segment = 0, segments - 1 do
                addTriangle(indices, lower[segment], upper.pole, lower[segment + 1])
            end
        else
            for segment = 0, segments - 1 do
                addTriangle(indices, lower[segment], upper[segment], upper[segment + 1])
                addTriangle(indices, lower[segment], upper[segment + 1], lower[segment + 1])
            end
        end
    end
    return vertices, indices
end

local function addTubeCap(vertices, indices, outerRadius, innerRadius, y, segments, top)
    local outer, inner = {}, {}
    for index = 0, segments do
        local angle = (index / segments) * math.pi * 2
        local cosAngle, sinAngle = math.cos(angle), math.sin(angle)
        outer[index] = #vertices + 1
        vertices[#vertices + 1] = uvPoint(outerRadius * cosAngle, y, outerRadius * sinAngle,
            0.5 + cosAngle * 0.5, 0.5 + sinAngle * 0.5)
        inner[index] = #vertices + 1
        vertices[#vertices + 1] = uvPoint(innerRadius * cosAngle, y, innerRadius * sinAngle,
            0.5 + cosAngle * innerRadius / (outerRadius * 2),
            0.5 + sinAngle * innerRadius / (outerRadius * 2))
    end
    for index = 0, segments - 1 do
        if top then
            addTriangle(indices, outer[index], inner[index], inner[index + 1])
            addTriangle(indices, outer[index], inner[index + 1], outer[index + 1])
        else
            addTriangle(indices, outer[index], inner[index + 1], inner[index])
            addTriangle(indices, outer[index], outer[index + 1], inner[index + 1])
        end
    end
end

local function tube(definition)
    local halfHeight, segments = definition.height * 0.5, definition.segments
    local outerRadius, innerRadius = definition.outerRadius, definition.innerRadius
    local vertices, indices = {}, {}
    local bevelSteps = bevelStepCount(definition)
    local bevelWidth = bevelSteps > 0 and math.min(definition.bevelWidth,
        (outerRadius - innerRadius) * 0.49, halfHeight * 0.98) or 0
    local outerProfile, innerProfile = {}, {}
    local function addProfilePoint(profile, radius, y)
        profile[#profile + 1] = {radius = radius, y = y}
    end
    if bevelSteps > 0 then
        for step = 0, bevelSteps do
            local t = step / bevelSteps
            local outerRadiusAtProfile, heightOffset = bevelSurfacePoint(outerRadius,
                bevelWidth, t, definition.bevelRounded, definition.bevelInward, false, false)
            local innerRadiusAtProfile = bevelSurfacePoint(innerRadius, bevelWidth, t,
                definition.bevelRounded, definition.bevelInward, false, true)
            addProfilePoint(outerProfile, outerRadiusAtProfile,
                -halfHeight + bevelWidth * heightOffset)
            addProfilePoint(innerProfile, innerRadiusAtProfile,
                -halfHeight + bevelWidth * heightOffset)
        end
        addProfilePoint(outerProfile, outerRadius, halfHeight - bevelWidth)
        addProfilePoint(innerProfile, innerRadius, halfHeight - bevelWidth)
        for step = 1, bevelSteps do
            local t = step / bevelSteps
            local outerRadiusAtProfile, heightOffset = bevelSurfacePoint(outerRadius,
                bevelWidth, t, definition.bevelRounded, definition.bevelInward, true, false)
            local innerRadiusAtProfile = bevelSurfacePoint(innerRadius, bevelWidth, t,
                definition.bevelRounded, definition.bevelInward, true, true)
            addProfilePoint(outerProfile, outerRadiusAtProfile,
                halfHeight - bevelWidth + bevelWidth * heightOffset)
            addProfilePoint(innerProfile, innerRadiusAtProfile,
                halfHeight - bevelWidth + bevelWidth * heightOffset)
        end
    else
        addProfilePoint(outerProfile, outerRadius, -halfHeight)
        addProfilePoint(outerProfile, outerRadius, halfHeight)
        addProfilePoint(innerProfile, innerRadius, -halfHeight)
        addProfilePoint(innerProfile, innerRadius, halfHeight)
    end
    local outerRows, innerRows = {}, {}
    for rowIndex, profilePoint in ipairs(outerProfile) do
        local row = {}
        for index = 0, segments do
            local angle = (index / segments) * math.pi * 2
            local cosAngle, sinAngle = math.cos(angle), math.sin(angle)
            row[index] = #vertices + 1
            vertices[#vertices + 1] = uvPoint(profilePoint.radius * cosAngle, profilePoint.y,
                profilePoint.radius * sinAngle, index / segments,
                1 - (profilePoint.y + halfHeight) / (halfHeight * 2))
        end
        outerRows[rowIndex] = row
    end
    for rowIndex, profilePoint in ipairs(innerProfile) do
        local row = {}
        for index = 0, segments do
            local angle = (index / segments) * math.pi * 2
            local cosAngle, sinAngle = math.cos(angle), math.sin(angle)
            row[index] = #vertices + 1
            vertices[#vertices + 1] = uvPoint(profilePoint.radius * cosAngle, profilePoint.y,
                profilePoint.radius * sinAngle, 1 - index / segments,
                1 - (profilePoint.y + halfHeight) / (halfHeight * 2))
        end
        innerRows[rowIndex] = row
    end
    for rowIndex = 1, #outerRows - 1 do
        local outer, nextOuter = outerRows[rowIndex], outerRows[rowIndex + 1]
        local inner, nextInner = innerRows[rowIndex], innerRows[rowIndex + 1]
        for index = 0, segments - 1 do
            addRadialTriangle(vertices, indices, outer[index], nextOuter[index + 1],
                outer[index + 1], true)
            addRadialTriangle(vertices, indices, outer[index], nextOuter[index],
                nextOuter[index + 1], true)
            addRadialTriangle(vertices, indices, inner[index], nextInner[index + 1],
                nextInner[index], false)
            addRadialTriangle(vertices, indices, inner[index], inner[index + 1],
                nextInner[index + 1], false)
        end
    end
    if definition.cap then
        addTubeCap(vertices, indices, outerProfile[1].radius, innerProfile[1].radius,
            -halfHeight, segments, false)
        addTubeCap(vertices, indices, outerProfile[#outerProfile].radius,
            innerProfile[#innerProfile].radius, halfHeight, segments, true)
    end
    return vertices, indices
end

local function torus(definition)
    local majorRadius, minorRadius = definition.majorRadius, definition.minorRadius
    local majorSegments, minorRings = definition.majorSegments, definition.minorRings
    local vertices, indices, rows = {}, {}, {}
    for major = 0, majorSegments do
        local theta = (major / majorSegments) * math.pi * 2
        local cosTheta, sinTheta = math.cos(theta), math.sin(theta)
        local row = {}
        for minor = 0, minorRings do
            local phi = (minor / minorRings) * math.pi * 2
            local cosPhi, sinPhi = math.cos(phi), math.sin(phi)
            local nx, ny, nz = cosPhi * cosTheta, sinPhi, cosPhi * sinTheta
            local ringRadius = majorRadius + minorRadius * cosPhi
            row[minor] = #vertices + 1
            vertices[#vertices + 1] = normalPoint(
                ringRadius * cosTheta, minorRadius * sinPhi, ringRadius * sinTheta,
                major / majorSegments, minor / minorRings, nx, ny, nz)
        end
        rows[major] = row
    end
    for major = 0, majorSegments - 1 do
        for minor = 0, minorRings - 1 do
            local current, nextMajor = rows[major], rows[major + 1]
            local first, second = current[minor], current[minor + 1]
            local third, fourth = nextMajor[minor + 1], nextMajor[minor]
            addTriangle(indices, first, second, third)
            addTriangle(indices, first, third, fourth)
        end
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

local function cubeCounts(definition)
    if not cubeHasBevel(definition) then return 24, 12 end
    local cornerSegments = definition.bevelCorners and
        (definition.bevelRounded and definition.bevelSegments or 1) or 0
    local points = cornerSegments > 0 and 4 * (cornerSegments + 1) or 4
    local frontSteps = cubeEdgeSteps(definition, definition.bevelFront)
    local backSteps = cubeEdgeSteps(definition, definition.bevelBack)
    local edgeSteps = frontSteps + backSteps
    return points * (12 + 6 * edgeSteps), points * (4 + 2 * edgeSteps)
end

function M.vertexCount(definition)
    definition = M.definition(definition and definition.kind, definition)
    if definition.kind ~= M.KIND_SPHERE and definition.kind ~= M.KIND_HEMISPHERE then
        if definition.kind == M.KIND_PLANE then
            if definition.extrusion.enabled then
                local _, boundary = planeBoundaryEdges(definition)
                return #definition.points * 2 + #boundary * 4
            end
            if definition.revolution.enabled then
                local _, boundary = planeBoundaryEdges(definition)
                return #boundary * definition.revolution.segments * 4 +
                    (definition.revolution.angle < 359.999 and #definition.points * 2 or 0)
            end
            return #definition.points
        end
        if definition.kind == M.KIND_CUBE then
            local vertices = cubeCounts(definition)
            return vertices
        end
        if definition.kind == M.KIND_CYLINDER then
            local bevelSteps = definition.bevel and
                (definition.bevelRounded and definition.bevelSegments or 1) or 0
            local profileRows = bevelSteps * 2 + 2
            return (definition.segments + 1) * profileRows +
                (definition.cap and (definition.segments + 2) * 2 or 0)
        end
        if definition.kind == M.KIND_CONE then
            return definition.segments + 2 + (definition.cap and definition.segments + 2 or 0)
        end
        if definition.kind == M.KIND_PYRAMID then
            return definition.sides * 3 + (definition.cap and definition.sides + 2 or 0)
        end
        if definition.kind == M.KIND_TORUS then
            return (definition.majorSegments + 1) * (definition.minorRings + 1)
        end
        if definition.kind == M.KIND_FRUSTUM then
            local profileRows = bevelStepCount(definition) * 2 + 2
            return (definition.segments + 1) * profileRows +
                (definition.cap and (definition.segments + 2) * 2 or 0)
        end
        if definition.kind == M.KIND_TUBE then
            local profileRows = bevelStepCount(definition) * 2 + 2
            return (definition.segments + 1) * profileRows * 2 +
                (definition.cap and (definition.segments + 1) * 4 or 0)
        end
        if definition.kind == M.KIND_REVOLUTION then
            return #definition.profile * (definition.segments + 1) +
                (definition.capStart and definition.profile[1].radius > 0 and definition.segments + 2 or 0) +
                (definition.capEnd and definition.profile[#definition.profile].radius > 0 and definition.segments + 2 or 0)
        end
        if definition.kind == M.KIND_EXTRUSION then
            return (definition.cap and (#definition.profile * 2 + 2) or 0) + #definition.profile * 4
        end
        if definition.kind == M.KIND_CAPSULE then
            local halfBody = math.max(definition.height * 0.5 - definition.radius, 0)
            local regularRows = definition.rings * 2 - 1 + (halfBody > 0 and 1 or 0)
            return regularRows * (definition.segments + 1) + 2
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
    if definition.kind == M.KIND_PLANE then
        if definition.extrusion.enabled then
            local indices, boundary = planeBoundaryEdges(definition)
            return #indices / 3 * 2 + #boundary * 2
        end
        if definition.revolution.enabled then
            local indices, boundary = planeBoundaryEdges(definition)
            return #boundary * definition.revolution.segments * 2 +
                (definition.revolution.angle < 359.999 and #indices / 3 * 2 or 0)
        end
        return definition.planeShape == 'circle' and #definition.points - 1 or
            definition.planeSegmentsX * definition.planeSegmentsY * 2
    end
    if definition.kind == M.KIND_CUBE then
        local _, triangles = cubeCounts(definition)
        return triangles
    end
    if definition.kind == M.KIND_CYLINDER then
        local bevelSteps = definition.bevel and
            (definition.bevelRounded and definition.bevelSegments or 1) or 0
        local profileRows = bevelSteps * 2 + 2
        return definition.segments * 2 * (profileRows - 1) +
            (definition.cap and definition.segments * 2 or 0)
    end
    if definition.kind == M.KIND_CONE then
        return definition.segments + (definition.cap and definition.segments or 0)
    end
    if definition.kind == M.KIND_PYRAMID then
        return definition.sides + (definition.cap and definition.sides or 0)
    end
    if definition.kind == M.KIND_TORUS then
        return definition.majorSegments * definition.minorRings * 2
    end
    if definition.kind == M.KIND_FRUSTUM then
        local profileRows = bevelStepCount(definition) * 2 + 2
        return definition.segments * (profileRows - 1) * 2 +
            (definition.cap and definition.segments * 2 or 0)
    end
    if definition.kind == M.KIND_TUBE then
        local profileRows = bevelStepCount(definition) * 2 + 2
        return definition.segments * (profileRows - 1) * 4 +
            (definition.cap and definition.segments * 4 or 0)
    end
    if definition.kind == M.KIND_REVOLUTION then
        return (#definition.profile - 1) * definition.segments * 2 +
            (definition.capStart and definition.profile[1].radius > 0 and definition.segments or 0) +
            (definition.capEnd and definition.profile[#definition.profile].radius > 0 and definition.segments or 0)
    end
    if definition.kind == M.KIND_EXTRUSION then
        return (definition.cap and #definition.profile * 2 or 0) + #definition.profile * 2
    end
    if definition.kind == M.KIND_CAPSULE then
        local halfBody = math.max(definition.height * 0.5 - definition.radius, 0)
        local regularRows = definition.rings * 2 - 1 + (halfBody > 0 and 1 or 0)
        return definition.segments * regularRows * 2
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
        if definition.extrusion.enabled then vertices, indices = planeExtrusion(definition)
        elseif definition.revolution.enabled then vertices, indices = planeRevolution(definition)
        else vertices, indices = plane(definition) end
    elseif definition.kind == M.KIND_CUBE and cubeHasBevel(definition) then
        vertices, indices = beveledCube(definition)
    elseif definition.kind == M.KIND_CYLINDER then
        vertices, indices = cylinder(definition)
    elseif definition.kind == M.KIND_CONE then
        vertices, indices = cone(definition)
    elseif definition.kind == M.KIND_PYRAMID then
        vertices, indices = pyramid(definition)
    elseif definition.kind == M.KIND_TORUS then
        vertices, indices = torus(definition)
    elseif definition.kind == M.KIND_FRUSTUM then
        vertices, indices = frustum(definition)
    elseif definition.kind == M.KIND_TUBE then
        vertices, indices = tube(definition)
    elseif definition.kind == M.KIND_REVOLUTION then
        vertices, indices = revolution(definition)
    elseif definition.kind == M.KIND_EXTRUSION then
        vertices, indices = extrusion(definition)
    elseif definition.kind == M.KIND_CAPSULE then
        vertices, indices = capsule(definition)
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
