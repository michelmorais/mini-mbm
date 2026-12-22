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
    convex_polyhedron = true, triangle = true}
local MOTION_MODES = {follow_pose = true, kinematic = true, dynamic = true}
local AUTHORITIES = {pose = true, external = true, solver = true}
local BODY_TYPES = {kinematic = true, dynamic = true}
local MAX_COLLIDER_ID_BYTES = 0xFFFF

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
    elseif collider.shape == 'triangle' then
        if dimensions.points ~= nil then
            assert(type(dimensions.points) == 'table' and #dimensions.points == 3,
                'rig_physics_invalid_triangle_points')
            for _, point in ipairs(dimensions.points) do
                validateVector(point, 'rig_physics_invalid_triangle_point')
            end
        else
            validatePositive(dimensions.x, 'rig_physics_invalid_width')
            validatePositive(dimensions.y, 'rig_physics_invalid_height')
        end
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
    if collider.authority == 'pose' then
        collider.motion = 'follow_pose'
        collider.bodyType = 'kinematic'
    elseif collider.authority == 'external' then
        collider.motion = 'kinematic'
        collider.bodyType = 'kinematic'
    elseif collider.authority == 'solver' then
        collider.motion = 'dynamic'
        collider.bodyType = 'dynamic'
    end
end

function M.setMotion(collider, motion)
    assert(type(collider) == 'table', 'rig_physics_invalid_collider')
    assert(MOTION_MODES[motion], 'rig_physics_invalid_motion')
    collider.motion = motion
    collider.authority = motion == 'follow_pose' and 'pose' or
        motion == 'kinematic' and 'external' or 'solver'
    collider.bodyType = collider.authority == 'solver' and 'dynamic' or 'kinematic'
    return normalizeMotion(collider)
end

function M.normalizeMotion(collider)
    assert(type(collider) == 'table', 'rig_physics_invalid_collider')
    normalizeMotion(collider)
    return collider.authority, collider.bodyType
end

local function nextColliderId(rig)
    local id = rig.nextColliderId or 1
    while true do
        local candidate = 'collider_' .. tostring(id)
        id = id + 1
        local alreadyUsed = false
        for _, collider in ipairs(rig.colliders or {}) do
            if collider.id == candidate then
                alreadyUsed = true
                break
            end
        end
        if not alreadyUsed then
            rig.nextColliderId = id
            return candidate
        end
    end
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
    if collider.sensor == nil then collider.sensor = false end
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
    assert(type(collider.id) == 'string' and collider.id ~= '' and
        #collider.id <= MAX_COLLIDER_ID_BYTES, 'rig_physics_invalid_collider_id')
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

function M.renameCollider(rig, id, newId)
    assert(type(rig) == 'table' and type(rig.colliders) == 'table', 'rig_physics_invalid_rig')
    assert(type(newId) == 'string', 'rig_physics_invalid_collider_id')
    newId = newId:gsub('^%s+', ''):gsub('%s+$', '')
    assert(newId ~= '' and #newId <= MAX_COLLIDER_ID_BYTES, 'rig_physics_invalid_collider_id')
    local collider = M.findCollider(rig, id)
    assert(collider ~= nil, 'rig_physics_missing_collider')
    local existing = M.findCollider(rig, newId)
    assert(existing == nil or existing == collider, 'rig_physics_duplicate_collider_id')
    collider.id = newId
    return collider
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
