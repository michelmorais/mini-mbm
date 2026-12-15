--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to     |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Soft directional guidance for paired mesh morph regions.
]]--

local M = {}
local tVolumes = require 'mesh_morph_transition_volumes'

M.MAX_GUIDE_PAIRS = 16

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function normalize(vector)
    if type(vector) ~= 'table' then return nil end
    local x,y,z=tonumber(vector.x),tonumber(vector.y),tonumber(vector.z)
    if not x or not y or not z then return nil end
    local length=math.sqrt(x*x+y*y+z*z)
    if length<=1e-8 then return nil end
    return {x=x/length,y=y/length,z=z/length}
end

local function newSide(bounds,direction)
    return {
        box=tVolumes.newBox(bounds),
        enabled=false,
        direction=direction,
        useDesiredDisplacement=false,
        desiredDistance=0,
        strength=1,
        falloff=0.2
    }
end

function M.newPair(sourceBounds,destinationBounds,name)
    return {
        name=name or 'Guide 1',
        source=newSide(sourceBounds,{x=1,y=0,z=0}),
        destination=newSide(destinationBounds,{x=-1,y=0,z=0})
    }
end

function M.copyPairs(pairs)
    local result={}
    for index,pair in ipairs(pairs or {}) do
        local function copySide(side)
            return {
                box={
                    center={x=side.box.center.x,y=side.box.center.y,z=side.box.center.z},
                    size={x=side.box.size.x,y=side.box.size.y,z=side.box.size.z},
                    rotation={x=side.box.rotation.x,y=side.box.rotation.y,z=side.box.rotation.z}
                },
                enabled=side.enabled,
                direction={x=side.direction.x,y=side.direction.y,z=side.direction.z},
                useDesiredDisplacement=side.useDesiredDisplacement,
                desiredDistance=side.desiredDistance,
                strength=side.strength,
                falloff=side.falloff
            }
        end
        result[index]={name=pair.name,source=copySide(pair.source),
            destination=copySide(pair.destination)}
    end
    return result
end

function M.findPairIndex(pairs,sideName,point)
    local bestIndex,bestVolume
    for index,pair in ipairs(pairs or {}) do
        local guide=pair[sideName]
        if guide and guide.enabled and tVolumes.contains(guide.box,point) then
            local volume=tVolumes.volume(guide.box)
            if not bestVolume or volume<bestVolume then
                bestIndex,bestVolume=index,volume
            end
        end
    end
    return bestIndex
end

function M.hasEnabled(pairs,sideName)
    for _,pair in ipairs(pairs or {}) do
        local guide=pair[sideName]
        if guide and guide.enabled then return true end
    end
    return false
end

function M.offset(pairs,sideName,point,naturalDistance)
    local index=M.findPairIndex(pairs,sideName,point)
    if not index then return nil end
    local guide=pairs[index][sideName]
    local direction=normalize(guide.direction)
    if not direction then return nil end
    local strength=clamp(tonumber(guide.strength) or 0,0,1)
    local edgeWeight=tVolumes.edgeWeight(guide.box,point,guide.falloff)
    local distance=guide.useDesiredDisplacement and
        math.max(0,tonumber(guide.desiredDistance) or 0) or math.max(0,naturalDistance or 0)
    local amount=distance*strength*edgeWeight
    if amount<=1e-8 then return nil end
    return {x=direction.x*amount,y=direction.y*amount,z=direction.z*amount,
        pairIndex=index}
end

local function arrowLength(guide)
    if not guide or not guide.box then return nil end
    local box=guide.box
    local extent=math.max(box.size.x,box.size.y,box.size.z)
    if guide.useDesiredDisplacement then
        return math.max(0,tonumber(guide.desiredDistance) or 0)
    end
    return math.max(extent*0.65,0.05)
end

function M.arrowTip(guide)
    if not guide or not guide.box then return nil end
    local direction=normalize(guide.direction)
    if not direction then return nil end
    local box=guide.box
    local length=arrowLength(guide)
    if not length then return nil end
    local center=box.center
    return {x=center.x+direction.x*length,y=center.y+direction.y*length,
        z=center.z+direction.z*length},length
end

function M.arrowSegments(guide)
    local tip,length=M.arrowTip(guide)
    if not tip or length<=1e-6 then return nil end
    local direction=normalize(guide.direction)
    local box=guide.box
    local headLength=length*0.2
    local reference=math.abs(direction.y)<0.85 and {x=0,y=1,z=0} or {x=1,y=0,z=0}
    local side=normalize({
        x=direction.y*reference.z-direction.z*reference.y,
        y=direction.z*reference.x-direction.x*reference.z,
        z=direction.x*reference.y-direction.y*reference.x
    }) or {x=1,y=0,z=0}
    local center=box.center
    local base={x=tip.x-direction.x*headLength,y=tip.y-direction.y*headLength,
        z=tip.z-direction.z*headLength}
    local wing=headLength*0.55
    return {
        {center.x,center.y,center.z,tip.x,tip.y,tip.z},
        {tip.x,tip.y,tip.z,base.x+side.x*wing,base.y+side.y*wing,base.z+side.z*wing},
        {tip.x,tip.y,tip.z,base.x-side.x*wing,base.y-side.y*wing,base.z-side.z*wing}
    }
end

function M.arrowHandleSegments(guide)
    local tip=M.arrowTip(guide)
    if not tip then return nil end
    local box=guide.box
    local radius=math.max(math.max(box.size.x,box.size.y,box.size.z)*0.025,0.04)
    return {
        {tip.x-radius,tip.y,tip.z,tip.x+radius,tip.y,tip.z},
        {tip.x,tip.y-radius,tip.z,tip.x,tip.y+radius,tip.z},
        {tip.x,tip.y,tip.z-radius,tip.x,tip.y,tip.z+radius}
    }
end

return M
