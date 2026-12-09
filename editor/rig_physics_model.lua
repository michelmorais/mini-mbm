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

   Rig physics authoring model.

   This is deliberately editor-side and backend-neutral. It stores collider intent and stable
   rig references; it does not create Box2D/Bullet bodies and is not an MSH persistence contract.

]]--

local M = {}

M.SCHEMA = 'mini-mbm-rig-physics'
M.VERSION = 1

local TARGET_KINDS = {bone = true, part = true, socket = true}
local SHAPES = {cube = true, sphere = true, capsule = true, cylinder = true,
    convex_polyhedron = true}
local MOTION_MODES = {follow_pose = true, kinematic = true, dynamic = true}
local AUTHORITIES = {pose = true, external = true, solver = true}
local BODY_TYPES = {kinematic = true, dynamic = true}

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

M.copy = copy

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function validStableId(value)
    if type(value) == 'string' then return value ~= '' end
    return type(value) == 'number' and math.tointeger(value) ~= nil and value > 0
end

local function validateVector(value, name)
    assert(type(value) == 'table', name .. '_vector')
    for _, field in ipairs({'x', 'y', 'z'}) do
        assert(finite(value[field]), name .. '_vector')
    end
end

local function validateTarget(target, name)
    assert(type(target) == 'table', name .. '_target')
    assert(TARGET_KINDS[target.kind], name .. '_target_kind')
    assert(validStableId(target.id), name .. '_target_id')
    if target.tailOffset ~= nil then validateVector(target.tailOffset, name .. '_tail_offset') end
end

local function validatePositive(value, name)
    assert(finite(value) and value > 0, name)
end

local function validateShape(collider)
    assert(SHAPES[collider.shape], 'rig_physics_invalid_shape')
    local dimensions = collider.dimensions
    assert(type(dimensions) == 'table', 'rig_physics_invalid_dimensions')
    if collider.shape == 'cube' then
        validatePositive(dimensions.x, 'rig_physics_invalid_width')
        validatePositive(dimensions.y, 'rig_physics_invalid_height')
        validatePositive(dimensions.z, 'rig_physics_invalid_depth')
    elseif collider.shape == 'sphere' then
        validatePositive(dimensions.radius, 'rig_physics_invalid_radius')
    elseif collider.shape == 'capsule' then
        validatePositive(dimensions.radius, 'rig_physics_invalid_radius')
        validatePositive(dimensions.length, 'rig_physics_invalid_length')
    elseif collider.shape == 'cylinder' then
        validatePositive(dimensions.radius, 'rig_physics_invalid_radius')
        validatePositive(dimensions.length, 'rig_physics_invalid_length')
    else
        assert(type(dimensions.points) == 'table' and #dimensions.points >= 4,
            'rig_physics_invalid_points')
        for _, point in ipairs(dimensions.points) do
            validateVector(point, 'rig_physics_invalid_point')
        end
    end
end

local function normalizeMotion(collider)
    local motion = collider.motion or 'follow_pose'
    if collider.authority == nil then
        collider.authority = motion == 'follow_pose' and 'pose' or
            motion == 'kinematic' and 'external' or 'solver'
    end
    if collider.bodyType == nil then
        collider.bodyType = collider.authority == 'solver' and 'dynamic' or 'kinematic'
    end
    if collider.motion == nil then
        collider.motion = collider.authority == 'pose' and 'follow_pose' or
            collider.authority == 'external' and 'kinematic' or 'dynamic'
    end
end

function M.normalizeMotion(collider)
    assert(type(collider) == 'table', 'rig_physics_invalid_collider')
    normalizeMotion(collider)
    return collider.authority, collider.bodyType
end

local function nextColliderId(rig)
    local id = rig.nextColliderId or 1
    rig.nextColliderId = id + 1
    return 'collider_' .. tostring(id)
end

function M.new()
    return {
        schema = M.SCHEMA,
        version = M.VERSION,
        nextColliderId = 1,
        colliders = {},
    }
end

function M.newCollider(rig, definition)
    assert(type(rig) == 'table', 'rig_physics_invalid_rig')
    assert(type(definition) == 'table', 'rig_physics_invalid_collider')
    assert(type(rig.colliders) == 'table', 'rig_physics_invalid_colliders')
    local collider = copy(definition)
    if collider.id == nil then collider.id = nextColliderId(rig) end
    assert(type(collider.id) == 'string' and collider.id ~= '', 'rig_physics_invalid_collider_id')
    if collider.enabled == nil then collider.enabled = true end
    collider.projection = nil
    normalizeMotion(collider)
    if collider.sensor == nil then collider.sensor = true end
    if collider.offset == nil then collider.offset = {x = 0, y = 0, z = 0} end
    if collider.rotation == nil then collider.rotation = {x = 0, y = 0, z = 0, w = 1} end
    if collider.scale == nil then collider.scale = {x = 1, y = 1, z = 1} end
    M.validateCollider(collider)
    assert(not M.findCollider(rig, collider.id), 'rig_physics_duplicate_collider_id')
    table.insert(rig.colliders, collider)
    return collider
end

function M.validateCollider(collider)
    assert(type(collider) == 'table', 'rig_physics_invalid_collider')
    assert(type(collider.id) == 'string' and collider.id ~= '', 'rig_physics_invalid_collider_id')
    validateTarget(collider.target, 'rig_physics_invalid')
    if collider.targetEnd ~= nil then
        validateTarget(collider.targetEnd, 'rig_physics_invalid')
        assert(collider.targetEnd.kind == collider.target.kind, 'rig_physics_mixed_target_kinds')
    end
    normalizeMotion(collider)
    assert(MOTION_MODES[collider.motion], 'rig_physics_invalid_motion')
    assert(AUTHORITIES[collider.authority], 'rig_physics_invalid_authority')
    assert(BODY_TYPES[collider.bodyType], 'rig_physics_invalid_body_type')
    if collider.authority == 'pose' then
        assert(collider.bodyType == 'kinematic', 'rig_physics_pose_requires_kinematic')
    elseif collider.authority == 'solver' then
        assert(collider.bodyType == 'dynamic', 'rig_physics_solver_requires_dynamic')
    end
    if collider.enabled ~= nil then assert(type(collider.enabled) == 'boolean', 'rig_physics_invalid_enabled') end
    if collider.sensor ~= nil then assert(type(collider.sensor) == 'boolean', 'rig_physics_invalid_sensor') end
    if collider.offset ~= nil then validateVector(collider.offset, 'rig_physics_invalid_offset') end
    if collider.scale ~= nil then
        validateVector(collider.scale, 'rig_physics_invalid_scale')
        validatePositive(collider.scale.x, 'rig_physics_invalid_scale')
        validatePositive(collider.scale.y, 'rig_physics_invalid_scale')
        validatePositive(collider.scale.z, 'rig_physics_invalid_scale')
    end
    if collider.rotation ~= nil then
        assert(type(collider.rotation) == 'table', 'rig_physics_invalid_rotation')
        for _, field in ipairs({'x', 'y', 'z', 'w'}) do
            assert(finite(collider.rotation[field]), 'rig_physics_invalid_rotation')
        end
    end
    validateShape(collider)
    return true
end

function M.findCollider(rig, id)
    assert(type(rig) == 'table' and type(rig.colliders) == 'table', 'rig_physics_invalid_rig')
    for index, collider in ipairs(rig.colliders) do
        if collider.id == id then return collider, index end
    end
    return nil
end

function M.updateCollider(rig, id, definition)
    assert(type(rig) == 'table' and type(rig.colliders) == 'table', 'rig_physics_invalid_rig')
    assert(type(definition) == 'table', 'rig_physics_invalid_collider')
    local _, index = M.findCollider(rig, id)
    assert(index ~= nil, 'rig_physics_missing_collider')
    local collider = copy(definition)
    collider.id = id
    M.validateCollider(collider)
    rig.colliders[index] = collider
    return collider
end

function M.removeCollider(rig, id)
    local _, index = M.findCollider(rig, id)
    if not index then return false end
    table.remove(rig.colliders, index)
    return true
end

local function stableId(value)
    if type(value) == 'number' then return string.format('%d', value) end
    return string.format('%q', value)
end

local function vectorLiteral(value)
    return string.format('{x=%.9g,y=%.9g,z=%.9g}', value.x, value.y, value.z)
end

local function targetLiteral(value)
    local tailOffset = value.tailOffset
    if tailOffset then
        return string.format('{kind=%q,id=%s,tailOffset=%s}', value.kind, stableId(value.id),
            vectorLiteral(tailOffset))
    end
    return string.format('{kind=%q,id=%s}', value.kind, stableId(value.id))
end

local function colliderLiteral(collider)
    local dimensions = collider.dimensions
    local dimensionsLiteral
    if collider.shape == 'cube' then
        dimensionsLiteral = string.format('{x=%.9g,y=%.9g,z=%.9g}', dimensions.x, dimensions.y, dimensions.z)
    elseif collider.shape == 'sphere' then
        dimensionsLiteral = string.format('{radius=%.9g}', dimensions.radius)
    elseif collider.shape == 'capsule' or collider.shape == 'cylinder' then
        dimensionsLiteral = string.format('{radius=%.9g,length=%.9g}', dimensions.radius, dimensions.length)
    else
        local points = {}
        for _, point in ipairs(dimensions.points) do
            points[#points + 1] = vectorLiteral(point)
        end
        dimensionsLiteral = '{points={' .. table.concat(points, ',') .. '}}'
    end
    return string.format(
        '{id=%q,target=%s,targetEnd=%s,shape=%q,dimensions=%s,motion=%q,authority=%q,bodyType=%q,sensor=%s,enabled=%s,offset=%s,rotation={x=%.9g,y=%.9g,z=%.9g,w=%.9g},scale=%s}',
        collider.id, targetLiteral(collider.target), collider.targetEnd and targetLiteral(collider.targetEnd) or 'nil',
        collider.shape, dimensionsLiteral, collider.motion, collider.authority, collider.bodyType, tostring(collider.sensor),
        tostring(collider.enabled), vectorLiteral(collider.offset), collider.rotation.x, collider.rotation.y,
        collider.rotation.z, collider.rotation.w, vectorLiteral(collider.scale))
end

function M.serialize(rig)
    M.validate(rig)
    local lines = {
        'return {',
        string.format('    schema=%q,', M.SCHEMA),
        string.format('    version=%d,', M.VERSION),
        string.format('    nextColliderId=%d,', rig.nextColliderId),
        '    colliders={',
    }
    for _, collider in ipairs(rig.colliders) do
        lines[#lines + 1] = '        ' .. colliderLiteral(collider) .. ','
    end
    lines[#lines + 1] = '    },'
    lines[#lines + 1] = '}'
    return table.concat(lines, '\n') .. '\n'
end

function M.saveFile(path, rig)
    assert(type(path) == 'string' and path ~= '', 'rig_physics_invalid_path')
    local content = M.serialize(rig)
    local file, openError = io.open(path, 'w')
    if not file then return false, openError end
    local ok, writeError = file:write(content)
    file:close()
    if not ok then return false, writeError end
    return true
end

function M.loadFile(path)
    assert(type(path) == 'string' and path ~= '', 'rig_physics_invalid_path')
    local chunk, loadError = loadfile(path, 't', {})
    if not chunk then return nil, loadError end
    local ok, rig = pcall(chunk)
    if not ok then return nil, rig end
    local valid, validationError = pcall(M.validate, rig)
    if not valid then return nil, validationError end
    return rig
end

function M.sidecarPath(meshPath)
    assert(type(meshPath) == 'string' and meshPath ~= '', 'rig_physics_invalid_mesh_path')
    return meshPath .. '.rigphysics.lua'
end

function M.validate(rig)
    assert(type(rig) == 'table', 'rig_physics_invalid_rig')
    assert(rig.schema == M.SCHEMA, 'rig_physics_invalid_schema')
    assert(rig.version == M.VERSION, 'rig_physics_unsupported_version')
    assert(type(rig.colliders) == 'table', 'rig_physics_invalid_colliders')
    assert(type(rig.nextColliderId) == 'number' and math.tointeger(rig.nextColliderId) and
        rig.nextColliderId > 0, 'rig_physics_invalid_next_id')
    local ids = {}
    for _, collider in ipairs(rig.colliders) do
        M.validateCollider(collider)
        assert(not ids[collider.id], 'rig_physics_duplicate_collider_id')
        ids[collider.id] = true
    end
    return true
end

return M
