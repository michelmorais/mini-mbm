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
M.KIND_PLANE = 6

local function number(value, fallback, minimum)
    value = tonumber(value) or fallback
    if minimum then value = math.max(minimum, value) end
    return value
end

function M.definition(kind, values)
    values = values or {}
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

function M.build(factory, definition)
    assert(type(factory) == 'function', 'mesh_frame_primitive_factory_missing')
    definition = M.definition(definition and definition.kind, definition)
    local vertices, indices
    if definition.kind == M.KIND_PLANE then
        vertices, indices = plane(definition)
    else
        vertices, indices = cube(definition)
    end
    local asset = factory()
    assert(asset:addFrame(3), 'mesh_frame_primitive_frame_failed')
    local subset = asset:addSubSet(1)
    assert(subset and subset > 0, 'mesh_frame_primitive_subset_failed')
    assert(asset:addVertex(1, subset, vertices), 'mesh_frame_primitive_vertex_failed')
    assert(asset:addIndex(1, subset, indices), 'mesh_frame_primitive_index_failed')
    asset:setType('mesh')
    asset:setModeDraw('TRIANGLES')
    asset:addNormals()
    return asset
end

return M
