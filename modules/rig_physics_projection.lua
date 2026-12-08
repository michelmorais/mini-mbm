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
|-------------------------------------------------------------------------------------------------------------------------|

   Compatibility rules for projecting PHYSICS_RIG definitions into the direct XY Box2D view.

   This module deliberately rejects ambiguous 3D conversions. The same rig can remain valid for
   Bullet3D; rejection here only means that this Box2D projection is not authoritative for it.
]]--

local M = {}

M.VERSION = 1
M.ANGLE_TOLERANCE = 0.0001
M.DIMENSION_RELATIVE_TOLERANCE = 0.01
M.DEPTH_TOLERANCE = 0.0001

local function absolute(value)
    return math.abs(tonumber(value) or 0)
end

local function approximatelyEqual(left, right, relativeTolerance)
    left, right = absolute(left), absolute(right)
    local scale = math.max(left, right, 1)
    return absolute(left - right) <= scale * relativeTolerance
end

local function classifyY(angle, tolerance)
    angle = tonumber(angle) or 0
    tolerance = tolerance or M.ANGLE_TOLERANCE
    local halfPi = math.pi * 0.5
    local pi = math.pi
    if angle > pi then angle = angle - pi * 2 end
    if angle < -pi then angle = angle + pi * 2 end
    if absolute(angle) <= tolerance then return 'front' end
    if absolute(absolute(angle) - halfPi) <= tolerance then return 'side' end
    if absolute(absolute(angle) - pi) <= tolerance then return 'back' end
    return nil
end

local function targetHasDepth(target, boneDepths)
    if type(target) ~= 'table' then return false end
    local tailOffset = target.tailOffset or {}
    if absolute(tailOffset.z) > M.DEPTH_TOLERANCE then return true end
    if type(boneDepths) == 'table' and target.id ~= nil then
        local depth = boneDepths[tostring(target.id)]
        if depth ~= nil and absolute(depth) > M.DEPTH_TOLERANCE then return true end
    end
    return false
end

local function targetPoseHasDepth(target, boneDepths)
    if type(target) ~= 'table' then return false end
    if type(boneDepths) == 'table' and target.id ~= nil then
        local depth = boneDepths[tostring(target.id)]
        if depth ~= nil and absolute(depth) > M.DEPTH_TOLERANCE then return true end
    end
    return false
end

local function issue(collider, code)
    return {colliderId=tostring(collider.id), code=code}
end

function M.validate(rig, options)
    assert(type(rig) == 'table' and type(rig.colliders) == 'table',
        'rig_physics_projection_invalid_rig')
    options = options or {}
    local mode = classifyY(options.angleY, options.angleTolerance)
    local issues = {}
    if not mode then
        issues[#issues + 1] = {colliderId='mesh', code='unsupported_y_rotation'}
        return false, issues, nil
    end

    for _, collider in ipairs(rig.colliders) do
        if collider.enabled ~= false then
            local shape = collider.shape
            if shape ~= 'cube' and shape ~= 'sphere' and shape ~= 'capsule' and shape ~= 'cylinder' then
                issues[#issues + 1] = issue(collider, 'unsupported_shape')
            end

            local rotation = collider.rotation or {}
            if absolute(rotation.x) > M.ANGLE_TOLERANCE or absolute(rotation.y) > M.ANGLE_TOLERANCE then
                issues[#issues + 1] = issue(collider, 'non_planar_rotation')
            end

            if shape == 'cube' then
                local dimensions = collider.dimensions or {}
                if not approximatelyEqual(dimensions.x, dimensions.z,
                    M.DIMENSION_RELATIVE_TOLERANCE) then
                    issues[#issues + 1] = issue(collider, 'cube_width_depth_mismatch')
                end
            end
            local targetDepth = false
            if collider.targetEnd ~= nil then
                -- Two-endpoint colliders resolve each endpoint from the bone head.
                -- Persisted tailOffset metadata is not part of that runtime path.
                targetDepth = targetPoseHasDepth(collider.target, options.boneDepths) or
                    targetPoseHasDepth(collider.targetEnd, options.boneDepths)
            else
                -- A single bone target may use tailOffset to derive its finish point.
                targetDepth = targetHasDepth(collider.target, options.boneDepths)
            end
            if absolute((collider.offset or {}).z) > M.DEPTH_TOLERANCE or targetDepth then
                issues[#issues + 1] = issue(collider, 'depth_dependent_target')
            end
        end
    end

    return #issues == 0, issues, mode
end

return M
