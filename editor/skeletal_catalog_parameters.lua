--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation      |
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

   Global offline approximations for Mixamo Overdrive and Character Arm-Space.
]]--

local M = {}
M.ARM_SPACE_MIN = 0
M.ARM_SPACE_NEUTRAL = 100
M.ARM_SPACE_MAX = 500
M.ARM_SPACE_SCALE = 100

-- Full-range local deltas averaged from the controlled Agony and 2hand Idle exports.
-- The UI neutral is 100; forearm deltas are excluded because they varied by pose.
local ARM_SPACE_DELTAS = {
    leftshoulder = {x = -0.10018, y = -0.01965, z = 0.00718, w = 0.99475},
    rightshoulder = {x = -0.09463, y = 0.02607, z = -0.01610, w = 0.99478},
    leftarm = {x = -0.45755, y = -0.08556, z = 0.01979, w = 0.88484},
    rightarm = {x = -0.45714, y = 0.08691, z = 0.00226, w = 0.88513},
}

local function clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    return math.max(minimum, math.min(maximum, value))
end

local function normalizedQuaternion(value)
    local length = math.sqrt(value.x * value.x + value.y * value.y +
        value.z * value.z + value.w * value.w)
    if length <= 1e-12 then return nil end
    return {x = value.x / length, y = value.y / length,
        z = value.z / length, w = value.w / length}
end

local function multiplyQuaternion(first, second)
    return {
        x = first.w * second.x + first.x * second.w + first.y * second.z - first.z * second.y,
        y = first.w * second.y - first.x * second.z + first.y * second.w + first.z * second.x,
        z = first.w * second.z + first.x * second.y - first.y * second.x + first.z * second.w,
        w = first.w * second.w - first.x * second.x - first.y * second.y - first.z * second.z,
    }
end

local function quaternionPower(value, exponent)
    local normalized = normalizedQuaternion(value)
    if not normalized then return nil end
    if normalized.w < 0 then
        normalized.x = -normalized.x
        normalized.y = -normalized.y
        normalized.z = -normalized.z
        normalized.w = -normalized.w
    end
    local vectorLength = math.sqrt(normalized.x * normalized.x +
        normalized.y * normalized.y + normalized.z * normalized.z)
    if vectorLength <= 1e-12 or math.abs(exponent) <= 1e-12 then
        return {x = 0, y = 0, z = 0, w = 1}
    end
    local halfAngle = math.atan(vectorLength, normalized.w) * exponent
    local sine = math.sin(halfAngle) / vectorLength
    return normalizedQuaternion({x = normalized.x * sine, y = normalized.y * sine,
        z = normalized.z * sine, w = math.cos(halfAngle)})
end

local function sourceBoneSuffix(name)
    name = tostring(name or ''):lower()
    name = name:gsub('^.*:', ''):gsub('^.*|', ''):gsub('^.*[/]', ''):gsub('^.*\\', '')
    return name
end

local function buildArmSpaceMap(analysis)
    local byTargetBoneId = {}
    for _, item in pairs(analysis and analysis.mapping or {}) do
        local sourceName = sourceBoneSuffix(item.source and item.source.name)
        local delta = ARM_SPACE_DELTAS[sourceName]
        local targetId = item.target and item.target.boneId
        if delta and targetId ~= nil then byTargetBoneId[targetId] = delta end
    end
    return byTargetBoneId
end

local function hasRotation(channelMask)
    channelMask = math.floor(tonumber(channelMask) or 0)
    return math.floor(channelMask / 2) % 2 == 1
end

function M.apply(basePayload, analysis, baseDuration, overdriveValue, armSpaceValue)
    if type(basePayload) ~= 'table' or #basePayload == 0 or
            type(analysis) ~= 'table' or type(analysis.mapping) ~= 'table' or
            type(baseDuration) ~= 'number' or baseDuration <= 0 then
        return nil, nil, nil, 'invalid_parameters'
    end

    local overdrive = clamp(overdriveValue, 0, 100)
    local armSpace = clamp(armSpaceValue, M.ARM_SPACE_MIN, M.ARM_SPACE_MAX)
    local speedMultiplier = 2 ^ ((overdrive - 50) / 50)
    if overdrive == 50 and armSpace == M.ARM_SPACE_NEUTRAL then
        return basePayload, baseDuration, {
            speedMultiplier = 1,
            armSpaceAppliedBoneCount = 0,
        }, nil
    end
    local timeScale = 1 / speedMultiplier
    local armSpaceExponent = (armSpace - M.ARM_SPACE_NEUTRAL) / M.ARM_SPACE_SCALE
    local armSpaceByTargetId = armSpace ~= M.ARM_SPACE_NEUTRAL and
        buildArmSpaceMap(analysis) or {}
    local armSpaceByBoneApplied = {}
    local adjustedPayload = {}

    for _, sourceRow in ipairs(basePayload) do
        if type(sourceRow) ~= 'table' then return nil, nil, nil, 'invalid_payload_row' end
        local row = {}
        for key, value in pairs(sourceRow) do row[key] = value end
        row[3] = (tonumber(row[3]) or 0) * timeScale

        local delta = armSpaceByTargetId[row[1]]
        if delta and hasRotation(row[2]) then
            local offset = quaternionPower(delta, armSpaceExponent)
            local current = normalizedQuaternion({x = tonumber(row[7]) or 0,
                y = tonumber(row[8]) or 0, z = tonumber(row[9]) or 0,
                w = tonumber(row[10]) or 1})
            local adjusted = offset and current and
                normalizedQuaternion(multiplyQuaternion(current, offset)) or nil
            if not adjusted then return nil, nil, nil, 'invalid_arm_rotation' end
            row[7], row[8], row[9], row[10] = adjusted.x, adjusted.y, adjusted.z, adjusted.w
            armSpaceByBoneApplied[row[1]] = true
        end
        adjustedPayload[#adjustedPayload + 1] = row
    end

    local appliedBoneCount = 0
    for _ in pairs(armSpaceByBoneApplied) do appliedBoneCount = appliedBoneCount + 1 end
    return adjustedPayload, baseDuration * timeScale, {
        speedMultiplier = speedMultiplier,
        armSpaceAppliedBoneCount = appliedBoneCount,
    }, nil
end

return M
