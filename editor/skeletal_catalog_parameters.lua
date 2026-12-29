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

   Global offline approximations for Mixamo controls and skeletal joint corrections.
]]--

local M = {}
M.CONTROL_MIN = 0
M.CONTROL_MAX = 500
M.CONTROL_SCALE = 100
M.ARM_SPACE_NEUTRAL = 100
M.JOINT_NEUTRAL = 250

-- Full-range local deltas averaged from the controlled Agony and 2hand Idle exports.
-- The UI neutral is 100; forearm deltas are excluded because they varied by pose.
local ARM_SPACE_DELTAS = {
    leftshoulder = {x = -0.10018, y = -0.01965, z = 0.00718, w = 0.99475},
    rightshoulder = {x = -0.09463, y = 0.02607, z = -0.01610, w = 0.99478},
    leftarm = {x = -0.45755, y = -0.08556, z = 0.01979, w = 0.88484},
    rightarm = {x = -0.45714, y = 0.08691, z = 0.00226, w = 0.88513},
}

-- Local joint deltas sampled from the 2hand Idle Grip and Stance variants.
-- Grip contributes forearm rotations; Stance contributes upper-leg and lower-leg rotations.
local JOINT_DELTAS = {
    elbow = {
        leftforearm = {x = -0.061133, y = -0.246939, z = 0.146874, w = 0.955883},
        rightforearm = {x = -0.115018, y = 0.464762, z = -0.276425, w = 0.833280},
    },
    hip = {
        leftupleg = {x = -0.264683, y = 0.077711, z = 0.064994, w = 0.958999},
        rightupleg = {x = -0.323219, y = -0.152042, z = -0.050299, w = 0.932675},
    },
    knee = {
        leftleg = {x = 0.179717, y = 0.016709, z = -0.027951, w = 0.983179},
        rightleg = {x = 0.354622, y = 0.054128, z = 0.034968, w = 0.932786},
    },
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

local function buildOffsetMap(analysis, deltas, exponent)
    local byTargetBoneId = {}
    for _, item in pairs(analysis and analysis.mapping or {}) do
        local sourceName = sourceBoneSuffix(item.source and item.source.name)
        local delta = deltas[sourceName]
        local targetId = item.target and item.target.boneId
        if delta and targetId ~= nil then
            local offset = quaternionPower(delta, exponent)
            if offset then byTargetBoneId[targetId] = offset end
        end
    end
    return byTargetBoneId
end

local function countAppliedBones(applied)
    local count = 0
    for _ in pairs(applied) do count = count + 1 end
    return count
end

local function hasRotation(channelMask)
    channelMask = math.floor(tonumber(channelMask) or 0)
    return math.floor(channelMask / 2) % 2 == 1
end

function M.apply(basePayload, analysis, baseDuration, overdriveValue, armSpaceValue,
        elbowValue, hipValue, kneeValue)
    if type(basePayload) ~= 'table' or #basePayload == 0 or
            type(analysis) ~= 'table' or type(analysis.mapping) ~= 'table' or
            type(baseDuration) ~= 'number' or baseDuration <= 0 then
        return nil, nil, nil, 'invalid_parameters'
    end

    local overdrive = clamp(overdriveValue, 0, 100)
    local armSpace = clamp(tonumber(armSpaceValue) or M.ARM_SPACE_NEUTRAL,
        M.CONTROL_MIN, M.CONTROL_MAX)
    local elbow = clamp(tonumber(elbowValue) or M.JOINT_NEUTRAL,
        M.CONTROL_MIN, M.CONTROL_MAX)
    local hip = clamp(tonumber(hipValue) or M.JOINT_NEUTRAL,
        M.CONTROL_MIN, M.CONTROL_MAX)
    local knee = clamp(tonumber(kneeValue) or M.JOINT_NEUTRAL,
        M.CONTROL_MIN, M.CONTROL_MAX)
    local speedMultiplier = 2 ^ ((overdrive - 50) / 50)
    if overdrive == 50 and armSpace == M.ARM_SPACE_NEUTRAL and
            elbow == M.JOINT_NEUTRAL and hip == M.JOINT_NEUTRAL and
            knee == M.JOINT_NEUTRAL then
        return basePayload, baseDuration, {
            speedMultiplier = 1,
            armSpaceAppliedBoneCount = 0,
            elbowAppliedBoneCount = 0,
            hipAppliedBoneCount = 0,
            kneeAppliedBoneCount = 0,
        }, nil
    end
    local timeScale = 1 / speedMultiplier
    local armSpaceExponent = (armSpace - M.ARM_SPACE_NEUTRAL) / M.CONTROL_SCALE
    local elbowExponent = (elbow - M.JOINT_NEUTRAL) / M.CONTROL_SCALE
    local hipExponent = (hip - M.JOINT_NEUTRAL) / M.CONTROL_SCALE
    local kneeExponent = (knee - M.JOINT_NEUTRAL) / M.CONTROL_SCALE
    local armSpaceByTargetId = armSpace ~= M.ARM_SPACE_NEUTRAL and
        buildOffsetMap(analysis, ARM_SPACE_DELTAS, armSpaceExponent) or {}
    local elbowByTargetId = elbow ~= M.JOINT_NEUTRAL and
        buildOffsetMap(analysis, JOINT_DELTAS.elbow, elbowExponent) or {}
    local hipByTargetId = hip ~= M.JOINT_NEUTRAL and
        buildOffsetMap(analysis, JOINT_DELTAS.hip, hipExponent) or {}
    local kneeByTargetId = knee ~= M.JOINT_NEUTRAL and
        buildOffsetMap(analysis, JOINT_DELTAS.knee, kneeExponent) or {}
    local appliedBones = {armSpace = {}, elbow = {}, hip = {}, knee = {}}
    local adjustedPayload = {}

    for _, sourceRow in ipairs(basePayload) do
        if type(sourceRow) ~= 'table' then return nil, nil, nil, 'invalid_payload_row' end
        local row = {}
        for key, value in pairs(sourceRow) do row[key] = value end
        row[3] = (tonumber(row[3]) or 0) * timeScale

        local offset = armSpaceByTargetId[row[1]]
        local appliedGroup = 'armSpace'
        if not offset then
            offset = elbowByTargetId[row[1]]
            appliedGroup = 'elbow'
        end
        if not offset then
            offset = hipByTargetId[row[1]]
            appliedGroup = 'hip'
        end
        if not offset then
            offset = kneeByTargetId[row[1]]
            appliedGroup = 'knee'
        end
        if offset and hasRotation(row[2]) then
            local current = normalizedQuaternion({x = tonumber(row[7]) or 0,
                y = tonumber(row[8]) or 0, z = tonumber(row[9]) or 0,
                w = tonumber(row[10]) or 1})
            local adjusted = current and
                normalizedQuaternion(multiplyQuaternion(current, offset)) or nil
            if not adjusted then return nil, nil, nil, 'invalid_arm_rotation' end
            row[7], row[8], row[9], row[10] = adjusted.x, adjusted.y, adjusted.z, adjusted.w
            appliedBones[appliedGroup][row[1]] = true
        end
        adjustedPayload[#adjustedPayload + 1] = row
    end
    return adjustedPayload, baseDuration * timeScale, {
        speedMultiplier = speedMultiplier,
        armSpaceAppliedBoneCount = countAppliedBones(appliedBones.armSpace),
        elbowAppliedBoneCount = countAppliedBones(appliedBones.elbow),
        hipAppliedBoneCount = countAppliedBones(appliedBones.hip),
        kneeAppliedBoneCount = countAppliedBones(appliedBones.knee),
    }, nil
end

return M
