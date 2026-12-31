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

   Rig physics target catalog.

   Converts the editor mesh-debug APIs into stable, backend-neutral targets. It intentionally
   does not create physics bodies or change the MSH format.
]]--

local M = {}

local function safeCall(fn)
    local packed = table.pack(pcall(fn))
    if not packed[1] then return false, packed[2] end
    return true, table.unpack(packed, 2, packed.n)
end

local function vector(x, y, z)
    return {x=tonumber(x) or 0, y=tonumber(y) or 0, z=tonumber(z) or 0}
end

local function add(a, b)
    return {x=a.x+b.x, y=a.y+b.y, z=a.z+b.z}
end

local function matrixPoint(matrix, point)
    return {
        x=point.x*(matrix[1] or 1) + point.y*(matrix[5] or 0) +
            point.z*(matrix[9] or 0) + (matrix[13] or 0),
        y=point.x*(matrix[2] or 0) + point.y*(matrix[6] or 1) +
            point.z*(matrix[10] or 0) + (matrix[14] or 0),
        z=point.x*(matrix[3] or 0) + point.y*(matrix[7] or 0) +
            point.z*(matrix[11] or 0) + (matrix[15] or 0),
    }
end

local function matrixVector(matrix, value)
    return {
        x=value.x*(matrix[1] or 1) + value.y*(matrix[5] or 0) + value.z*(matrix[9] or 0),
        y=value.x*(matrix[2] or 0) + value.y*(matrix[6] or 1) + value.z*(matrix[10] or 0),
        z=value.x*(matrix[3] or 0) + value.y*(matrix[7] or 0) + value.z*(matrix[11] or 1),
    }
end

local function boneEndpoints(bone)
    if not bone then return nil, nil end
    local head = vector(bone.x, bone.y, bone.z)
    local matrix = bone.globalMatrix or {}
    local offset = bone.tailOffset or {x=0, y=math.max(bone.length or 0, 0.001), z=0}
    local tail = {
        x=(matrix[13] or head.x) + (matrix[1] or 1) * (offset.x or 0) +
            (matrix[5] or 0) * (offset.y or 0) + (matrix[9] or 0) * (offset.z or 0),
        y=(matrix[14] or head.y) + (matrix[2] or 0) * (offset.x or 0) +
            (matrix[6] or 1) * (offset.y or 0) + (matrix[10] or 0) * (offset.z or 0),
        z=(matrix[15] or head.z) + (matrix[3] or 0) * (offset.x or 0) +
            (matrix[7] or 0) * (offset.y or 0) + (matrix[11] or 1) * (offset.z or 0),
    }
    return head, tail
end

M.boneEndpoints = boneEndpoints

local function partBounds(meshD, frame, subset)
    local ok, total = safeCall(function() return meshD:getTotalVertex(frame, subset) end)
    if not ok then return nil end
    local bounds = {minX=math.huge, minY=math.huge, minZ=math.huge,
        maxX=-math.huge, maxY=-math.huge, maxZ=-math.huge}
    for index=1,tonumber(total) or 0 do
        local okVertex, vertex = safeCall(function() return meshD:getVertex(frame, subset, index) end)
        if okVertex and type(vertex) == 'table' then
            local x,y,z=tonumber(vertex.x),tonumber(vertex.y),tonumber(vertex.z)
            if x and y and z then
                bounds.minX=math.min(bounds.minX,x); bounds.maxX=math.max(bounds.maxX,x)
                bounds.minY=math.min(bounds.minY,y); bounds.maxY=math.max(bounds.maxY,y)
                bounds.minZ=math.min(bounds.minZ,z); bounds.maxZ=math.max(bounds.maxZ,z)
            end
        end
    end
    if bounds.minX == math.huge then return nil end
    return bounds
end

local function partTarget(meshD, index)
    local ok, partId, frame, subset, name, px, py, pz, qx, qy, qz, qw, parentId =
        safeCall(function() return meshD:getArticulatedPart(index) end)
    if not ok or partId == nil then return nil end
    local bounds = partBounds(meshD, frame, subset)
    local sizeX,sizeY,sizeZ=1,1,1
    if bounds then
        sizeX=math.max(bounds.maxX-bounds.minX,0.001)
        sizeY=math.max(bounds.maxY-bounds.minY,0.001)
        sizeZ=math.max(bounds.maxZ-bounds.minZ,0.001)
    end
    local length=math.max(sizeY,0.001)
    local radius=math.max(math.max(sizeX,sizeZ)*0.5,0.001)
    local head=vector(px,py,pz)
    local tail=add(head,{x=0,y=length,z=0})
    -- Keep the editor axis identical to the runtime resolver. Articulated parts
    -- can already have a local rotation at the current frame; using pivot + Y
    -- here would make the Rig editor disagree with Box2D for the same collider.
    local poseOk, pose = safeCall(function()
        return meshD:getArticulatedPartTransformById(partId, 'model')
    end)
    if poseOk and type(pose) == 'table' and type(pose.matrix) == 'table' then
        head=vector((pose.pivotPosition or pose.position or {}).x,
            (pose.pivotPosition or pose.position or {}).y,
            (pose.pivotPosition or pose.position or {}).z)
        local axisOffset=matrixVector(pose.matrix,{x=0,y=length,z=0})
        tail=add(head,axisOffset)
    end
    return {kind='part',id=partId,label=(name and name~='' and name or 'part_'..tostring(partId)),
        name=name,frame=frame,subset=subset,parentId=parentId,pivot=head,head=head,tail=tail,
        radius=radius,length=length,size={x=sizeX,y=sizeY,z=sizeZ},
        matrix=poseOk and type(pose) == 'table' and pose.matrix or nil,
        rotation={x=qx or 0,y=qy or 0,z=qz or 0,w=qw or 1},bounds=bounds}
end

local function socketPose(matrix, bone)
    local fallback=bone and boneEndpoints(bone) or nil
    local localHead=matrixPoint(matrix,{x=0,y=0,z=0})
    local localTail=matrixPoint(matrix,{x=0,y=1,z=0})
    local head=bone and matrixPoint(bone.globalMatrix or {},localHead) or localHead
    local rawTail=bone and matrixPoint(bone.globalMatrix or {},localTail) or localTail
    if not matrix[13] and fallback then
        head=fallback[1]
        rawTail=fallback[2]
    end
    local dx,dy,dz=rawTail.x-head.x,rawTail.y-head.y,rawTail.z-head.z
    local axisScale=math.sqrt(dx*dx+dy*dy+dz*dz)
    local axis=axisScale>0.000001 and
        {x=dx/axisScale,y=dy/axisScale,z=dz/axisScale} or {x=0,y=1,z=0}
    if axisScale<=0.000001 then axisScale=1 end
    return head,axis,axisScale
end

local function updateSocketTargetPose(target, head, axis, axisScale)
    local targetLength=target.length or 0.05
    local tail=add(head,{x=axis.x*targetLength,y=axis.y*targetLength,
        z=axis.z*targetLength})
    local previousHead=target.head or {}
    local previousAxis=target.axis or {}
    local changed=math.abs((previousHead.x or 0)-head.x)>0.000001 or
        math.abs((previousHead.y or 0)-head.y)>0.000001 or
        math.abs((previousHead.z or 0)-head.z)>0.000001 or
        math.abs((target.axisScale or 0)-axisScale)>0.000001 or
        math.abs((previousAxis.x or 0)-axis.x)>0.000001 or
        math.abs((previousAxis.y or 0)-axis.y)>0.000001 or
        math.abs((previousAxis.z or 0)-axis.z)>0.000001
    target.head,target.tail,target.axis,target.axisScale=head,tail,axis,axisScale
    return changed
end

local function socketTarget(socket, bonesByName)
    if type(socket) ~= 'table' or socket.socketId == nil then return nil end
    local matrix=socket.localBindMatrix or {}
    local bone=bonesByName[socket.boneName or '']
    local head,axis,axisScale=socketPose(matrix,bone)
    local radius=math.max((bone and tonumber(bone.radius) or 0)*0.75,0.02)
    local length=math.max(radius*2,0.05)
    local tail=add(head,{x=axis.x*length,y=axis.y*length,z=axis.z*length})
    return {kind='socket',id=socket.socketId,label=(socket.name and socket.name~='' and socket.name or
        'socket_'..tostring(socket.socketId)),name=socket.name,boneName=socket.boneName,
        boneId=socket.boneId,head=head,tail=tail,radius=radius,length=length,
        localMatrix=matrix,axis=axis,axisScale=axisScale,
        rotation={x=socket.rotationX or 0,y=socket.rotationY or 0,z=socket.rotationZ or 0,
            w=socket.rotationW or 1},scale={x=socket.scaleX or 1,y=socket.scaleY or 1,z=socket.scaleZ or 1}}
end

function M.bonesFromBindReport(report)
    if type(report) ~= 'table' or report.canonical ~= true or type(report.bones) ~= 'table' then
        return {}
    end
    local bones = {}
    for index, bone in ipairs(report.bones) do
        local matrix = bone.globalBindMatrix or {}
        local parentIndex = bone.parentIndex or 0
        local parent = parentIndex > 0 and report.bones[parentIndex] or nil
        bones[#bones + 1] = {
            kind='bone',
            id=bone.boneId,
            boneId=bone.boneId,
            name=bone.name,
            label=bone.name,
            index=index,
            parentIndex=parentIndex,
            parentName=parent and parent.name or nil,
            x=matrix[13] or 0,
            y=matrix[14] or 0,
            z=matrix[15] or 0,
            radius=bone.radius or 0,
            length=bone.length or 0,
            tailOffset=bone.tailOffset,
            globalMatrix=matrix,
        }
    end
    return bones
end

local function transformedPoint(point, options)
    local position=options.position or {}
    local angle=options.angle or {}
    local scale=options.scale or {}
    local x,y,z=point.x*(tonumber(scale.x) or 1),point.y*(tonumber(scale.y) or 1),
        point.z*(tonumber(scale.z) or 1)
    local rx,ry,rz=tonumber(angle.x) or 0,tonumber(angle.y) or 0,tonumber(angle.z) or 0
    if rx~=0 then
        local c,s=math.cos(rx),math.sin(rx)
        y,z=y*c-z*s,y*s+z*c
    end
    if ry~=0 then
        local c,s=math.cos(ry),math.sin(ry)
        x,z=x*c+z*s,-x*s+z*c
    end
    if rz~=0 then
        local c,s=math.cos(rz),math.sin(rz)
        x,y=x*c-y*s,x*s+y*c
    end
    return {x=x+(position.x or 0),y=y+(position.y or 0),z=z+(position.z or 0)}
end

local function raySphereDistance(origin,direction,center,radius)
    local ox,oy,oz=origin.x-center.x,origin.y-center.y,origin.z-center.z
    local projection=ox*direction.x+oy*direction.y+oz*direction.z
    local discriminant=projection*projection-(ox*ox+oy*oy+oz*oz-radius*radius)
    if discriminant<0 then return nil end
    local distance=-projection-math.sqrt(discriminant)
    if distance<0 then distance=-projection+math.sqrt(discriminant) end
    return distance>=0 and distance or nil
end

local function raySegmentDistance(origin,direction,startPoint,endPoint,radius)
    local vx,vy,vz=endPoint.x-startPoint.x,endPoint.y-startPoint.y,endPoint.z-startPoint.z
    local lengthSquared=vx*vx+vy*vy+vz*vz
    if lengthSquared<1e-12 then
        return raySphereDistance(origin,direction,startPoint,radius)
    end
    local wx,wy,wz=origin.x-startPoint.x,origin.y-startPoint.y,origin.z-startPoint.z
    local uv=direction.x*vx+direction.y*vy+direction.z*vz
    local uw=direction.x*wx+direction.y*wy+direction.z*wz
    local vw=vx*wx+vy*wy+vz*wz
    local denominator=lengthSquared-uv*uv
    local segmentT=math.abs(denominator)<1e-12 and -vw/lengthSquared or
        (vw-uv*uw)/denominator
    segmentT=math.max(0,math.min(1,segmentT))
    local px,py,pz=startPoint.x+vx*segmentT,startPoint.y+vy*segmentT,
        startPoint.z+vz*segmentT
    local rayT=(px-origin.x)*direction.x+(py-origin.y)*direction.y+(pz-origin.z)*direction.z
    if rayT<0 then return nil end
    local dx,dy,dz=origin.x+direction.x*rayT-px,origin.y+direction.y*rayT-py,
        origin.z+direction.z*rayT-pz
    return dx*dx+dy*dy+dz*dz<=radius*radius and rayT or nil
end

function M.pickBone(bones, origin, direction, options)
    if type(bones)~='table' or type(origin)~='table' or type(direction)~='table' then
        return nil
    end
    options=options or {}
    local radius=math.max(tonumber(options.radius) or 0.002,0.0001)
    local byIndex={}
    local transformedHeads={}
    for index,bone in ipairs(bones) do
        byIndex[bone.index or index]=bone
        local head=transformedPoint({x=tonumber(bone.x) or 0,y=tonumber(bone.y) or 0,
            z=tonumber(bone.z) or 0},options)
        transformedHeads[bone.index or index]=head
    end
    local bestIndex,bestDistance=nil,math.huge
    for index,bone in ipairs(bones) do
        local boneIndex=bone.index or index
        local head=transformedHeads[boneIndex]
        local jointRadius=radius
        if options.jointRadius then
            jointRadius=math.max(jointRadius,tonumber(options.jointRadius(bone)) or 0)
        end
        local distance=raySphereDistance(origin,direction,head,jointRadius)
        if distance and distance<bestDistance then bestIndex,bestDistance=boneIndex,distance end
        local parent=bone.parentIndex and byIndex[bone.parentIndex] or nil
        local parentHead=parent and transformedHeads[parent.index] or nil
        if parentHead then
            distance=raySegmentDistance(origin,direction,parentHead,head,radius)
            if distance and distance<bestDistance then bestIndex,bestDistance=boneIndex,distance end
        end
    end
    if not bestIndex then return nil end
    return {index=bestIndex,distance=bestDistance,bone=byIndex[bestIndex]}
end

function M.collect(meshD, bones)
    local catalog={bones=bones or {},parts={},sockets={},mesh=meshD}
    local bonesByName={}
    for _,bone in ipairs(catalog.bones) do
        if bone.name then bonesByName[bone.name]=bone end
    end
    if meshD then
        local ok,total= safeCall(function() return meshD:getTotalArticulatedParts() end)
        if ok then
            for index=1,tonumber(total) or 0 do
                local target=partTarget(meshD,index)
                if target then catalog.parts[#catalog.parts+1]=target end
            end
        end
        local okSockets,report=safeCall(function() return meshD:getSkeletalSocketReport() end)
        if okSockets and type(report)=='table' then
            for _,socket in ipairs(report) do
                local target=socketTarget(socket,bonesByName)
                if target then catalog.sockets[#catalog.sockets+1]=target end
            end
        end
    end
    return catalog
end

function M.updateBones(catalog, bones, poseKey)
    if not catalog then return false end
    catalog.bones=bones or {}
    if type(catalog.sockets) ~= 'table' then return false end
    if catalog.socketPoseInitialized and catalog.socketPoseKey==poseKey then return false end
    catalog.socketPoseInitialized=true
    catalog.socketPoseKey=poseKey
    local bonesByName={}
    for _,bone in ipairs(catalog.bones) do
        if bone.name then bonesByName[bone.name]=bone end
    end
    local changed=false
    for _,target in ipairs(catalog.sockets) do
        local bone=bonesByName[target.boneName or '']
        if bone and type(target.localMatrix)=='table' then
            local head,axis,axisScale=socketPose(target.localMatrix,bone)
            if updateSocketTargetPose(target,head,axis,axisScale) then changed=true end
        end
    end
    return changed
end

function M.updateSocketTransforms(catalog, source)
    if not catalog or type(catalog.sockets) ~= 'table' or not source or
        type(source.getSkeletalSocketTransform) ~= 'function' then
        return false
    end
    local changed=false
    for _,target in ipairs(catalog.sockets) do
        if type(target.name)=='string' and target.name~='' then
            local ok,pose=safeCall(function()
                return source:getSkeletalSocketTransform(target.name,'model')
            end)
            if ok and type(pose)=='table' and type(pose.position)=='table' and
                type(pose.matrix)=='table' then
                local direction=matrixVector(pose.matrix,{x=0,y=1,z=0})
                local axisScale=math.sqrt(direction.x*direction.x+direction.y*direction.y+
                    direction.z*direction.z)
                local axis=axisScale>0.000001 and
                    {x=direction.x/axisScale,y=direction.y/axisScale,z=direction.z/axisScale} or
                    {x=0,y=1,z=0}
                if axisScale<=0.000001 then axisScale=1 end
                if updateSocketTargetPose(target,vector(pose.position.x,pose.position.y,
                        pose.position.z),axis,axisScale) then
                    changed=true
                end
                target.matrix=pose.matrix
                target.rotation=pose.rotation or target.rotation
                target.scale=pose.scale or target.scale
            end
        end
    end
    return changed
end

function M.updatePartTransforms(catalog, source)
    if not catalog or type(catalog.parts) ~= 'table' or not source or
        type(source.getArticulatedPartTransformById) ~= 'function' then
        return false
    end
    local changed = false
    for _, target in ipairs(catalog.parts) do
        local ok, pose = safeCall(function()
            return source:getArticulatedPartTransformById(target.id, 'model')
        end)
        if ok and type(pose) == 'table' and type(pose.matrix) == 'table' then
            local pivot = pose.pivotPosition or pose.position or {}
            local head = vector(pivot.x, pivot.y, pivot.z)
            local axisOffset = matrixVector(pose.matrix,
                {x=0,y=target.length or 0.001,z=0})
            local tail = add(head,axisOffset)
            local matrixChanged = type(target.matrix) ~= 'table'
            if not matrixChanged then
                for index=1,16 do
                    if math.abs((tonumber(target.matrix[index]) or 0) -
                        (tonumber(pose.matrix[index]) or 0)) > 0.000001 then
                        matrixChanged = true
                        break
                    end
                end
            end
            if matrixChanged or math.abs(target.head.x-head.x) > 0.000001 or
                math.abs(target.head.y-head.y) > 0.000001 or
                math.abs(target.head.z-head.z) > 0.000001 then
                changed = true
            end
            target.head,target.pivot,target.tail = head,head,tail
            target.matrix = pose.matrix
            target.rotation = pose.rotation or target.rotation
        end
    end
    return changed
end

return M
