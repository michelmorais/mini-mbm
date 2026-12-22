--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                               |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Pure correction propagation helpers for the skeletal animation editor.
]]--

local M = {}
local EPSILON = 1e-8
local KEY_TIME_EPSILON = 2e-6

local function normalizedQuaternion(q)
    if type(q) ~= 'table' then return nil end
    local x, y, z, w = tonumber(q.x), tonumber(q.y), tonumber(q.z), tonumber(q.w)
    if not x or not y or not z or not w then return nil end
    local length = math.sqrt(x*x + y*y + z*z + w*w)
    if length <= EPSILON then return nil end
    return {x=x/length, y=y/length, z=z/length, w=w/length}
end

local function multiplyQuaternion(a, b)
    return {x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
        z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
        w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z}
end

local function copyVector(value)
    if type(value) ~= 'table' then return nil end
    local x, y, z = tonumber(value.x), tonumber(value.y), tonumber(value.z)
    if not x or not y or not z then return nil end
    return {x=x, y=y, z=z}
end

local function maskContains(mask, channel)
    return type(mask) == 'number' and (math.floor(mask) & channel) ~= 0
end

function M.buildLaterKeyUpdates(clip, boneIndex, currentTime, before, after, channels)
    if type(clip) ~= 'table' or type(clip.tracks) ~= 'table' or
            type(boneIndex) ~= 'number' or type(currentTime) ~= 'number' or
            type(before) ~= 'table' or type(after) ~= 'table' or type(channels) ~= 'table' then
        return {}
    end

    local beforeTranslation = copyVector(before.translation)
    local afterTranslation = copyVector(after.translation)
    local beforeRotation = normalizedQuaternion(before.rotation)
    local afterRotation = normalizedQuaternion(after.rotation)
    local beforeScale = copyVector(before.scale)
    local afterScale = copyVector(after.scale)
    if not beforeTranslation or not afterTranslation or not beforeRotation or
            not afterRotation or not beforeScale or not afterScale then
        return {}
    end

    local translationDelta
    if channels.translation then
        local delta = {x=afterTranslation.x-beforeTranslation.x,
            y=afterTranslation.y-beforeTranslation.y,z=afterTranslation.z-beforeTranslation.z}
        if math.abs(delta.x)>EPSILON or math.abs(delta.y)>EPSILON or math.abs(delta.z)>EPSILON then
            translationDelta = delta
        end
    end

    local rotationDelta
    if channels.rotation then
        rotationDelta = normalizedQuaternion(multiplyQuaternion(
            {x=-beforeRotation.x,y=-beforeRotation.y,z=-beforeRotation.z,w=beforeRotation.w},
            afterRotation))
        if rotationDelta and rotationDelta.w < 0 then
            rotationDelta={x=-rotationDelta.x,y=-rotationDelta.y,z=-rotationDelta.z,
                w=-rotationDelta.w}
        end
        if rotationDelta and math.sqrt(rotationDelta.x*rotationDelta.x+
                rotationDelta.y*rotationDelta.y+rotationDelta.z*rotationDelta.z)<=EPSILON then
            rotationDelta=nil
        end
    end

    local scaleRatio, scaleDelta
    if channels.scale then
        scaleRatio={x=1,y=1,z=1}
        scaleDelta={x=0,y=0,z=0}
        local hasScaleCorrection=false
        for _,axis in ipairs({'x','y','z'}) do
            local original=beforeScale[axis]
            local edited=afterScale[axis]
            if math.abs(original)>EPSILON then
                scaleRatio[axis]=edited/original
                if math.abs(scaleRatio[axis]-1)>EPSILON then hasScaleCorrection=true end
            else
                scaleDelta[axis]=edited-original
                if math.abs(scaleDelta[axis])>EPSILON then hasScaleCorrection=true end
            end
        end
        if not hasScaleCorrection then scaleRatio,scaleDelta=nil,nil end
    end

    if not translationDelta and not rotationDelta and not scaleRatio then return {} end

    local updates={}
    for trackIndex,track in ipairs(clip.tracks) do
        if track.boneIndex==boneIndex then
            local hasTranslation=translationDelta and maskContains(track.channelMask,1)
            local hasRotation=rotationDelta and maskContains(track.channelMask,2)
            local hasScale=scaleRatio and maskContains(track.channelMask,4)
            if hasTranslation or hasRotation or hasScale then
                for keyIndex,key in ipairs(track.keys or {}) do
                    if type(key.time)=='number' and key.time>currentTime+KEY_TIME_EPSILON then
                        local translation=copyVector(key.translation)
                        local rotation=normalizedQuaternion(key.rotation)
                        local scale=copyVector(key.scale)
                        if translation and rotation and scale then
                            if hasTranslation then
                                translation.x=translation.x+translationDelta.x
                                translation.y=translation.y+translationDelta.y
                                translation.z=translation.z+translationDelta.z
                            end
                            if hasRotation then
                                rotation=normalizedQuaternion(multiplyQuaternion(rotation,rotationDelta))
                            end
                            if hasScale then
                                for _,axis in ipairs({'x','y','z'}) do
                                    scale[axis]=scale[axis]*scaleRatio[axis]+scaleDelta[axis]
                                end
                            end
                            if rotation then
                                local bezier=key.bezier or {}
                                updates[#updates+1]={trackIndex=trackIndex,keyIndex=keyIndex,
                                    time=key.time,translation=translation,rotation=rotation,scale=scale,
                                    easing=key.easing or 0,bezierX1=bezier.x1 or 0,
                                    bezierY1=bezier.y1 or 0,bezierX2=bezier.x2 or 1,
                                    bezierY2=bezier.y2 or 1}
                            end
                        end
                    end
                end
            end
        end
    end
    return updates
end

return M
