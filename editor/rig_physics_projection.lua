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

   Rig physics 3D-to-2D projection helpers.

   The result is a backend-neutral Box2D-oriented description. It does not create a Box2D body.
]]--

local M = {}

local function project(point, plane)
    if plane == 'xz' then return {x=point.x,y=point.z} end
    if plane == 'zy' then return {x=point.z,y=point.y} end
    return {x=point.x,y=point.y}
end

local function length(x, y)
    return math.sqrt(x*x+y*y)
end

local function scaleValue(value, factor)
    return math.max(math.abs(tonumber(value) or 0)*math.abs(tonumber(factor) or 1),0.001)
end

function M.fromSegment(definition, startPoint, finishPoint)
    if type(definition) ~= 'table' or (definition.projection ~= 'xy' and definition.projection ~= 'xz' and
        definition.projection ~= 'zy') or
            type(startPoint) ~= 'table' or type(finishPoint) ~= 'table' then return nil end
    local plane=definition.projection
    local start=project(startPoint,plane)
    local finish=project(finishPoint,plane)
    local dx,dy=finish.x-start.x,finish.y-start.y
    local segmentLength=length(dx,dy)
    local angle=segmentLength>1e-8 and math.atan(dy,dx) or 0
    local dimensions=definition.dimensions or {}
    local scale=definition.scale or {x=1,y=1,z=1}
    local widthScale=plane == 'zy' and scale.z or scale.x
    local heightScale=plane == 'xz' and scale.z or scale.y
    local radiusScale=math.max(widthScale,heightScale)
    local radius=scaleValue(dimensions.radius or 0.1,radiusScale)
    local axisScale=heightScale
    local axisLength=scaleValue(dimensions.length or 1,axisScale)
    local center=start
    if definition.targetEnd then
        center={x=(start.x+finish.x)*0.5,y=(start.y+finish.y)*0.5}
    end
    local result={plane=plane,center=center,start=start,finish=finish,angle=angle,
        segmentLength=segmentLength,edgeOn=segmentLength<=1e-8,shape=definition.shape}
    if definition.shape == 'sphere' then
        result.kind='circle'
        result.radius=radius
        return result
    end
    if definition.shape == 'cube' then
        result.kind='box'
        local widthDimension=plane == 'zy' and dimensions.z or dimensions.x
        local lengthDimension=plane == 'xz' and dimensions.z or dimensions.y
        result.width=scaleValue(widthDimension or 1,plane == 'zy' and scale.z or scale.x)
        result.length=scaleValue(lengthDimension or 1,plane == 'xz' and scale.z or scale.y)
        return result
    end
    if definition.shape == 'capsule' then
        result.kind='capsule'
        result.radius=radius
        result.length=axisLength
        result.parts={
            {kind='box',center=center,width=radius*2,length=axisLength,angle=angle},
            {kind='circle',center=start,radius=radius},
            {kind='circle',center=finish,radius=radius},
        }
        return result
    end
    result.kind='box'
    result.width=radius*2
    result.length=axisLength
    return result
end

function M.format(result)
    if not result then return nil end
    if result.kind == 'circle' then
        return string.format('circle center=(%.3f, %.3f) radius=%.3f',
            result.center.x,result.center.y,result.radius)
    end
    if result.kind == 'capsule' then
        return string.format('capsule center=(%.3f, %.3f) radius=%.3f length=%.3f angle=%.2f deg',
            result.center.x,result.center.y,result.radius,result.length,
            math.deg(result.angle))
    end
    return string.format('box center=(%.3f, %.3f) size=(%.3f x %.3f) angle=%.2f deg',
        result.center.x,result.center.y,result.width,result.length,math.deg(result.angle))
end

return M
