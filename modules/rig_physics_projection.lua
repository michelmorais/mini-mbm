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

   This module validates the explicit direct-XY contract. The same rig can remain valid for
   Bullet3D; this validation only covers the subset materialized by the Box2D adapter.
]]--

local M = {}

M.VERSION = 1
M.ANGLE_TOLERANCE = 0.0001

local function absolute(value)
    return math.abs(tonumber(value) or 0)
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
            if shape ~= 'cube' and shape ~= 'sphere' and shape ~= 'capsule' and shape ~= 'cylinder' and
                shape ~= 'triangle' then
                issues[#issues + 1] = issue(collider, 'unsupported_shape')
            end

            local rotation = collider.rotation or {}
            if absolute(rotation.x) > M.ANGLE_TOLERANCE or absolute(rotation.y) > M.ANGLE_TOLERANCE then
                issues[#issues + 1] = issue(collider, 'non_planar_rotation')
            end

            -- Box2D Rig 2.5D has an explicit direct-XY contract. The runtime resolves
            -- animated 3D endpoints first and then discards Z, so absolute depth,
            -- depth differences, tailOffset.z and dimensions.z are valid 3D data.
        end
    end

    return #issues == 0, issues, mode
end

return M
