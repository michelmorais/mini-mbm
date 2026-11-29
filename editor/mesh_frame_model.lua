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

   Mesh Frame Editor project model.

]]--

local M = {}

M.SCHEMA = 'mini-mbm-mesh-frame'
M.VERSION = 1

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

M.copy = copy

function M.new()
    return {
        schema = M.SCHEMA,
        version = M.VERSION,
        name = 'Untitled Mesh Frame Project',
        sourcePath = '',
        operations = {},
        frames = {},
        selectedFrame = 0,
        selectedSubset = 0,
        frameScope = 'all',
        subsetScope = 'all',
        viewport = {
            azimuth = 0.3,
            elevation = 0.3,
            distance = 500,
            focusX = 0,
            focusY = 0,
            focusZ = 0,
        },
        light = {
            enabled = true,
            ambient = {r = 0.18, g = 0.18, b = 0.22, a = 1},
            directional = {r = 1, g = 0.96, b = 0.9, a = 1},
            direction = {x = 0.35, y = -0.75, z = 0.45},
        },
        background = {r = 37 / 255, g = 37 / 255, b = 37 / 255, a = 1},
    }
end

function M.ensureSelection(project)
    project.frameScope = project.frameScope == 'current' and 'current' or 'all'
    project.subsetScope = project.subsetScope == 'current' and 'current' or 'all'
    if project.frameScope == 'all' then project.subsetScope = 'all' end
    return project
end

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function validateVector(vector, fields)
    assert(type(vector) == 'table', 'mesh_frame_invalid_vector')
    for _, field in ipairs(fields) do assert(finite(vector[field]), 'mesh_frame_invalid_vector') end
end

function M.validate(project)
    assert(type(project) == 'table', 'mesh_frame_invalid_project')
    M.ensureSelection(project)
    assert(project.schema == M.SCHEMA, 'mesh_frame_invalid_schema')
    assert(project.version == M.VERSION, 'mesh_frame_unsupported_version')
    assert(type(project.name) == 'string' and project.name ~= '', 'mesh_frame_invalid_name')
    assert(type(project.sourcePath) == 'string', 'mesh_frame_invalid_source')
    if project.operations then assert(type(project.operations) == 'table', 'mesh_frame_invalid_operations') end
    assert(type(project.frames) == 'table', 'mesh_frame_invalid_frames')
    assert(type(project.selectedFrame) == 'number' and project.selectedFrame >= 0,
        'mesh_frame_invalid_selection')
    assert(type(project.selectedSubset) == 'number' and project.selectedSubset >= 0,
        'mesh_frame_invalid_selection')
    assert(project.frameScope == 'current' or project.frameScope == 'all',
        'mesh_frame_invalid_selection_scope')
    assert(project.subsetScope == 'current' or project.subsetScope == 'all',
        'mesh_frame_invalid_selection_scope')
    validateVector(project.viewport, {'azimuth', 'elevation', 'distance', 'focusX', 'focusY', 'focusZ'})
    assert(project.viewport.distance > 0, 'mesh_frame_invalid_camera')
    assert(type(project.light) == 'table', 'mesh_frame_invalid_light')
    assert(type(project.light.enabled) == 'boolean', 'mesh_frame_invalid_light')
    validateVector(project.light.ambient, {'r', 'g', 'b', 'a'})
    validateVector(project.light.directional, {'r', 'g', 'b', 'a'})
    validateVector(project.light.direction, {'x', 'y', 'z'})
    if project.light.orbit then
        validateVector(project.light.orbit, {'azimuth', 'elevation'})
    end
    if project.background then
        validateVector(project.background, {'r', 'g', 'b', 'a'})
    end
    return true
end

return M
