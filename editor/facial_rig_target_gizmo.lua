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
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR         |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.        |
|-------------------------------------------------------------------------------------------------------------------------|

   Facial rig target pivot metadata and its face-origin default.
]]--

local M={}
for key,value in pairs(require 'morph_target_gizmo_math') do M[key]=value end

local function finite(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

local function copyPoint(point)
    return {x=point.x,y=point.y,z=point.z}
end

function M.normalizePivots(pivots)
    local result={}
    if type(pivots)~='table' then return result end
    for id,point in pairs(pivots) do
        if type(id)=='string' and id~='' and type(point)=='table' and
                finite(point.x) and finite(point.y) and finite(point.z) then
            result[id]=copyPoint(point)
        end
    end
    return result
end

function M.remapPivots(pivots,idMap)
    idMap=idMap or {}
    local result={}
    for id,point in pairs(pivots or {}) do
        result[idMap[id] or id]=copyPoint(point)
    end
    return result
end

function M.defaultPivot(project,bounds)
    local face=project and project.faceOrigin
    if face and face.placed and face.position and
            finite(face.position.x) and finite(face.position.y) and finite(face.position.z) then
        return copyPoint(face.position)
    end
    if not bounds then return {x=0,y=0,z=0} end
    return {x=((bounds.minX or 0)+(bounds.maxX or 0))*0.5,
        y=((bounds.minY or 0)+(bounds.maxY or 0))*0.5,
        z=((bounds.minZ or 0)+(bounds.maxZ or 0))*0.5}
end

function M.pivot(project,id,bounds)
    local point=project and project.morphTargetPivots and project.morphTargetPivots[id]
    if point and finite(point.x) and finite(point.y) and finite(point.z) then return copyPoint(point) end
    return M.defaultPivot(project,bounds)
end

function M.setPivot(project,id,point)
    if not project or type(id)~='string' or id=='' or not point or
            not finite(point.x) or not finite(point.y) or not finite(point.z) then return false end
    project.morphTargetPivots=project.morphTargetPivots or {}
    project.morphTargetPivots[id]=copyPoint(point)
    return true
end

return M
