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
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                             |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|
]]--

package.path = 'editor/?.lua;' .. package.path
local Primitives = require 'mesh_frame_primitives'
local temporaryFiles = {}

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function checkGeometry(definition, expectedVertices, expectedTriangles)
    local vertices, indices, normalized = Primitives.generate(definition)
    assert(#vertices == expectedVertices, 'unexpected primitive vertex count')
    assert(#indices == expectedTriangles * 3, 'unexpected primitive triangle count')
    assert(#vertices == Primitives.vertexCount(normalized), 'vertex estimate mismatch')
    assert(#indices / 3 == Primitives.triangleCount(normalized), 'triangle estimate mismatch')
    for _, point in ipairs(vertices) do
        for _, field in ipairs({'x', 'y', 'z', 'u', 'v', 'nx', 'ny', 'nz'}) do
            assert(finite(point[field]), 'primitive contains a non-finite value: ' .. field)
        end
        assert(point.u >= 0 and point.u <= 1 and point.v >= 0 and point.v <= 1,
            'primitive UV is outside [0, 1]')
    end
    local seamVertices = 0
    for _, point in ipairs(vertices) do
        if point.u == 0 then seamVertices = seamVertices + 1 end
    end
    assert(seamVertices > 0, 'spherical primitive has no UV seam')
    for index = 1, #indices, 3 do
        local a, b, c = vertices[indices[index]], vertices[indices[index + 1]], vertices[indices[index + 2]]
        assert(a and b and c, 'primitive index is out of range')
        local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
        local acx, acy, acz = c.x - a.x, c.y - a.y, c.z - a.z
        local nx = aby * acz - abz * acy
        local ny = abz * acx - abx * acz
        local nz = abx * acy - aby * acx
        assert(nx * nx + ny * ny + nz * nz > 0.00000001, 'primitive contains a degenerate triangle')
        assert(nx * a.nx + ny * a.ny + nz * a.nz > 0,
            'primitive triangle winding disagrees with its normal')
    end
end

local function checkBuild(definition, expectedVertices, expectedTriangles)
    local asset = Primitives.build(function() return meshDebug:new() end, definition)
    assert(asset:check(), 'generated primitive failed mesh validation')
    assert(asset:getTotalFrame() == 1 and asset:getTotalSubset(1) == 1, 'primitive layout is invalid')
    assert(asset:getTotalVertex(1, 1) == expectedVertices, 'built primitive vertex count mismatch')
    assert(asset:getTotalIndex(1, 1) == expectedTriangles * 3, 'built primitive index count mismatch')
    local path = os.tmpname()
    temporaryFiles[#temporaryFiles + 1] = path
    assert(asset:save(path, false, false), 'generated primitive could not be saved')
    local loaded = meshDebug:new()
    assert(loaded:load(path), 'generated primitive could not be reloaded')
    assert(loaded:getTotalVertex(1, 1) == expectedVertices, 'reloaded vertex count mismatch')
    assert(loaded:getTotalIndex(1, 1) == expectedTriangles * 3, 'reloaded index count mismatch')
    local loadedVertices = loaded:getVertex(1, 1, 1, expectedVertices)
    if expectedVertices == 1 then loadedVertices = {loadedVertices} end
    for _, point in ipairs(loadedVertices or {}) do
        assert(finite(point.nx) and finite(point.ny) and finite(point.nz),
            'reloaded primitive lost normals')
    end
end

local function checkPartialRevolutionCaps(definition, expectedNormal)
    local vertices, indices = Primitives.generate(definition)
    local sideTriangles = 4 * definition.revolution.segments * 2
    for triangle = sideTriangles + 1, #indices / 3 do
        local offset = (triangle - 1) * 3 + 1
        local a, b, c = vertices[indices[offset]], vertices[indices[offset + 1]], vertices[indices[offset + 2]]
        local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
        local acx, acy, acz = c.x - a.x, c.y - a.y, c.z - a.z
        local nx = aby * acz - abz * acy
        local ny = abz * acx - abx * acz
        local nz = abx * acy - aby * acx
        assert(nx * expectedNormal.x + ny * expectedNormal.y + nz * expectedNormal.z > 0,
            'partial revolution cap winding is inverted')
    end
end

local function checkEstimate(kind, values, expectedVertices, expectedTriangles)
    local definition = Primitives.definition(kind, values)
    local estimate = Primitives.estimate(definition)
    assert(estimate.vertices == expectedVertices, 'primitive estimate vertex count mismatch')
    assert(estimate.triangles == expectedTriangles, 'primitive estimate triangle count mismatch')
    assert(estimate.withinLimit, 'supported primitive unexpectedly exceeded vertex limit')
end

function onInitScene()
    local ok, errorMessage = pcall(function()
        checkEstimate(Primitives.KIND_CUBE, {width = 20, height = 30, depth = 40}, 24, 12)
        checkEstimate(Primitives.KIND_CUBE,
            {width = 100, height = 80, depth = 60, bevel = true, bevelWidth = 8,
             bevelRounded = true, bevelSegments = 4, bevelFront = true, bevelBack = true,
             bevelCorners = true}, 1200, 400)
        checkEstimate(Primitives.KIND_PLANE, {width = 20, height = 30}, 4, 2)
        local partialRevolution = Primitives.definition(Primitives.KIND_PLANE,
            {width = 20, height = 20, planeSegmentsX = 1, planeSegmentsY = 1,
             planeRevolution = true, planeRevolutionStart = {x = -20, y = 20},
             planeRevolutionEnd = {x = 20, y = 20}, planeRevolutionAngle = 180,
             planeRevolutionSegments = 8})
        checkGeometry(partialRevolution, 136, 68)
        checkPartialRevolutionCaps(partialRevolution, {x = 0, y = 0, z = 1})
        checkEstimate(Primitives.KIND_CYLINDER,
            {radius = 20, height = 40, segments = 12, cap = true}, 54, 48)
        checkEstimate(Primitives.KIND_CYLINDER,
            {radius = 20, height = 40, segments = 12, cap = false}, 26, 24)
        checkEstimate(Primitives.KIND_CONE,
            {radius = 20, height = 40, segments = 12, cap = true}, 28, 24)
        checkEstimate(Primitives.KIND_CONE,
            {radius = 20, height = 40, segments = 12, cap = false}, 14, 12)

        local sphere = Primitives.definition(Primitives.KIND_SPHERE,
            {radius = 20, segments = 12, rings = 6})
        checkGeometry(sphere, 67, 120)
        checkBuild(sphere, 67, 120)

        local hemisphere = Primitives.definition(Primitives.KIND_HEMISPHERE,
            {radius = 20, segments = 12, rings = 6})
        checkGeometry(hemisphere, 79, 132)
        checkBuild(hemisphere, 79, 132)

        local cap = Primitives.definition(Primitives.KIND_HEMISPHERE,
            {radius = 20, angleStart = -25, angleEnd = 55, segments = 10, rings = 4})
        checkGeometry(cap, 55, 80)

        local pyramid = Primitives.definition(Primitives.KIND_PYRAMID,
            {radius = 20, height = 40, sides = 5, cap = true})
        checkGeometry(pyramid, 22, 10)
        checkBuild(pyramid, 22, 10)

        local openPyramid = Primitives.definition(Primitives.KIND_PYRAMID,
            {radius = 20, height = 40, sides = 3, cap = false})
        checkGeometry(openPyramid, 9, 3)

        local beveledCube = Primitives.definition(Primitives.KIND_CUBE,
            {width = 100, height = 80, depth = 60, bevel = true, bevelWidth = 8,
             bevelRounded = true, bevelSegments = 4, bevelFront = true, bevelBack = true,
             bevelCorners = true})
        checkGeometry(beveledCube, 1200, 400)
        checkBuild(beveledCube, 1200, 400)

        local oversized = Primitives.estimate(Primitives.definition(Primitives.KIND_HEMISPHERE,
            {angleStart = -45, angleEnd = 45, segments = 255, rings = 255}))
        assert(not oversized.withinLimit and oversized.vertices == 65536,
            'primitive vertex budget did not reject an oversized cap')
        print('MESH FRAME PRIMITIVES SMOKETEST OK')
    end)
    for _, path in ipairs(temporaryFiles) do
        meshDebug:fakeRelease(path)
        os.remove(path)
    end
    if not ok then print('MESH FRAME PRIMITIVES SMOKETEST FAIL: ' .. tostring(errorMessage)) end
    mbm.quit()
end

function onLoop(delta) end
