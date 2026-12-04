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
local Material = require 'mesh_frame_material'

M.SCHEMA = 'mini-mbm-mesh-frame'
M.VERSION = 7

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

M.copy = copy

local function keyPart(value)
    local integer = type(value) == 'number' and math.tointeger(value)
    return integer and tostring(integer) or tostring(value)
end

function M.subsetIndex(value)
    if type(value) == 'table' then return value.index end
    return value
end

function M.subsetOrder(value)
    if type(value) == 'table' then return value.desired_order or value.index end
    return value
end

function M.setSubsetOrder(instance, order)
    local destination = M.ensureDestination(instance)
    local index = M.subsetIndex(destination.subset)
    destination.subset = {index = index, desired_order = order}
    return instance
end

function M.ensureDestination(instance)
    assert(type(instance.destination) == 'table', 'mesh_frame_invalid_destination')
    return instance.destination
end

function M.destinationFrame(instance)
    local destination = M.ensureDestination(instance)
    return destination and destination.frame
end

function M.destinationSubset(instance)
    local destination = M.ensureDestination(instance)
    return destination and M.subsetIndex(destination.subset)
end

function M.setDestinationFrame(instance, frame)
    M.ensureDestination(instance).frame = frame
    return instance
end

function M.setDestinationSubset(instance, subset)
    M.ensureDestination(instance).subset = subset
    return instance
end

function M.newNormals()
    return {
        mode = 'source',
        normalMethod = 1,
        normalSurfaceAngle = 25,
        edits = {},
    }
end

function M.ensureNormals(project)
    if type(project.normals) ~= 'table' then project.normals = M.newNormals() end
    local normals = project.normals
    if normals.mode ~= 'source' and normals.mode ~= 'add' and normals.mode ~= 'remove' then
        normals.mode = 'source'
    end
    if normals.normalMethod ~= 2 and normals.normalMethod ~= 3 then normals.normalMethod = 1 end
    if type(normals.normalSurfaceAngle) ~= 'number' then normals.normalSurfaceAngle = 25 end
    normals.normalSurfaceAngle = math.max(1, math.min(89, normals.normalSurfaceAngle))
    if type(normals.edits) ~= 'table' then normals.edits = {} end
    return normals
end

function M.newUvs()
    return {edits = {}}
end

function M.ensureUvs(project)
    if type(project.uv) ~= 'table' then project.uv = M.newUvs() end
    if type(project.uv.edits) ~= 'table' then project.uv.edits = {} end
    return project.uv
end

function M.newBoundaries()
    return {shapes = {}, sources = {}}
end

function M.newCaptures()
    return {}
end

function M.ensureCaptures(project)
    if type(project.captures) ~= 'table' then project.captures = M.newCaptures() end
    return project.captures
end

function M.ensureBoundaries(project)
    if type(project.boundaries) ~= 'table' then project.boundaries = M.newBoundaries() end
    if type(project.boundaries.shapes) ~= 'table' then project.boundaries.shapes = {} end
    if type(project.boundaries.sources) ~= 'table' then project.boundaries.sources = {} end
    return project.boundaries
end

function M.instanceKey(frame, subset)
    return keyPart(frame) .. ':' .. keyPart(M.subsetIndex(subset))
end

function M.newInstance(frame, subset)
    return {
        destination = {
            frame = frame,
            subset = subset,
        },
        visible = true,
        removed = false,
        transform = {
            rx = 0, ry = 0, rz = 0,
            sx = 1, sy = 1, sz = 1,
            dx = 0, dy = 0, dz = 0,
            invertX = false, invertY = false, invertZ = false,
        },
    }
end

function M.newImportedInstance(frame, subset, path, sourceFrame, sourceSubset)
    local instance = M.newInstance(frame, subset)
    instance.origin = {
        path = path,
        frame = sourceFrame,
        subset = sourceSubset,
    }
    return instance
end

function M.newPrimitiveInstance(frame, subset, definition)
    local instance = M.newInstance(frame, subset)
    instance.origin = {group = 'primitive', frame = 1, subset = 1}
    instance.primitive = copy(definition)
    return instance
end

function M.setBaseOrigin(instance, path, group)
    local destination = M.ensureDestination(instance)
    instance.origin = {
        path = path,
        frame = destination.frame,
        subset = M.subsetIndex(destination.subset),
        group = group or 'base',
    }
    return instance
end

function M.findInstance(project, frame, subset)
    local key = M.instanceKey(frame, subset)
    for _, instance in ipairs(project.instances or {}) do
        if M.instanceKey(M.destinationFrame(instance), M.destinationSubset(instance)) == key then return instance end
    end
    return nil
end

function M.syncInstances(project, frameCount, subsetCounts, sourcePath)
    project.instances = project.instances or {}
    local known = {}
    local representedBaseOrigins = {}
    local uniqueInstances = {}
    for _, instance in ipairs(project.instances) do
        local destination = M.ensureDestination(instance)
        local frame = destination and destination.frame
        local subset = M.subsetIndex(destination and destination.subset)
        if type(frame) == 'number' and type(subset) == 'number' then
            if instance.visible == nil then
                instance.visible = instance.enabled ~= false
            end
            if instance.removed == nil then
                -- Before visibility and removal were separate, `enabled=false`
                -- represented the soft-removed state.
                instance.removed = instance.enabled == false
            end
            instance.enabled = nil
            if not instance.transform then instance.transform = M.newInstance(frame, subset).transform end
            if sourcePath and instance.origin and instance.origin.group == 'base' then
                instance.origin.path = sourcePath
            elseif sourcePath and not instance.origin and frame <= frameCount then
                M.setBaseOrigin(instance, sourcePath)
            end
            local key = M.instanceKey(frame, subset)
            if instance.origin and instance.origin.group == 'base' then
                representedBaseOrigins[M.instanceKey(instance.origin.frame, instance.origin.subset)] = true
            end
            if not known[key] then
                known[key] = true
                uniqueInstances[#uniqueInstances + 1] = instance
            end
        end
    end
    project.instances = uniqueInstances
    for frame = 1, frameCount do
        local subsetCount = type(subsetCounts) == 'function' and subsetCounts(frame) or
            (subsetCounts and subsetCounts[frame]) or 0
        for subset = 1, subsetCount do
            local key = M.instanceKey(frame, subset)
            if not known[key] and not representedBaseOrigins[key] then
                local instance = M.newInstance(frame, subset)
                if sourcePath then M.setBaseOrigin(instance, sourcePath) end
                project.instances[#project.instances + 1] = instance
                known[key] = true
            end
        end
    end
    return project.instances
end

function M.new()
    return {
        schema = M.SCHEMA,
        version = M.VERSION,
        name = 'Untitled Mesh Frame Project',
        sourcePath = '',
        operations = {},
        normals = M.newNormals(),
        uv = M.newUvs(),
        boundaries = M.newBoundaries(),
        captures = M.newCaptures(),
        frames = {},
        instances = {},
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
            direction = {x = -0.88, y = -0.22, z = -0.43},
        },
        background = {r = 37 / 255, g = 37 / 255, b = 37 / 255, a = 1},
        material = Material.new(),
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
    Material.validate(project.material)
    if project.operations then assert(type(project.operations) == 'table', 'mesh_frame_invalid_operations') end
    if project.normals then
        assert(type(project.normals) == 'table', 'mesh_frame_invalid_normals')
        assert(project.normals.mode == 'source' or project.normals.mode == 'add' or
            project.normals.mode == 'remove', 'mesh_frame_invalid_normals')
        assert(project.normals.normalMethod == 1 or project.normals.normalMethod == 2 or
            project.normals.normalMethod == 3, 'mesh_frame_invalid_normals')
        assert(type(project.normals.normalSurfaceAngle) == 'number' and
            project.normals.normalSurfaceAngle >= 1 and project.normals.normalSurfaceAngle <= 89,
            'mesh_frame_invalid_normals')
        assert(type(project.normals.edits) == 'table', 'mesh_frame_invalid_normals')
    end
    assert(type(project.uv) == 'table', 'mesh_frame_invalid_uv')
    assert(type(project.uv.edits) == 'table', 'mesh_frame_invalid_uv')
    for key, edit in pairs(project.uv.edits) do
        assert(type(key) == 'string' and type(edit) == 'table', 'mesh_frame_invalid_uv')
        local mapping = edit.mapping or 'existing'
        assert(mapping == 'existing' or mapping == 'planar' or mapping == 'cylindrical' or
            mapping == 'spherical' or mapping == 'toroidal', 'mesh_frame_invalid_uv')
        for _, field in ipairs({'scaleU', 'scaleV', 'offsetU', 'offsetV', 'rotation'}) do
            if edit[field] ~= nil then assert(finite(edit[field]), 'mesh_frame_invalid_uv') end
        end
        if edit.flipU ~= nil then assert(type(edit.flipU) == 'boolean', 'mesh_frame_invalid_uv') end
        if edit.flipV ~= nil then assert(type(edit.flipV) == 'boolean', 'mesh_frame_invalid_uv') end
    end
    assert(type(project.boundaries) == 'table', 'mesh_frame_invalid_boundaries')
    assert(type(project.boundaries.shapes) == 'table', 'mesh_frame_invalid_boundaries')
    assert(type(project.boundaries.sources) == 'table', 'mesh_frame_invalid_boundaries')
    for _, shape in ipairs(project.boundaries.shapes) do
        assert(type(shape) == 'table' and type(shape.type) == 'string',
            'mesh_frame_invalid_boundary_shape')
    end
    assert(type(project.captures) == 'table', 'mesh_frame_invalid_captures')
    for _, capture in ipairs(project.captures) do
        assert(type(capture) == 'table' and type(capture.frame) == 'number' and capture.frame >= 1,
            'mesh_frame_invalid_capture')
        assert(type(capture.subset) == 'number' and capture.subset >= 1,
            'mesh_frame_invalid_capture')
        if capture.destinationFrame ~= nil then
            assert(type(capture.destinationFrame) == 'number' and capture.destinationFrame >= 1,
                'mesh_frame_invalid_capture')
        end
        assert(type(capture.sourcePath) == 'string' and capture.sourcePath ~= '',
            'mesh_frame_invalid_capture')
        if capture.kind == 'slice' then
            assert(type(capture.volume) == 'table', 'mesh_frame_invalid_slice')
            for _, field in ipairs({'x', 'y', 'z', 'width', 'height', 'depth', 'rx', 'ry', 'rz'}) do
                assert(finite(capture.volume[field]), 'mesh_frame_invalid_slice')
            end
            assert(capture.volume.width >= 0 and capture.volume.height > 0 and
                capture.volume.depth > 0, 'mesh_frame_invalid_slice')
            if capture.uv ~= nil then
                assert(type(capture.uv) == 'table', 'mesh_frame_invalid_slice')
                for _, field in ipairs({'scaleU', 'scaleV', 'offsetU', 'offsetV', 'rotation'}) do
                    if capture.uv[field] ~= nil then assert(finite(capture.uv[field]), 'mesh_frame_invalid_slice') end
                end
                if capture.uv.flipU ~= nil then assert(type(capture.uv.flipU) == 'boolean', 'mesh_frame_invalid_slice') end
                if capture.uv.flipV ~= nil then assert(type(capture.uv.flipV) == 'boolean', 'mesh_frame_invalid_slice') end
            end
        else
            assert(capture.auto == true or capture.auto == false, 'mesh_frame_invalid_capture')
        end
        assert(type(capture.volume) == 'table' and type(capture.volume.type) == 'string',
            'mesh_frame_invalid_capture')
        assert(capture.volume.type == 'cube' or capture.volume.type == 'sphere' or
            capture.volume.type == 'cylinder' or capture.volume.type == 'slice', 'mesh_frame_invalid_capture')
        for _, field in ipairs({'x', 'y', 'z', 'width', 'height', 'depth'}) do
            assert(finite(capture.volume[field]), 'mesh_frame_invalid_capture')
        end
        if capture.kind ~= 'slice' then
            assert(capture.volume.width > 0 and capture.volume.height > 0 and capture.volume.depth > 0,
                'mesh_frame_invalid_capture')
        end
        if capture.kind ~= 'slice' and not capture.auto then
            assert(capture.algorithm == 'center' or capture.algorithm == 'entire' or
                capture.algorithm == 'vertex' or capture.algorithm == 'intersect',
                'mesh_frame_invalid_capture')
        end
        for _, field in ipairs({'threshold', 'tolerance', 'minFaces'}) do
            if capture[field] ~= nil then assert(finite(capture[field]), 'mesh_frame_invalid_capture') end
        end
    end
    for key, source in pairs(project.boundaries.sources) do
        assert(type(key) == 'string' and type(source) == 'table',
            'mesh_frame_invalid_boundary_source')
        local shapes = source.shapes or source
        assert(type(shapes) == 'table', 'mesh_frame_invalid_boundary_source')
        for _, shape in ipairs(shapes) do
            assert(type(shape) == 'table' and type(shape.type) == 'string',
                'mesh_frame_invalid_boundary_shape')
        end
    end
    assert(type(project.frames) == 'table', 'mesh_frame_invalid_frames')
    if project.instances then
        assert(type(project.instances) == 'table', 'mesh_frame_invalid_instances')
        for _, instance in ipairs(project.instances) do
            assert(type(instance) == 'table', 'mesh_frame_invalid_instance')
            assert(instance.frame == nil and instance.subset == nil,
                'mesh_frame_legacy_destination')
            local destination = M.ensureDestination(instance)
            assert(type(destination) == 'table', 'mesh_frame_invalid_destination')
            assert(type(destination.frame) == 'number' and destination.frame >= 1,
                'mesh_frame_invalid_instance_source')
            local subset = M.subsetIndex(destination.subset)
            assert(type(subset) == 'number' and subset >= 1,
                'mesh_frame_invalid_instance_source')
            if type(destination.subset) == 'table' then
                assert(type(destination.subset.index) == 'number' and destination.subset.index >= 1,
                    'mesh_frame_invalid_instance_source')
                assert(type(destination.subset.desired_order) == 'number' and
                    destination.subset.desired_order >= 1,
                    'mesh_frame_invalid_instance_source')
            end
            if instance.origin then
                assert(type(instance.origin) == 'table', 'mesh_frame_invalid_instance_origin')
                assert(instance.origin.kind == nil, 'mesh_frame_legacy_origin')
                assert(type(instance.origin.frame) == 'number' and instance.origin.frame >= 1,
                    'mesh_frame_invalid_instance_origin')
                assert(type(instance.origin.subset) == 'number' and instance.origin.subset >= 1,
                    'mesh_frame_invalid_instance_origin')
                if instance.origin.group == 'primitive' then
                    assert(type(instance.primitive) == 'table' and type(instance.primitive.kind) == 'number',
                        'mesh_frame_invalid_primitive')
                else
                    assert(type(instance.origin.path) == 'string' and instance.origin.path ~= '',
                        'mesh_frame_invalid_instance_origin')
                end
                if instance.origin.group ~= nil then
                    assert(type(instance.origin.group) == 'string',
                        'mesh_frame_invalid_instance_origin')
                end
            end
            if instance.enabled ~= nil then assert(type(instance.enabled) == 'boolean',
                'mesh_frame_invalid_instance_enabled') end
            if instance.visible ~= nil then assert(type(instance.visible) == 'boolean',
                'mesh_frame_invalid_instance_visible') end
            if instance.removed ~= nil then assert(type(instance.removed) == 'boolean',
                'mesh_frame_invalid_instance_removed') end
            if instance.mergeGroup ~= nil then
                assert(type(instance.mergeGroup) == 'number' and
                    math.tointeger(instance.mergeGroup) == instance.mergeGroup and
                    instance.mergeGroup >= 1, 'mesh_frame_invalid_merge_group')
            end
            if instance.importMode ~= nil then
                assert(instance.importMode == 'compatible' or instance.importMode == 'rigid' or
                    instance.importMode == 'unskinned', 'mesh_frame_invalid_import_mode')
            end
            if instance.targetBone ~= nil then
                assert(type(instance.targetBone) == 'number' and
                    math.tointeger(instance.targetBone) == instance.targetBone and
                    instance.targetBone >= 1, 'mesh_frame_invalid_target_bone')
            end
            if instance.textures ~= nil then
                assert(type(instance.textures) == 'table', 'mesh_frame_invalid_instance_textures')
                for _, role in ipairs({'primary', 'normal', 'specular', 'emissive', 'mask'}) do
                    if instance.textures[role] ~= nil then
                        assert(type(instance.textures[role]) == 'string',
                            'mesh_frame_invalid_instance_textures')
                    end
                end
            end
            local transform = instance.transform
            if transform then
                validateVector(transform, {'rx', 'ry', 'rz', 'sx', 'sy', 'sz', 'dx', 'dy', 'dz'})
                for _, field in ipairs({'invertX', 'invertY', 'invertZ'}) do
                    if transform[field] ~= nil then
                        assert(type(transform[field]) == 'boolean', 'mesh_frame_invalid_instance_scale')
                    end
                end
                assert(transform.sx > 0 and transform.sy > 0 and transform.sz > 0,
                    'mesh_frame_invalid_instance_scale')
            end
        end
    end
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
