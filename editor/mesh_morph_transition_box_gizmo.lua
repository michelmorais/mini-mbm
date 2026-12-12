--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

   Viewport move, rotation, and size gizmo for paired morph volume boxes.
]]--

local M = {}

local AXES = {
    {name='x',x=1,y=0,z=0,px=0,py=1,pz=0,color={1,0.15,0.15,1}},
    {name='y',x=0,y=1,z=0,px=0,py=0,pz=1,color={0.15,1,0.2,1}},
    {name='z',x=0,y=0,z=1,px=1,py=0,pz=0,color={0.2,0.45,1,1}},
}

local RINGS = {
    {name='x',nx=1,ny=0,nz=0,ux=0,uy=1,uz=0,vx=0,vy=0,vz=1,color={1,0.15,0.15,1}},
    {name='y',nx=0,ny=1,nz=0,ux=0,uy=0,uz=1,vx=1,vy=0,vz=0,color={0.15,1,0.2,1}},
    {name='z',nx=0,ny=0,nz=1,ux=1,uy=0,uz=0,vx=0,vy=1,vz=0,color={0.2,0.45,1,1}},
}

local function destroyObject(object)
    if object then pcall(function() object:destroy() end) end
end

local function copyVector(value)
    return {x=value.x,y=value.y,z=value.z}
end

local function closeEnough(a,b)
    return math.abs(a-b)<1e-8
end

local function normalize(x,y,z)
    local length=math.sqrt(x*x+y*y+z*z)
    if length<=1e-8 then return nil end
    return {x=x/length,y=y/length,z=z/length}
end

local function dot(a,b)
    return a.x*b.x+a.y*b.y+a.z*b.z
end

local function ray(sx,sy)
    local ok,ox,oy,oz,dx,dy,dz=pcall(mbm.getPickRay,sx,sy)
    if not ok or not ox or not dx then return nil end
    return {x=ox,y=oy,z=oz},{x=dx,y=dy,z=dz}
end

local function rayAxisParameter(sx,sy,origin,axis)
    local rayOrigin,direction=ray(sx,sy)
    if not rayOrigin then return nil end
    local wx,wy,wz=rayOrigin.x-origin.x,rayOrigin.y-origin.y,rayOrigin.z-origin.z
    local alongRay=direction.x*axis.x+direction.y*axis.y+direction.z*axis.z
    local denominator=1-alongRay*alongRay
    if math.abs(denominator)<0.05 then return nil end
    local alongOffset=direction.x*wx+direction.y*wy+direction.z*wz
    return ((axis.x*wx+axis.y*wy+axis.z*wz)-alongRay*alongOffset)/denominator
end

local function raySegmentDistance(sx,sy,first,last,radius)
    local rayOrigin,direction=ray(sx,sy)
    if not rayOrigin then return nil end
    local sxAxis,syAxis,szAxis=last.x-first.x,last.y-first.y,last.z-first.z
    local lengthSquared=sxAxis*sxAxis+syAxis*syAxis+szAxis*szAxis
    if lengthSquared<1e-12 then return nil end
    local wx,wy,wz=rayOrigin.x-first.x,rayOrigin.y-first.y,rayOrigin.z-first.z
    local along=direction.x*sxAxis+direction.y*syAxis+direction.z*szAxis
    local rayOffset=direction.x*wx+direction.y*wy+direction.z*wz
    local segmentOffset=sxAxis*wx+syAxis*wy+szAxis*wz
    local denominator=lengthSquared-along*along
    local segmentT=math.abs(denominator)<1e-12 and -segmentOffset/lengthSquared or
        (segmentOffset-along*rayOffset)/denominator
    segmentT=math.max(0,math.min(1,segmentT))
    local px,py,pz=first.x+sxAxis*segmentT,first.y+syAxis*segmentT,first.z+szAxis*segmentT
    local rayT=(px-rayOrigin.x)*direction.x+(py-rayOrigin.y)*direction.y+
        (pz-rayOrigin.z)*direction.z
    if rayT<0 then return nil end
    local qx,qy,qz=rayOrigin.x+direction.x*rayT,rayOrigin.y+direction.y*rayT,
        rayOrigin.z+direction.z*rayT
    local dx,dy,dz=px-qx,py-qy,pz-qz
    return dx*dx+dy*dy+dz*dz<=radius*radius and rayT or nil
end

local function rayPlaneHit(sx,sy,point,normal)
    local origin,direction=ray(sx,sy)
    if not origin then return nil end
    local denominator=dot(normal,direction)
    if math.abs(denominator)<1e-6 then return nil end
    local distance=((point.x-origin.x)*normal.x+(point.y-origin.y)*normal.y+
        (point.z-origin.z)*normal.z)/denominator
    if distance<0 then return nil end
    return origin.x+direction.x*distance,origin.y+direction.y*distance,
        origin.z+direction.z*distance
end

local function pickMoveAxis(state,sx,sy)
    local origin,length=state.origin,state.length
    if not origin or not length then return nil end
    local threshold=math.max(length*0.09,0.05)
    local best,bestDistance
    for _,axis in ipairs(AXES) do
        local first={x=origin.x+axis.x*length*0.22,
            y=origin.y+axis.y*length*0.22,z=origin.z+axis.z*length*0.22}
        local last={x=origin.x+axis.x*length,
            y=origin.y+axis.y*length,z=origin.z+axis.z*length}
        local distance=raySegmentDistance(sx,sy,first,last,threshold)
        if distance and (not bestDistance or distance<bestDistance) then
            best,bestDistance=axis,distance
        end
    end
    return best
end

local function pickRotationRing(state,sx,sy)
    local origin,radius=state.origin,state.radius
    if not origin or not radius then return nil end
    local tolerance=math.max(radius*0.12,0.05)
    local best,bestError
    for _,ring in ipairs(RINGS) do
        local axis={x=ring.nx,y=ring.ny,z=ring.nz}
        local x,y,z=rayPlaneHit(sx,sy,origin,axis)
        if x then
            local dx,dy,dz=x-origin.x,y-origin.y,z-origin.z
            local radial=math.sqrt(dx*dx+dy*dy+dz*dz)
            local error=math.abs(radial-radius)
            if error<=tolerance and (not bestError or error<bestError) then
                local direction=normalize(dx,dy,dz)
                if direction then
                    best={ring=ring,direction=direction}
                    bestError=error
                end
            end
        end
    end
    if not best then return nil end
    return best.ring,best.direction
end

local function pickSizeAxis(state,box,sx,sy)
    local origin,handleLength=state.origin,state.sizeHandleLength
    if not origin or not handleLength or not state.sizeAxesWorld then return nil end
    local threshold=math.max(handleLength*0.14,0.05)
    local bestName,bestAxis,bestDistance
    for _,axis in ipairs(AXES) do
        local worldAxis=state.sizeAxesWorld[axis.name]
        local half=box.size[axis.name]*0.5
        local first={x=origin.x+worldAxis.x*half,
            y=origin.y+worldAxis.y*half,z=origin.z+worldAxis.z*half}
        local last={x=origin.x+worldAxis.x*(half+handleLength),
            y=origin.y+worldAxis.y*(half+handleLength),
            z=origin.z+worldAxis.z*(half+handleLength)}
        local distance=raySegmentDistance(sx,sy,first,last,threshold)
        if distance and (not bestDistance or distance<bestDistance) then
            bestName,bestAxis,bestDistance=axis.name,worldAxis,distance
        end
    end
    return bestName,bestAxis
end

local function matrixFromEuler(rotation)
    local rx,ry,rz=math.rad(rotation.x),math.rad(rotation.y),math.rad(rotation.z)
    local cx,sx,cy,sy,cz,sz=math.cos(rx),math.sin(rx),math.cos(ry),math.sin(ry),
        math.cos(rz),math.sin(rz)
    return {
        cz*cy,cz*sy*sx-sz*cx,cz*sy*cx+sz*sx,
        sz*cy,sz*sy*sx+cz*cx,sz*sy*cx-cz*sx,
        -sy,cy*sx,cy*cx
    }
end

local function axisRotation(axis,angle)
    local c,s=math.cos(angle),math.sin(angle)
    local t=1-c
    local x,y,z=axis.x,axis.y,axis.z
    return {
        t*x*x+c,t*x*y-s*z,t*x*z+s*y,
        t*x*y+s*z,t*y*y+c,t*y*z-s*x,
        t*x*z-s*y,t*y*z+s*x,t*z*z+c
    }
end

local function multiplyMatrix(a,b)
    local result={}
    for row=0,2 do
        for column=0,2 do
            result[row*3+column+1]=a[row*3+1]*b[column+1]+
                a[row*3+2]*b[column+4]+a[row*3+3]*b[column+7]
        end
    end
    return result
end

local function unwrapDegrees(value,reference)
    return reference+((value-reference+180)%360)-180
end

local function matrixToEuler(matrix,reference)
    local sinY=math.max(-1,math.min(1,-matrix[7]))
    local y=math.asin(sinY)
    local cosY=math.cos(y)
    local x,z
    if math.abs(cosY)>1e-6 then
        x=math.atan(matrix[8],matrix[9])
        z=math.atan(matrix[4],matrix[1])
    else
        x=math.atan(-matrix[6],matrix[5])
        z=0
    end
    return {
        x=unwrapDegrees(math.deg(x),reference.x),
        y=unwrapDegrees(math.deg(y),reference.y),
        z=unwrapDegrees(math.deg(z),reference.z)
    }
end

local function moveAxisPoints(axis,length)
    local head=length*0.12
    local endX,endY,endZ=axis.x*length,axis.y*length,axis.z*length
    local baseX,baseY,baseZ=axis.x*(length-head),axis.y*(length-head),axis.z*(length-head)
    local sideX,sideY,sideZ=axis.px*head*0.48,axis.py*head*0.48,axis.pz*head*0.48
    return {0,0,0,axis.x*length*0.82,axis.y*length*0.82,axis.z*length*0.82,
        endX,endY,endZ,baseX+sideX,baseY+sideY,baseZ+sideZ,
        endX,endY,endZ,baseX-sideX,baseY-sideY,baseZ-sideZ}
end

local function ringPoints(ring,radius)
    local points={}
    for index=0,64 do
        local angle=index/64*math.pi*2
        local u,v=math.cos(angle)*radius,math.sin(angle)*radius
        points[#points+1]=ring.ux*u+ring.vx*v
        points[#points+1]=ring.uy*u+ring.vy*v
        points[#points+1]=ring.uz*u+ring.vz*v
    end
    return points
end

local function transformVector(matrix,x,y,z)
    return matrix[1]*x+matrix[2]*y+matrix[3]*z,
        matrix[4]*x+matrix[5]*y+matrix[6]*z,
        matrix[7]*x+matrix[8]*y+matrix[9]*z
end

local function sizeAxisPoints(box,axis,handleLength,matrix)
    local half=box.size[axis.name]*0.5
    local head=handleLength*0.22
    local endDistance=half+handleLength
    local baseDistance=endDistance-head
    local points={}
    local function append(x,y,z)
        local wx,wy,wz=transformVector(matrix,x,y,z)
        points[#points+1]=wx
        points[#points+1]=wy
        points[#points+1]=wz
    end
    append(axis.x*half,axis.y*half,axis.z*half)
    append(axis.x*(endDistance-head*0.9),axis.y*(endDistance-head*0.9),
        axis.z*(endDistance-head*0.9))
    append(axis.x*endDistance,axis.y*endDistance,axis.z*endDistance)
    append(axis.x*baseDistance+axis.px*head*0.48,
        axis.y*baseDistance+axis.py*head*0.48,
        axis.z*baseDistance+axis.pz*head*0.48)
    append(axis.x*endDistance,axis.y*endDistance,axis.z*endDistance)
    append(axis.x*baseDistance-axis.px*head*0.48,
        axis.y*baseDistance-axis.py*head*0.48,
        axis.z*baseDistance-axis.pz*head*0.48)
    return points
end

local function makeLine(points,color,priority)
    local object=line:new('3d',0,0,0)
    object:add(points)
    object:setColor(table.unpack(color))
    object.alwaysOnTop=true
    object.alwaysOnTopPriority=priority
    object.alwaysRender=true
    object.visible=false
    return object
end

local function updateAxisObjects(state,radiusChanged)
    for _,axis in ipairs(AXES) do
        local object=state.axes[axis.name]
        if not object then
            object=makeLine(moveAxisPoints(axis,state.length),axis.color,10)
            state.axes[axis.name]=object
        elseif radiusChanged then
            object:set(moveAxisPoints(axis,state.length),1)
        end
        if state.centerChanged then
            object:setPos(state.origin.x,state.origin.y,state.origin.z)
        end
        object.visible=state.mode=='move'
    end
end

local function updateRingObjects(state,radiusChanged)
    for _,ring in ipairs(RINGS) do
        local object=state.rings[ring.name]
        if not object then
            object=makeLine(ringPoints(ring,state.radius),ring.color,11)
            state.rings[ring.name]=object
        elseif radiusChanged then
            object:set(ringPoints(ring,state.radius),1)
        end
        if state.centerChanged then
            object:setPos(state.origin.x,state.origin.y,state.origin.z)
        end
        object.visible=state.mode=='rotate'
    end
end

local function updateSizeObjects(state,box,geometryChanged,matrix)
    if geometryChanged then
        state.sizeAxesWorld={}
        for _,axis in ipairs(AXES) do
            local x,y,z=transformVector(matrix,axis.x,axis.y,axis.z)
            state.sizeAxesWorld[axis.name]={x=x,y=y,z=z}
        end
    end
    for _,axis in ipairs(AXES) do
        local object=state.sizeHandles[axis.name]
        if not object then
            object=makeLine(sizeAxisPoints(box,axis,state.sizeHandleLength,matrix),axis.color,12)
            state.sizeHandles[axis.name]=object
        elseif geometryChanged then
            object:set(sizeAxisPoints(box,axis,state.sizeHandleLength,matrix),1)
        end
        if state.centerChanged then
            object:setPos(state.origin.x,state.origin.y,state.origin.z)
        end
        object.visible=state.mode=='size'
    end
end

function M.new()
    return {mode='move',axes={},rings={},sizeHandles={},origin=nil,length=nil,radius=nil,
        sizeHandleLength=nil,sizeAxesWorld=nil,sizeSnapshot=nil,drag=nil}
end

function M.destroy(state)
    if not state then return end
    for _,collection in ipairs({state.axes or {},state.rings or {},state.sizeHandles or {}}) do
        for _,object in pairs(collection) do destroyObject(object) end
    end
    state.axes,state.rings,state.sizeHandles,state.drag={}, {},{},nil
    state.origin,state.length,state.radius=nil,nil,nil
    state.sizeHandleLength,state.sizeAxesWorld,state.sizeSnapshot=nil,nil,nil
end

function M.update(state,box,visible)
    if not state then return end
    if not visible or not box then
        state.drag=nil
        for _,object in pairs(state.axes) do object.visible=false end
        for _,object in pairs(state.rings) do object.visible=false end
        for _,object in pairs(state.sizeHandles) do object.visible=false end
        return
    end
    local center=box.center
    local extent=math.max(box.size.x,box.size.y,box.size.z)
    local length=math.max(extent*0.72,0.2)
    local radius=math.max(extent*0.8,0.22)
    local sizeHandleLength=state.drag and state.drag.mode=='size' and state.sizeHandleLength or
        math.max(extent*0.16,0.16)
    local radiusChanged=not state.length or math.abs(state.length-length)>1e-6 or
        not state.radius or math.abs(state.radius-radius)>1e-6
    local sizeGeometryChanged=not state.sizeSnapshot or
        not state.sizeHandles.x or
        math.abs(state.sizeSnapshot.sx-box.size.x)>1e-6 or
        math.abs(state.sizeSnapshot.sy-box.size.y)>1e-6 or
        math.abs(state.sizeSnapshot.sz-box.size.z)>1e-6 or
        math.abs(state.sizeSnapshot.rx-box.rotation.x)>1e-6 or
        math.abs(state.sizeSnapshot.ry-box.rotation.y)>1e-6 or
        math.abs(state.sizeSnapshot.rz-box.rotation.z)>1e-6 or
        not state.sizeHandleLength or math.abs(state.sizeHandleLength-sizeHandleLength)>1e-6
    local matrix
    if sizeGeometryChanged then
        matrix=matrixFromEuler(box.rotation)
        state.sizeSnapshot={sx=box.size.x,sy=box.size.y,sz=box.size.z,
            rx=box.rotation.x,ry=box.rotation.y,rz=box.rotation.z}
    end
    state.centerChanged=not state.origin or not closeEnough(state.origin.x,center.x) or
        not closeEnough(state.origin.y,center.y) or not closeEnough(state.origin.z,center.z)
    if state.centerChanged then state.origin=copyVector(center) end
    state.length,state.radius=length,radius
    state.sizeHandleLength=sizeHandleLength
    updateAxisObjects(state,radiusChanged)
    updateRingObjects(state,radiusChanged)
    updateSizeObjects(state,box,sizeGeometryChanged,matrix)
    state.centerChanged=false
end

function M.beginDrag(state,box,sx,sy)
    if not state or not box or state.drag then return false end
    if state.mode=='move' then
        local axis=pickMoveAxis(state,sx,sy)
        if not axis then return false end
        local origin=copyVector(box.center)
        local parameter=rayAxisParameter(sx,sy,origin,axis)
        if not parameter then return false end
        state.drag={mode='move',axis=axis,origin=origin,startParameter=parameter,
            baseCenter=copyVector(box.center),baseRotation=copyVector(box.rotation)}
        return true
    end
    if state.mode=='rotate' then
        local ring,direction=pickRotationRing(state,sx,sy)
        if not ring or not direction then return false end
        state.drag={mode='rotate',axis={x=ring.nx,y=ring.ny,z=ring.nz},
            origin=copyVector(box.center),startDirection=direction,lastAngle=0,angle=0,
            baseCenter=copyVector(box.center),baseRotation=copyVector(box.rotation)}
        return true
    end
    local axisName,axis=pickSizeAxis(state,box,sx,sy)
    if not axisName or not axis then return false end
    local origin=copyVector(box.center)
    local parameter=rayAxisParameter(sx,sy,origin,axis)
    if not parameter then return false end
    state.drag={mode='size',axis=axis,axisName=axisName,origin=origin,
        startParameter=parameter,baseCenter=copyVector(box.center),
        baseRotation=copyVector(box.rotation),baseSize=copyVector(box.size)}
    return true
end

function M.moveDrag(state,box,sx,sy)
    local drag=state and state.drag
    if not drag or not box then return false end
    if drag.mode=='move' then
        local parameter=rayAxisParameter(sx,sy,drag.origin,drag.axis)
        if not parameter then return false end
        local amount=parameter-drag.startParameter
        local x=drag.baseCenter.x+drag.axis.x*amount
        local y=drag.baseCenter.y+drag.axis.y*amount
        local z=drag.baseCenter.z+drag.axis.z*amount
        if closeEnough(box.center.x,x) and closeEnough(box.center.y,y) and
                closeEnough(box.center.z,z) then return false end
        box.center.x,box.center.y,box.center.z=x,y,z
        return true
    end
    if drag.mode=='size' then
        local parameter=rayAxisParameter(sx,sy,drag.origin,drag.axis)
        if not parameter then return false end
        local size=math.max(0.001,drag.baseSize[drag.axisName]+
            2*(parameter-drag.startParameter))
        if closeEnough(box.size[drag.axisName],size) then return false end
        box.size[drag.axisName]=size
        return true
    end
    local x,y,z=rayPlaneHit(sx,sy,drag.origin,drag.axis)
    if not x then return false end
    local current=normalize(x-drag.origin.x,y-drag.origin.y,z-drag.origin.z)
    if not current then return false end
    local start=drag.startDirection
    local crossX=start.y*current.z-start.z*current.y
    local crossY=start.z*current.x-start.x*current.z
    local crossZ=start.x*current.y-start.y*current.x
    local sinAngle=dot(drag.axis,{x=crossX,y=crossY,z=crossZ})
    local cosAngle=math.max(-1,math.min(1,dot(start,current)))
    local angle=math.atan(sinAngle,cosAngle)
    local delta=angle-drag.lastAngle
    if delta>math.pi then delta=delta-2*math.pi
    elseif delta< -math.pi then delta=delta+2*math.pi end
    drag.angle=drag.angle+delta
    drag.lastAngle=angle
    if math.abs(drag.angle)<1e-8 then
        local changed=not closeEnough(box.rotation.x,drag.baseRotation.x) or
            not closeEnough(box.rotation.y,drag.baseRotation.y) or
            not closeEnough(box.rotation.z,drag.baseRotation.z)
        box.rotation.x,box.rotation.y,box.rotation.z=
            drag.baseRotation.x,drag.baseRotation.y,drag.baseRotation.z
        return changed
    end
    local base=matrixFromEuler(drag.baseRotation)
    local worldDelta=axisRotation(drag.axis,drag.angle)
    local rotation=matrixToEuler(multiplyMatrix(worldDelta,base),drag.baseRotation)
    if closeEnough(box.rotation.x,rotation.x) and closeEnough(box.rotation.y,rotation.y) and
            closeEnough(box.rotation.z,rotation.z) then return false end
    box.rotation.x,box.rotation.y,box.rotation.z=rotation.x,rotation.y,rotation.z
    return true
end

function M.endDrag(state)
    if not state then return end
    state.drag=nil
end

function M.cancelDrag(state,box)
    local drag=state and state.drag
    if not drag then return false end
    if not box then state.drag=nil; return false end
    local changed=not closeEnough(box.center.x,drag.baseCenter.x) or
        not closeEnough(box.center.y,drag.baseCenter.y) or
        not closeEnough(box.center.z,drag.baseCenter.z) or
        drag.baseSize and (not closeEnough(box.size.x,drag.baseSize.x) or
            not closeEnough(box.size.y,drag.baseSize.y) or
            not closeEnough(box.size.z,drag.baseSize.z)) or
        not closeEnough(box.rotation.x,drag.baseRotation.x) or
        not closeEnough(box.rotation.y,drag.baseRotation.y) or
        not closeEnough(box.rotation.z,drag.baseRotation.z)
    box.center.x,box.center.y,box.center.z=drag.baseCenter.x,drag.baseCenter.y,drag.baseCenter.z
    if drag.baseSize then
        box.size.x,box.size.y,box.size.z=drag.baseSize.x,drag.baseSize.y,drag.baseSize.z
    end
    box.rotation.x,box.rotation.y,box.rotation.z=
        drag.baseRotation.x,drag.baseRotation.y,drag.baseRotation.z
    state.drag=nil
    return changed
end

return M
