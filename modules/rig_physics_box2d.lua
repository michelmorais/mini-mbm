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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|
]]--

local M = {}

M.VERSION = 2

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function positive(value, fallback)
    value = tonumber(value) or fallback
    assert(value > 0 and value == value and math.abs(value) < math.huge, 'rig_physics_box2d_invalid_size')
    return value
end

local function scaleValue(scale, field)
    return math.abs(tonumber(scale and scale[field]) or 1)
end

local function projectedSegmentLength(state)
    local start, finish = state.start or {}, state.finish or {}
    local dx = (finish.x or 0) - (start.x or 0)
    local dy = (finish.y or 0) - (start.y or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function geometry(definition, state)
    local dimensions = definition.dimensions or {}
    local scale = definition.scale or state.scale or {}
    local scaleX, scaleY = scaleValue(scale, 'x'), scaleValue(scale, 'y')
    local widthScale = scaleX
    local heightScale = scaleY
    local shape = definition.shape
    if shape == 'sphere' then
        local radius = positive(dimensions.radius, 0.5) * math.max(widthScale, heightScale)
        return {kind='circle', width=radius * 2, height=radius * 2,
            physics={{type='sphere', center={x=0, y=0, z=0}, ray=radius}}}
    end

    if shape == 'cube' then
        local width = positive(dimensions.x, 1) * widthScale
        local height = positive(dimensions.y, 1) * heightScale
        return {kind='rectangle', width=width, height=height,
            physics={{type='cube', center={x=0, y=0, z=0},
                half={x=width * 0.5, y=height * 0.5, z=0}}}}
    end

    if shape == 'capsule' or shape == 'cylinder' then
        local radius = positive(dimensions.radius, 0.5) * math.max(widthScale, heightScale)
        local length = projectedSegmentLength(state)
        if length <= 0.00001 then length = positive(dimensions.length, 1) end
        length = length * math.max(widthScale, heightScale)
        if shape == 'capsule' then
            return {kind='rectangle', width=length + radius * 2, height=radius * 2,
                physics={{type='cube', center={x=0, y=0, z=0},
                    half={x=length * 0.5, y=radius, z=0}},
                    {type='sphere', center={x=-length * 0.5, y=0, z=0}, ray=radius},
                    {type='sphere', center={x=length * 0.5, y=0, z=0}, ray=radius}}}
        end
        return {kind='rectangle', width=length, height=radius * 2,
            physics={{type='cube', center={x=0, y=0, z=0},
                half={x=length * 0.5, y=radius, z=0}}}}
    end

    error('rig_physics_box2d_shape_unsupported_' .. tostring(shape))
end

local function defaultShapeFactory(state, id)
    assert(type(shape) == 'table' and type(shape.new) == 'function',
        'rig_physics_box2d_shape_factory_unavailable')
    local position = state.renderPosition or state.position or {}
    local object = shape:new('3d', position.x or 0, position.y or 0, position.z or 0)
    object.name = 'rig_physics_' .. tostring(id)
    object.visible = false
    object.alwaysRender = true
    return object
end

local function colliderIdentity(definition, state, rigId)
    local identity = state.identity or {
        colliderId=tostring(definition.id),
        target=definition.target,
        targetEnd=definition.targetEnd,
        shape=definition.shape,
    }
    identity = copy(identity)
    if rigId ~= nil then identity.rigId = rigId end
    return identity
end

local function tagProxy(proxy, definition, state, rigId)
    local identity = colliderIdentity(definition, state, rigId)
    proxy.rigPhysicsCollider = identity
    proxy.rigPhysicsColliderId = identity.colliderId
    proxy.rigPhysicsTarget = copy(identity.target)
    proxy.rigPhysicsTargetEnd = copy(identity.targetEnd)
end

local function setProxyTransform(world, proxy, state)
    local position = state.renderPosition or state.position
    local physicsPosition = state.physicsPosition or position
    local angle = state.angle or 0
    local rotation = state.renderRotation or {x=0, y=0, z=angle}
    proxy:setPos(position.x, position.y, position.z or 0)
    proxy:setAngle(rotation.x or 0, rotation.y or 0, rotation.z or 0)
    world:setTransform(proxy, physicsPosition.x, physicsPosition.y, angle)
end

local function motionProfile(definition, state)
    local motion = (state and state.motion) or definition.motion or 'follow_pose'
    local authority = (state and state.authority) or definition.authority or
        (motion == 'follow_pose' and 'pose' or motion == 'kinematic' and 'external' or 'solver')
    local bodyType = (state and state.bodyType) or definition.bodyType or (authority == 'solver' and 'dynamic' or 'kinematic')
    return motion, authority, bodyType
end

local function configurationSignature(definition, spec)
    local dimensions = definition.dimensions or {}
    local scale = definition.scale or {}
    local _, authority, bodyType = motionProfile(definition, nil)
    return string.format('%s|%s|%s|%s|%.9g|%.9g|%.9g|%.9g|%.9g|%.9g|%s',
        tostring(definition.shape), 'xy', authority, bodyType, spec.width, spec.height,
        scale.x or 1, scale.y or 1, scale.z or 1,
        dimensions.radius or dimensions.length or 0,
        definition.sensor ~= false and 'sensor' or 'solid')
end

local function destroyHandle(backend, handle)
    if not handle then return end
    if handle.world and handle.proxy then handle.world:destroyBody(handle.proxy) end
    if handle.proxy and type(handle.proxy.destroy) == 'function' then handle.proxy:destroy() end
end

function M.new(world, options)
    assert(world and type(world.addKinematicBody) == 'function' and
        type(world.addDynamicBody) == 'function' and
        type(world.setTransform) == 'function' and type(world.destroyBody) == 'function',
        'rig_physics_box2d_invalid_world')
    options = options or {}
    local backend = {}
    local makeShape = options.shapeFactory or defaultShapeFactory
    local makeGeometry = options.geometryFactory

    function backend.create(definition, state)
        local spec = geometry(definition, state)
        local _, authority, bodyType = motionProfile(definition, state)
        assert((authority == 'pose' and bodyType == 'kinematic') or
            (authority == 'external' and bodyType == 'kinematic') or
            (authority == 'solver' and bodyType == 'dynamic'),
            'rig_physics_box2d_invalid_motion_profile')
        local proxy = makeShape(state, definition.id)
        tagProxy(proxy, definition, state, options.rigId)
        if makeGeometry then
            makeGeometry(proxy, spec, state, definition)
        else
            proxy:create(spec.kind, spec.width, spec.height)
        end
        -- Procedural shape objects install their matching physics geometry in
        -- create (rectangle -> cube, circle -> sphere). Other factories may
        -- expose the collider-specific setter as an optional extension point.
        if type(proxy.setPhysicsColliders) == 'function' then
            proxy:setPhysicsColliders(spec.physics)
        end
        local physicsPosition = state.physicsPosition or state.position or {}
        proxy:setPos(physicsPosition.x or 0, physicsPosition.y or 0, 0)
        proxy:setAngle(0, 0, state.angle or 0)
        if options.onCreate then options.onCreate(proxy, definition, state) end
        local added
        if bodyType == 'dynamic' then
            added = world:addDynamicBody(proxy, options.density or 1,
                options.friction or 0.3, options.restitution or 0, 1, 1,
                definition.sensor ~= false)
        else
            added = world:addKinematicBody(proxy, options.density or 1,
                options.friction or 0.3, options.restitution or 0, 1, 1,
                definition.sensor ~= false)
        end
        if not added then
            if type(proxy.destroy) == 'function' then proxy:destroy() end
            error('rig_physics_box2d_body_creation_failed')
        end
        setProxyTransform(world, proxy, state)
        return {id=definition.id, world=world, proxy=proxy,
            configuration=configurationSignature(definition, spec), authority=authority,
            bodyType=bodyType}
    end

    function backend.update(handle, state, definition)
        local spec = geometry(definition, state)
        local configuration = configurationSignature(definition, spec)
        if handle.configuration ~= configuration then
            destroyHandle(backend, handle)
            return backend.create(definition, state)
        end
        tagProxy(handle.proxy, definition, state, options.rigId)
        local _, authority, bodyType = motionProfile(definition, state)
        if authority == 'pose' then setProxyTransform(world, handle.proxy, state) end
        handle.authority = authority
        handle.bodyType = bodyType
    end

    function backend.destroy(handle)
        destroyHandle(backend, handle)
    end

    return backend
end

function M.getColliderIdentity(body)
    if type(body) ~= 'table' then return nil end
    local identity = body.rigPhysicsCollider
    if type(identity) ~= 'table' or identity.colliderId == nil then return nil end
    return identity
end

return M
