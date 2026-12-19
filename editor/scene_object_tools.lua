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
| the Software.                                                                                                        |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Ray picking and translation helpers for Scene Editor 3D.

]]--

return function(world)
local M = {}
local is2d = world == '2dw'
local planeInfo = {
    xy = {normal = {x=0,y=0,z=1}},
    xz = {normal = {x=0,y=1,z=0}},
    yz = {normal = {x=1,y=0,z=0}},
}

local function normalizedPlane(plane)
    return planeInfo[plane] and plane or 'xy'
end

function M.normalizePlane(plane)
    if is2d then return 'xy' end
    return normalizedPlane(plane)
end

function M.offPlaneAxis(plane)
    if is2d then return nil end
    plane = M.normalizePlane(plane)
    if plane == 'xz' then return 'y' end
    if plane == 'yz' then return 'x' end
    return 'z'
end

function M.defaultPlaneForType(objectType)
    if is2d then return 'xy' end
    -- Keep the old editor defaults for files created before plane selection existed.
    if objectType == 'triangle' or objectType == 'line' then return 'xz' end
    return 'xy'
end

function M.planeNormal(plane)
    local info = planeInfo[M.normalizePlane(plane)]
    return info.normal.x, info.normal.y, info.normal.z
end

function M.planeCoordinates(x, y, z, plane)
    plane = M.normalizePlane(plane)
    if plane == 'xz' then return x, z end
    if plane == 'yz' then return y, z end
    return x, y
end

function M.planePoint(centerX, centerY, centerZ, plane, u, v)
    plane = M.normalizePlane(plane)
    if plane == 'xz' then return centerX + u, centerY, centerZ + v end
    if plane == 'yz' then return centerX, centerY + u, centerZ + v end
    return centerX + u, centerY + v, centerZ
end

function M.clampPolygonSides(sides)
    sides = math.floor(tonumber(sides) or 6)
    return math.max(3, math.min(100, sides))
end

function M.normalizePolygonBase(base)
    return base == 'square' and 'square' or 'circle'
end

-- Generates an authoring polygon on the selected plane. Circle mode places vertices on a
-- circumcircle; square mode projects the same angular samples onto a square boundary, so the
-- four-sided case is an axis-aligned square and higher side counts remain square-derived.
function M.makePolygonPoints(centerX, centerY, centerZ, plane, sides, base, radius)
    sides = M.clampPolygonSides(sides)
    base = M.normalizePolygonBase(base)
    radius = math.max(0.001, tonumber(radius) or 50)
    local points = {}
    local phase = base == 'square' and math.pi * 0.25 or math.pi * 0.5
    for i = 0, sides - 1 do
        local angle = phase + (math.pi * 2 * i) / sides
        local scale = 1
        if base == 'square' then
            scale = 1 / math.max(math.abs(math.cos(angle)), math.abs(math.sin(angle)))
        end
        local u = math.cos(angle) * radius * scale
        local v = math.sin(angle) * radius * scale
        local x, y, z = M.planePoint(centerX, centerY, centerZ, plane, u, v)
        points[#points + 1] = {x=x, y=y, z=z}
    end
    return points
end

local function raySphereDistance(ox,oy,oz,dx,dy,dz,cx,cy,cz,radius)
    local lx,ly,lz=cx-ox,cy-oy,cz-oz
    local projected=lx*dx+ly*dy+lz*dz
    if projected<0 then return nil end
    local perpendicular=lx*lx+ly*ly+lz*lz-projected*projected
    local radiusSquared=radius*radius
    if perpendicular>radiusSquared then return nil end
    return projected-math.sqrt(math.max(0,radiusSquared-perpendicular))
end

local function raySegmentDistance(ox,oy,oz,dx,dy,dz,a,b,radius)
    local vx,vy,vz=b.x-a.x,b.y-a.y,b.z-a.z
    local lengthSquared=vx*vx+vy*vy+vz*vz
    if lengthSquared<1e-12 then
        return raySphereDistance(ox,oy,oz,dx,dy,dz,a.x,a.y,a.z,radius)
    end
    local wx,wy,wz=ox-a.x,oy-a.y,oz-a.z
    local uv=dx*vx+dy*vy+dz*vz
    local uw=dx*wx+dy*wy+dz*wz
    local vw=vx*wx+vy*wy+vz*wz
    local denominator=lengthSquared-uv*uv
    local segmentT
    if math.abs(denominator)<1e-12 then segmentT=-vw/lengthSquared
    else segmentT=(vw-uv*uw)/denominator end
    segmentT=math.max(0,math.min(1,segmentT))
    local px,py,pz=a.x+vx*segmentT,a.y+vy*segmentT,a.z+vz*segmentT
    local rayT=(px-ox)*dx+(py-oy)*dy+(pz-oz)*dz
    if rayT<0 then return nil end
    local qx,qy,qz=ox+dx*rayT,oy+dy*rayT,oz+dz*rayT
    local ex,ey,ez=px-qx,py-qy,pz-qz
    if ex*ex+ey*ey+ez*ez>radius*radius then return nil end
    return rayT
end


M.raySphereDistance = raySphereDistance
M.raySegmentDistance = raySegmentDistance
M.axes = {x={x=1,y=0,z=0,color={1,0.15,0.15,1}},
    y={x=0,y=1,z=0,color={0.15,1,0.2,1}},
    z={x=0,y=0,z=1,color={0.2,0.45,1,1}}}

function M.pointRadius(options)
    return math.max(0.05, math.min(options.fGridCellWidthX, options.fGridCellDepthZ) * 0.08)
end

local geometryId = 0
function M.nextGeometryId()
    geometryId = geometryId + 1
    return geometryId
end

-- Same closest ray/axis parameter and parallel guard as the skeletal translation gizmo.
function M.axisParameter(sx, sy, origin, axis, pickRay)
    local ox,oy,oz,dx,dy,dz = (pickRay or mbm.getPickRay)(sx,sy)
    local wx,wy,wz = ox-origin.x,oy-origin.y,oz-origin.z
    local parallel = dx*axis.x+dy*axis.y+dz*axis.z
    local denominator = 1-parallel*parallel
    if denominator < 0.05 then return nil end
    return (axis.x*wx+axis.y*wy+axis.z*wz-parallel*(dx*wx+dy*wy+dz*wz))/denominator
end

function M.planeHit(sx, sy, origin, normal, pickRay)
    local ox,oy,oz,dx,dy,dz = (pickRay or mbm.getPickRay)(sx,sy)
    local denominator = dx*normal.x+dy*normal.y+dz*normal.z
    if math.abs(denominator) < 1e-6 then return nil end
    local t = ((origin.x-ox)*normal.x+(origin.y-oy)*normal.y+(origin.z-oz)*normal.z)/denominator
    if t < 0 then return nil end
    return ox+dx*t, oy+dy*t, oz+dz*t
end

-- Double-sided Moller-Trumbore intersection for the actual marker surface.
function M.rayTriangleDistance(ox,oy,oz,dx,dy,dz,a,b,c)
    local ex,ey,ez = b.x-a.x,b.y-a.y,b.z-a.z
    local fx,fy,fz = c.x-a.x,c.y-a.y,c.z-a.z
    local px,py,pz = dy*fz-dz*fy,dz*fx-dx*fz,dx*fy-dy*fx
    local det = ex*px+ey*py+ez*pz
    if math.abs(det) < 1e-9 then return nil end
    local tx,ty,tz = ox-a.x,oy-a.y,oz-a.z
    local u = (tx*px+ty*py+tz*pz)/det
    if u < 0 or u > 1 then return nil end
    local qx,qy,qz = ty*ez-tz*ey,tz*ex-tx*ez,tx*ey-ty*ex
    local v = (dx*qx+dy*qy+dz*qz)/det
    if v < 0 or u+v > 1 then return nil end
    local distance = (fx*qx+fy*qy+fz*qz)/det
    if distance >= 0 then return distance end
end

function M.rayPolygonDistance(ox,oy,oz,dx,dy,dz,points)
    if not points or #points < 3 then return nil end
    local best
    for i = 2, #points - 1 do
        local distance = M.rayTriangleDistance(ox,oy,oz,dx,dy,dz,points[1],points[i],points[i+1])
        if distance and (not best or distance < best) then best = distance end
    end
    return best
end

-- Slab intersection, including parallel rays and a camera inside the box.
local function boxSlab(origin, direction, center, size, near, far)
    local low, high = center-size*0.5, center+size*0.5
    if math.abs(direction) < 1e-9 then
        if origin < low or origin > high then return nil end
        return near, far
    end
    local a, b = (low-origin)/direction, (high-origin)/direction
    if a > b then a,b = b,a end
    near,far = math.max(near,a),math.min(far,b)
    if near > far then return nil end
    return near,far
end

function M.rayBoxDistance(ox,oy,oz,dx,dy,dz,object)
    local near,far = boxSlab(ox,dx,object.x,object.width or 100,0,math.huge)
    if not near then return nil end
    near,far = boxSlab(oy,dy,object.y,object.height or 100,near,far)
    if not near then return nil end
    near,far = boxSlab(oz,dz,object.z,object.depth or 100,near,far)
    return near
end

-- Store effective authoring defaults, so the renderer, Save and Export agree even
-- when a property panel was never opened or its displayed default was never edited.
function M.ensureObjectGeometry(object)
    object.x,object.y,object.z = object.x or 0,object.y or 0,object.z or 0
    object.plane = M.normalizePlane(object.plane or M.defaultPlaneForType(object.type))
    if object.blockedAxis ~= M.offPlaneAxis(object.plane) then object.blockedAxis = nil end
    if object.type == 'rectangle' or object.type == 'cube' then
        object.width = object.width or 100
        object.height = object.height or 100
        if object.type == 'cube' then object.depth = object.depth or 100 end
    elseif object.type == 'circle' then
        object.ray = object.ray or 50
    elseif object.type == 'triangle' then
        if not object.points or #object.points ~= 3 then
            local x1, y1, z1 = M.planePoint(object.x, object.y, object.z, object.plane, -50, -50)
            local x2, y2, z2 = M.planePoint(object.x, object.y, object.z, object.plane,  50, -50)
            local x3, y3, z3 = M.planePoint(object.x, object.y, object.z, object.plane,   0,  50)
            object.points = {
                {x=x1,y=y1,z=z1}, {x=x2,y=y2,z=z2}, {x=x3,y=y3,z=z3},
            }
        end
    elseif object.type == 'polygon' then
        object.sides = M.clampPolygonSides(object.sides)
        object.polygonBase = M.normalizePolygonBase(object.polygonBase)
        object.radius = math.max(0.001, tonumber(object.radius) or 50)
        if not object.points or #object.points ~= object.sides then
            object.points = M.makePolygonPoints(object.x, object.y, object.z, object.plane,
                object.sides, object.polygonBase, object.radius)
        end
    elseif object.type == 'line' then
        object.points = object.points or {}
    end
end

function M.translate(object, x, y, z)
    local dx,dy,dz = x-object.x,y-object.y,z-object.z
    if dx == 0 and dy == 0 and dz == 0 then return false end
    if (object.type == 'line' or object.type == 'triangle' or object.type == 'polygon') and object.points then
        for _,p in ipairs(object.points) do p.x,p.y,p.z = p.x+dx,p.y+dy,p.z+dz end
    end
    object.x,object.y,object.z = x,y,z
    return true
end

return M
end
