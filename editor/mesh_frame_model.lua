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
    local index = M.subsetIndex(instance.subset)
    instance.subset = {index = index, desired_order = order}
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

function M.instanceKey(frame, subset)
    return keyPart(frame) .. ':' .. keyPart(M.subsetIndex(subset))
end

function M.newInstance(frame, subset)
    return {
        frame = frame,
        subset = subset,
        visible = true,
        removed = false,
        transform = {
            rx = 0, ry = 0, rz = 0,
            sx = 1, sy = 1, sz = 1,
            dx = 0, dy = 0, dz = 0,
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

function M.setBaseOrigin(instance, path, group)
    instance.origin = {
        path = path,
        frame = instance.frame,
        subset = M.subsetIndex(instance.subset),
        group = group or 'base',
    }
    return instance
end

function M.findInstance(project, frame, subset)
    local key = M.instanceKey(frame, subset)
    for _, instance in ipairs(project.instances or {}) do
        if M.instanceKey(instance.frame, instance.subset) == key then return instance end
    end
    return nil
end

function M.syncInstances(project, frameCount, subsetCounts, sourcePath)
    project.instances = project.instances or {}
    local known = {}
    local uniqueInstances = {}
    for _, instance in ipairs(project.instances) do
        local subset = M.subsetIndex(instance.subset)
        if type(instance.frame) == 'number' and type(subset) == 'number' then
            if instance.visible == nil then
                instance.visible = instance.enabled ~= false
            end
            if instance.removed == nil then
                -- Before visibility and removal were separate, `enabled=false`
                -- represented the soft-removed state.
                instance.removed = instance.enabled == false
            end
            instance.enabled = nil
            if not instance.transform then instance.transform = M.newInstance(instance.frame, instance.subset).transform end
            if instance.origin then
                -- `kind` was used by an early format and is no longer needed:
                -- the origin path/frame/subset plus the optional group fully
                -- describe where this destination instance comes from.
                local legacyKind = instance.origin.kind
                if instance.origin.group == nil then
                    if legacyKind == 'base' then
                        instance.origin.group = 'base'
                    elseif legacyKind == 'mesh' then
                        instance.origin.group = 'mesh:legacy'
                    elseif legacyKind == 'subset' then
                        instance.origin.group = 'subset:legacy'
                    end
                end
                instance.origin.kind = nil
            end
            if sourcePath and instance.origin and instance.origin.group == 'base' then
                instance.origin.path = sourcePath
            elseif sourcePath and not instance.origin and instance.frame <= frameCount then
                M.setBaseOrigin(instance, sourcePath)
            end
            local key = M.instanceKey(instance.frame, subset)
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
            if not known[key] then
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
    assert(type(project.frames) == 'table', 'mesh_frame_invalid_frames')
    if project.instances then
        assert(type(project.instances) == 'table', 'mesh_frame_invalid_instances')
        for _, instance in ipairs(project.instances) do
            assert(type(instance) == 'table', 'mesh_frame_invalid_instance')
            assert(type(instance.frame) == 'number' and instance.frame >= 1,
                'mesh_frame_invalid_instance_source')
            local subset = M.subsetIndex(instance.subset)
            assert(type(subset) == 'number' and subset >= 1,
                'mesh_frame_invalid_instance_source')
            if type(instance.subset) == 'table' then
                assert(type(instance.subset.index) == 'number' and instance.subset.index >= 1,
                    'mesh_frame_invalid_instance_source')
                assert(type(instance.subset.desired_order) == 'number' and
                    instance.subset.desired_order >= 1,
                    'mesh_frame_invalid_instance_source')
            end
            if instance.origin then
                assert(type(instance.origin) == 'table', 'mesh_frame_invalid_instance_origin')
                if instance.origin.kind ~= nil then
                    assert(instance.origin.kind == 'base' or instance.origin.kind == 'subset' or
                        instance.origin.kind == 'mesh',
                        'mesh_frame_invalid_instance_origin')
                end
                assert(type(instance.origin.path) == 'string' and instance.origin.path ~= '',
                    'mesh_frame_invalid_instance_origin')
                assert(type(instance.origin.frame) == 'number' and instance.origin.frame >= 1,
                    'mesh_frame_invalid_instance_origin')
                assert(type(instance.origin.subset) == 'number' and instance.origin.subset >= 1,
                    'mesh_frame_invalid_instance_origin')
                if instance.origin.group ~= nil then
                    assert(type(instance.origin.group) == 'string' or
                        type(instance.origin.group) == 'number',
                        'mesh_frame_invalid_instance_origin')
                end
            end
            if instance.enabled ~= nil then assert(type(instance.enabled) == 'boolean',
                'mesh_frame_invalid_instance_enabled') end
            if instance.visible ~= nil then assert(type(instance.visible) == 'boolean',
                'mesh_frame_invalid_instance_visible') end
            if instance.removed ~= nil then assert(type(instance.removed) == 'boolean',
                'mesh_frame_invalid_instance_removed') end
            local transform = instance.transform
            if transform then
                validateVector(transform, {'rx', 'ry', 'rz', 'sx', 'sy', 'sz', 'dx', 'dy', 'dz'})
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
