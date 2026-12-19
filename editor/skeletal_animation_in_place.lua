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
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Pure helpers for skeletal animation in-place editing.
]]--

local M = {}

local function finiteNumber(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

local function readVector(value)
    if type(value)~='table' then return nil end
    local x,y,z=tonumber(value.x),tonumber(value.y),tonumber(value.z)
    if not finiteNumber(x) or not finiteNumber(y) or not finiteNumber(z) then return nil end
    return {x=x,y=y,z=z}
end

function M.buildPlan(track,keepY)
    if type(track)~='table' or ((tonumber(track.channelMask) or 0)&1)==0 then
        return nil,'swl_animation_in_place_no_translation'
    end
    if type(track.keys)~='table' or #track.keys==0 then
        return nil,'swl_animation_in_place_invalid'
    end

    local reference=readVector(track.keys[1].translation)
    if not reference then return nil,'swl_animation_in_place_invalid' end
    local plan={}
    for keyIndex,key in ipairs(track.keys) do
        local translation=readVector(key.translation)
        local time=tonumber(key.time)
        if not translation or not finiteNumber(time) then
            return nil,'swl_animation_in_place_invalid'
        end
        local target={x=reference.x,y=keepY and translation.y or reference.y,z=reference.z}
        if math.abs(translation.x-target.x)>1e-7 or
                math.abs(translation.y-target.y)>1e-7 or
                math.abs(translation.z-target.z)>1e-7 then
            local rotation=key.rotation or {}
            local scale=readVector(key.scale)
            local bezier=key.bezier or {}
            local qx,qy,qz,qw=tonumber(rotation.x),tonumber(rotation.y),
                tonumber(rotation.z),tonumber(rotation.w)
            if not finiteNumber(qx) or not finiteNumber(qy) or not finiteNumber(qz) or
                    not finiteNumber(qw) or not scale then
                return nil,'swl_animation_in_place_invalid'
            end
            local x1,y1=tonumber(bezier.x1),tonumber(bezier.y1)
            local x2,y2=tonumber(bezier.x2),tonumber(bezier.y2)
            if not finiteNumber(x1) or not finiteNumber(y1) or
                    not finiteNumber(x2) or not finiteNumber(y2) then
                return nil,'swl_animation_in_place_invalid'
            end
            plan[#plan+1]={keyIndex=keyIndex,time=time,
                translation=target,rotation={x=qx,y=qy,z=qz,w=qw},scale=scale,
                easing=tonumber(key.easing) or 0,
                bezier={x1=x1,y1=y1,x2=x2,y2=y2}}
        end
    end
    return plan
end

return M
