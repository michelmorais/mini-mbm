--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2020      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Physic Editor

   This is a script based on mbm engine.

   Physic Editor meant to edit physic for sprite and mesh to be used in the engine.

   More info at: https://mbm-documentation.readthedocs.io/en/latest/editors.html#font-maker

]]--

tImGui        =     require "ImGui"
tUtil         =     require "editor_utils"
tConvexPreview =    require "convex_polyhedron_preview"
tRigPhysicsModel =  require "rig_physics_model"
tRigPhysicsEditor =  require "skeletal_rig_physics_editor"
tRigPhysicsTargets = require "rig_physics_targets"
tSkeletalVisual = require "skeletal_animation_visual"
require "box2d"

-- pcall wrapper used by the editor's protected engine calls. Keep diagnostics visible while
-- preserving every return value for callers that need the original pcall contract.
function dpCall(fn,...)
    local result = table.pack(pcall(fn,...))
    if not result[1] then
        print('[physic_editor] ' .. tostring(result[2]))
    end
    return table.unpack(result,1,result.n)
end

local articulatedPartHighlightGeneration = 0

local function destroyArticulatedMeshPartHighlight()
    if tRigPhysicsArticulatedPartHighlight then
        pcall(function() tRigPhysicsArticulatedPartHighlight:destroy() end)
        tRigPhysicsArticulatedPartHighlight = nil
    end
    tRigPhysicsArticulatedPartHighlightId = nil
end

function destroyRigPhysicsViewportHandles()
    for _, handle in ipairs(tRigPhysicsViewportHandles or {}) do
        pcall(function() handle:destroy() end)
    end
    tRigPhysicsViewportHandles = {}
    if tRigPhysicsViewportCenterHandle then
        pcall(function() tRigPhysicsViewportCenterHandle:destroy() end)
        tRigPhysicsViewportCenterHandle = nil
    end
    tRigPhysicsViewportGeometry = nil
    tRigPhysicsViewportEdit = nil
end

function stopPhysicsEditorAssetAnimations(meshObject)
    if not meshObject then return end
    if type(meshObject.stopSkeletalAnimationAbsoluteLayer) == 'function' then
        pcall(function() meshObject:stopSkeletalAnimationAbsoluteLayer() end)
    end
    if type(meshObject.stopSkeletalAnimation) == 'function' then
        pcall(function() meshObject:stopSkeletalAnimation() end)
    end
    if type(meshObject.getTotalArticulatedAnimations) == 'function' and
        type(meshObject.getArticulatedAnimationName) == 'function' and
        type(meshObject.disableArticulatedAnimation) == 'function' then
        local ok,count=pcall(function() return meshObject:getTotalArticulatedAnimations() end)
        if ok then
            for index=1,tonumber(count) or 0 do
                local okName,name=pcall(function()
                    return meshObject:getArticulatedAnimationName(index)
                end)
                if okName and type(name) == 'string' and name ~= '' then
                    pcall(function() meshObject:disableArticulatedAnimation(name) end)
                end
            end
        end
    end
    if type(meshObject.getIndexFrame) == 'function' and
        type(meshObject.setIndexFrame) == 'function' then
        local ok,frame=pcall(function() return meshObject:getIndexFrame() end)
        frame=ok and math.tointeger(tonumber(frame) or 0) or 0
        if frame and frame>0 then
            pcall(function() meshObject:setIndexFrame(frame) end)
        end
    end
end

function destroyRigPhysicsSkeletonVisuals()
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).joints or {}) do
        pcall(function() object:destroy() end)
    end
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).links or {}) do
        pcall(function() object:destroy() end)
    end
    tRigPhysicsSkeletonVisuals = {joints={},links={},jointsByIndex={},linksByIndex={},
        selectedBoneIndex=nil,transform=nil}
end

function setRigPhysicsSkeletonVisualVisibility(visible)
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).joints or {}) do
        object.visible = visible == true
    end
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).links or {}) do
        object.visible = visible == true
    end
end

function setRigPhysicsSkeletonVisualSelection(index)
    local visuals=tRigPhysicsSkeletonVisuals
    if not visuals or visuals.selectedBoneIndex==index then return end
    local previous=visuals.selectedBoneIndex
    if previous then
        local joint=visuals.jointsByIndex and visuals.jointsByIndex[previous]
        local link=visuals.linksByIndex and visuals.linksByIndex[previous]
        if joint then joint:setColor(1,0,1,0.85) end
        if link then link:setColor(1,0,1,0.75) end
    end
    if index then
        local joint=visuals.jointsByIndex and visuals.jointsByIndex[index]
        local link=visuals.linksByIndex and visuals.linksByIndex[index]
        if joint then joint:setColor(0.1,0.85,1,1) end
        if link then link:setColor(0.1,0.85,1,1) end
    end
    visuals.selectedBoneIndex=index
end

function rigPhysicsSkeletonExtent(targets)
    if targets and tonumber(targets.meshExtent) and targets.meshExtent > 0 then
        return targets.meshExtent
    end
    local bounds = {minX=math.huge,minY=math.huge,minZ=math.huge,
        maxX=-math.huge,maxY=-math.huge,maxZ=-math.huge}
    for _, bone in ipairs(targets and targets.bones or {}) do
        local head,tail=tRigPhysicsTargets.boneEndpoints(bone)
        if head and tail then
            for _, point in ipairs({head,tail}) do
                bounds.minX=math.min(bounds.minX,point.x); bounds.maxX=math.max(bounds.maxX,point.x)
                bounds.minY=math.min(bounds.minY,point.y); bounds.maxY=math.max(bounds.maxY,point.y)
                bounds.minZ=math.min(bounds.minZ,point.z); bounds.maxZ=math.max(bounds.maxZ,point.z)
            end
        end
    end
    if bounds.minX == math.huge then return 1 end
    return math.max(bounds.maxX-bounds.minX,bounds.maxY-bounds.minY,
        bounds.maxZ-bounds.minZ,0.001)
end

function rigPhysicsSkeletonTranslatedVertices(vertices, x, y, z, radius)
    local result={}
    for index=1,#vertices,3 do
        result[#result+1]=x+vertices[index]*(radius or 1)
        result[#result+1]=y+vertices[index+1]*(radius or 1)
        result[#result+1]=z+vertices[index+2]*(radius or 1)
    end
    return result
end

function createRigPhysicsSkeletonVisual(vertices, r, g, b, a, prefix)
    if type(vertices) ~= 'table' or #vertices == 0 then return nil end
    tRigPhysicsSkeletonVisualGeneration=(tRigPhysicsSkeletonVisualGeneration or 0)+1
    local object=shape:new('3d',0,0,0)
    local ok=pcall(function()
        object:create(vertices,nil,prefix..tRigPhysicsSkeletonVisualGeneration)
        object:setColor(r,g,b,a)
        object.alwaysOnTop=true
        object.alwaysOnTopPriority=1
        object.alwaysRender=true
        object.visible=true
    end)
    if not ok then
        pcall(function() object:destroy() end)
        return nil
    end
    return object
end

function rebuildRigPhysicsSkeletonVisuals(targets)
    destroyRigPhysicsSkeletonVisuals()
    local bones=targets and targets.bones or {}
    if #bones == 0 then
        tRigPhysicsSkeletonVisualsDirty=false
        return
    end
    local extent=rigPhysicsSkeletonExtent(targets)
    local byIndex={}
    local unitSphere=tSkeletalVisual.unitSphereVertices()
    for _, bone in ipairs(bones) do byIndex[bone.index]=bone end
    for _, bone in ipairs(bones) do
        local head,tail=tRigPhysicsTargets.boneEndpoints(bone)
        if head and tail then
            local radius=tSkeletalVisual.getJointDisplayRadius(bone.radius,extent)
            local jointVertices=rigPhysicsSkeletonTranslatedVertices(unitSphere,
                head.x,head.y,head.z,radius)
            local joint=createRigPhysicsSkeletonVisual(jointVertices,1,0,1,0.85,
                'physics_editor_skeleton_joint_')
            if joint then
                tRigPhysicsSkeletonVisuals.joints[#tRigPhysicsSkeletonVisuals.joints+1]=joint
                tRigPhysicsSkeletonVisuals.jointsByIndex[bone.index]=joint
            end
            local parent=bone.parentIndex and byIndex[bone.parentIndex] or nil
            if parent then
                local parentHead=tRigPhysicsTargets.boneEndpoints(parent)
                local dx,dy,dz=head.x-parentHead.x,head.y-parentHead.y,head.z-parentHead.z
                if dx*dx+dy*dy+dz*dz>0.000001 then
                    local parentRadius=tSkeletalVisual.getJointDisplayRadius(parent.radius,extent)
                    local linkVertices=tSkeletalVisual.orientedCylinderVertices(dx,dy,dz,
                        radius*0.5,parentRadius*0.5,8)
                    linkVertices=rigPhysicsSkeletonTranslatedVertices(linkVertices,
                        parentHead.x,parentHead.y,parentHead.z,1)
                    local link=createRigPhysicsSkeletonVisual(linkVertices,1,0,1,0.75,
                        'physics_editor_skeleton_link_')
                    if link then
                        tRigPhysicsSkeletonVisuals.links[#tRigPhysicsSkeletonVisuals.links+1]=link
                        tRigPhysicsSkeletonVisuals.linksByIndex[bone.index]=link
                    end
                end
            end
        end
    end
    tRigPhysicsSkeletonVisualsDirty=false
    tRigPhysicsSkeletonVisualsTransform=nil
    tRigPhysicsSkeletonVisuals.selectedBoneIndex=nil
end

function syncRigPhysicsSkeletonVisualTransform()
    if not tMesh then return end
    local position=tMesh:getPos() or {}
    local angle=tMesh:getAngle() or {}
    local scaleValue=tMesh:getScale() or {}
    local nextTransform={x=position.x or 0,y=position.y or 0,z=position.z or 0,
        rx=angle.x or 0,ry=angle.y or 0,rz=angle.z or 0,
        sx=scaleValue.x or 1,sy=scaleValue.y or 1,sz=scaleValue.z or 1}
    local previous=tRigPhysicsSkeletonVisualsTransform
    if previous and previous.x==nextTransform.x and previous.y==nextTransform.y and
        previous.z==nextTransform.z and previous.rx==nextTransform.rx and
        previous.ry==nextTransform.ry and previous.rz==nextTransform.rz and
        previous.sx==nextTransform.sx and previous.sy==nextTransform.sy and
        previous.sz==nextTransform.sz then
        return
    end
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).joints or {}) do
        object:setPos(nextTransform.x,nextTransform.y,nextTransform.z)
        object:setAngle(nextTransform.rx,nextTransform.ry,nextTransform.rz)
        object:setScale(nextTransform.sx,nextTransform.sy,nextTransform.sz)
    end
    for _, object in ipairs((tRigPhysicsSkeletonVisuals or {}).links or {}) do
        object:setPos(nextTransform.x,nextTransform.y,nextTransform.z)
        object:setAngle(nextTransform.rx,nextTransform.ry,nextTransform.rz)
        object:setScale(nextTransform.sx,nextTransform.sy,nextTransform.sz)
    end
    tRigPhysicsSkeletonVisualsTransform=nextTransform
end

local function rigPhysicsViewportWorldPoint(point)
    local position = tMesh and tMesh:getPos() or {}
    local angle = tMesh and tMesh:getAngle() or {}
    local scaleValue = tMesh and tMesh:getScale() or {}
    local sx,sy = tonumber(scaleValue.x) or 1,tonumber(scaleValue.y) or 1
    local x,y = (point.x or 0) * sx,(point.y or 0) * sy
    local cosine,sine = math.cos(angle.z or 0),math.sin(angle.z or 0)
    return (position.x or 0) + x*cosine - y*sine,
        (position.y or 0) + x*sine + y*cosine
end

function updateRigPhysicsViewportHandles()
    if not bSpriteBackedObject or ensurePhysicsEditorState().activeWorktree ~=
        'rig_physics_articulated_sprite' or not tMesh or not tRigPhysicsAuthoring then
        destroyRigPhysicsViewportHandles()
        return nil
    end
    local geometry = tRigPhysicsEditor.getViewportGeometry and
        tRigPhysicsEditor.getViewportGeometry(tRigPhysicsAuthoring,
            tRigPhysicsTargetCatalog or {bones={},parts={},sockets={}}) or nil
    if not geometry then
        destroyRigPhysicsViewportHandles()
        return nil
    end
    local points = geometry.kind == 'circle' and {geometry.radiusPoint} or geometry.points
    if #tRigPhysicsViewportHandles ~= #points then
        destroyRigPhysicsViewportHandles()
        for index=1,#points do
            local handle = shape:new('2dw')
            handle:create('circle',16,16,16,false,
                'rigPhysicsViewportHandle_' .. tostring(index) .. '_' .. tostring(os.time()))
            handle:setColor(1,0.1,0.9,0.95)
            handle.alwaysRender = true
            handle.alwaysOnTop = true
            handle.alwaysOnTopPriority = 4
            tRigPhysicsViewportHandles[index] = handle
        end
    end
    if not tRigPhysicsViewportCenterHandle then
        local handle = shape:new('2dw')
        handle:create('circle',16,16,16,false,'rigPhysicsViewportCenterHandle_' .. tostring(os.time()))
        handle:setColor(1,0.85,0.05,1)
        handle.alwaysRender = true
        handle.alwaysOnTop = true
        handle.alwaysOnTopPriority = 5
        tRigPhysicsViewportCenterHandle = handle
    end
    for index, point in ipairs(points) do
        local x,y = rigPhysicsViewportWorldPoint(point)
        local handle = tRigPhysicsViewportHandles[index]
        handle:setPos(x,y,0)
        handle.visible = true
    end
    local centerX,centerY = rigPhysicsViewportWorldPoint(geometry.center)
    tRigPhysicsViewportCenterHandle:setPos(centerX,centerY,0)
    tRigPhysicsViewportCenterHandle.visible = true
    tRigPhysicsViewportGeometry = geometry
    return geometry
end

function beginRigPhysicsViewportEdit(x,y)
    local geometry = updateRigPhysicsViewportHandles()
    if not geometry then return false end
    if tRigPhysicsViewportCenterHandle and tRigPhysicsViewportCenterHandle.visible and
        tRigPhysicsViewportCenterHandle:isOver(x,y) then
        tRigPhysicsViewportEdit = {
            geometry=geometry,
            handleKind='center',
            before=tRigPhysicsModel.copy(tRigPhysicsAuthoring.data),
            moved=false,
        }
        bEnableMoveWorld = false
        return true
    end
    for index, handle in ipairs(tRigPhysicsViewportHandles) do
        if handle.visible and handle:isOver(x,y) then
            tRigPhysicsViewportEdit = {
                geometry=geometry,
                handleKind='resize',
                handleIndex=index,
                before=tRigPhysicsModel.copy(tRigPhysicsAuthoring.data),
                moved=false,
            }
            bEnableMoveWorld = false
            return true
        end
    end
    return false
end

local function rigPhysicsViewportLocalPoint(x,y)
    local worldX,worldY = mbm.to2dw(x,y)
    local position = tMesh and tMesh:getPos() or {}
    local angle = tMesh and tMesh:getAngle() or {}
    local scaleValue = tMesh and tMesh:getScale() or {}
    local dx,dy = worldX-(position.x or 0),worldY-(position.y or 0)
    local cosine,sine = math.cos(angle.z or 0),math.sin(angle.z or 0)
    local sx,sy = tonumber(scaleValue.x) or 1,tonumber(scaleValue.y) or 1
    if math.abs(sx) < 0.0001 then sx = sx < 0 and -0.0001 or 0.0001 end
    if math.abs(sy) < 0.0001 then sy = sy < 0 and -0.0001 or 0.0001 end
    return {
        x=(dx*cosine + dy*sine)/sx,
        y=(-dx*sine + dy*cosine)/sy,
    }
end

function applyRigPhysicsViewportEdit(x,y)
    local edit = tRigPhysicsViewportEdit
    local geometry = edit and edit.geometry
    if not edit or not geometry or not tRigPhysicsAuthoring then return false end
    local collider = geometry.collider
    local definition = tRigPhysicsModel.copy(collider)
    local point = rigPhysicsViewportLocalPoint(x,y)
    local center = geometry.center
    local deltaX,deltaY = point.x-center.x,point.y-center.y
    local right,axis = geometry.right,geometry.axis
    local projectedRight = deltaX*(right.x or 0)+deltaY*(right.y or 0)
    local projectedAxis = deltaX*(axis.x or 0)+deltaY*(axis.y or 0)
    local dimensions = definition.dimensions or {}
    local shapeScale = definition.scale or {x=1,y=1,z=1}
    local scaleX = math.max(math.abs(tonumber(shapeScale.x) or 1),0.0001)
    local scaleY = math.max(math.abs(tonumber(shapeScale.y) or 1),0.0001)
    if edit.handleKind == 'center' then
        local determinant = (right.x or 0)*(axis.y or 0) - (right.y or 0)*(axis.x or 0)
        if math.abs(determinant) < 0.000001 then return false end
        local localX = (deltaX*(axis.y or 0) - deltaY*(axis.x or 0)) / determinant
        local localY = ((right.x or 0)*deltaY - (right.y or 0)*deltaX) / determinant
        local offset = definition.offset or {x=0,y=0,z=0}
        offset.x = (tonumber(offset.x) or 0) + localX
        offset.y = (tonumber(offset.y) or 0) + localY
        definition.offset = offset
    elseif geometry.kind == 'circle' then
        local radius = math.sqrt(deltaX*deltaX + deltaY*deltaY) / scaleX
        dimensions.radius = math.max(radius,0.001)
    elseif geometry.kind == 'capsule' then
        local determinant = (right.x or 0)*(axis.y or 0) - (right.y or 0)*(axis.x or 0)
        if math.abs(determinant) < 0.000001 then return false end
        local localX = (deltaX*(axis.y or 0) - deltaY*(axis.x or 0)) / determinant
        local localY = ((right.x or 0)*deltaY - (right.y or 0)*deltaX) / determinant
        if edit.handleIndex == 1 then
            local oldLength = math.max(tonumber(dimensions.length) or 1,0.001)
            local radius = tonumber(geometry.radius) or
                (tonumber(dimensions.radius) or 0.1)*scaleX
            if definition.targetEnd then
                dimensions.length = math.max((localY-radius)*2/scaleY,0.001)
            else
                dimensions.length = math.max((2*localY+oldLength-2*radius)/(1+scaleY),0.001)
            end
        elseif edit.handleIndex == 2 then
            dimensions.radius = math.max(math.abs(localX)/scaleX,0.001)
        else
            return false
        end
    elseif geometry.kind == 'rectangle' then
        dimensions.x = math.max(math.abs(projectedRight) * 2 / scaleX,0.001)
        dimensions.y = math.max(math.abs(projectedAxis) * 2 / scaleY,0.001)
    elseif geometry.kind == 'triangle' then
        local points = dimensions.points
        if type(points) ~= 'table' or #points ~= 3 then
            local halfWidth = math.max((dimensions.x or 1) * 0.5,0.001)
            local halfHeight = math.max((dimensions.y or 1) * 0.5,0.001)
            points={{x=-halfWidth,y=-halfHeight,z=0},{x=halfWidth,y=-halfHeight,z=0},
                {x=0,y=halfHeight,z=0}}
        end
        -- The handles are projected from the part's 3D basis into the sprite's
        -- XY plane. Inverting that projected basis keeps the edited vertex under
        -- the cursor even when the subset is angled in depth.
        local determinant = (right.x or 0)*(axis.y or 0) - (right.y or 0)*(axis.x or 0)
        if math.abs(determinant) < 0.000001 then return false end
        local localX = (deltaX*(axis.y or 0) - deltaY*(axis.x or 0)) / determinant
        local localY = ((right.x or 0)*deltaY - (right.y or 0)*deltaX) / determinant
        local edited = edit.handleIndex
        points[edited] = {
            x=localX/scaleX,y=localY/scaleY,z=0,
        }
        local minX,maxX = math.huge,-math.huge
        for _, item in ipairs(points) do
            minX,maxX = math.min(minX,item.x),math.max(maxX,item.x)
        end
        dimensions.points=points
        dimensions.x=math.max(maxX-minX,0.001)
        -- dimensions.y is also the part-axis length used to place the collider
        -- center. The authored points already define the triangle height; changing
        -- this value here would move every handle while it is being dragged.
    else
        return false
    end
    definition.dimensions=dimensions
    local ok = pcall(function()
        tRigPhysicsModel.updateCollider(tRigPhysicsAuthoring.data,definition.id,definition)
    end)
    if not ok then return false end
    tRigPhysics = tRigPhysicsAuthoring.data
    tRigPhysicsAuthoring.draftSignature=nil
    tRigPhysicsAuthoring.dirty=true
    tRigPhysicsAuthoring.visualsDirty=true
    edit.moved=true
    return true
end

function finishRigPhysicsViewportEdit()
    local edit=tRigPhysicsViewportEdit
    if not edit then return end
    if edit.moved and tRigPhysicsAuthoring then
        tRigPhysicsAuthoring.undo[#tRigPhysicsAuthoring.undo+1]={
            data=edit.before,descriptionKey='swl_history_rig_physics_update'}
        tRigPhysicsAuthoring.redo={}
    end
    tRigPhysicsViewportEdit=nil
    bEnableMoveWorld=true
    updateRigPhysicsViewportHandles()
end

local function rotateArticulatedHighlightPoint(point, rotation)
    local x,y,z = point.x,point.y,point.z
    local qx,qy,qz,qw = rotation.x or 0,rotation.y or 0,rotation.z or 0,rotation.w or 1
    local tx = 2 * (qy*z - qz*y)
    local ty = 2 * (qz*x - qx*z)
    local tz = 2 * (qx*y - qy*x)
    return {
        x=x + qw*tx + (qy*tz - qz*ty),
        y=y + qw*ty + (qz*tx - qx*tz),
        z=z + qw*tz + (qx*ty - qy*tx),
    }
end

local function articulatedPartHighlightVertices(target, targets)
    local bounds = target and target.bounds or nil
    if not bounds then
        local size = target and target.size or {x=1,y=1,z=1}
        bounds = {
            minX=-(size.x or 1)*0.5,maxX=(size.x or 1)*0.5,
            minY=-(size.y or 1)*0.5,maxY=(size.y or 1)*0.5,
            minZ=-(size.z or 1)*0.5,maxZ=(size.z or 1)*0.5,
        }
    end
    local localCorners = {
        {x=bounds.minX,y=bounds.minY,z=bounds.maxZ},
        {x=bounds.minX,y=bounds.maxY,z=bounds.maxZ},
        {x=bounds.maxX,y=bounds.maxY,z=bounds.maxZ},
        {x=bounds.maxX,y=bounds.minY,z=bounds.maxZ},
        {x=bounds.minX,y=bounds.minY,z=bounds.minZ},
        {x=bounds.minX,y=bounds.maxY,z=bounds.minZ},
        {x=bounds.maxX,y=bounds.maxY,z=bounds.minZ},
        {x=bounds.maxX,y=bounds.minY,z=bounds.minZ},
    }
    local function transformPoint(point, current, visited)
        if not current then return point end
        visited = visited or {}
        if visited[current.id] then return point end
        visited[current.id] = true
        local pivot = current.pivot or {x=0,y=0,z=0}
        local rotation = current.rotation or {x=0,y=0,z=0,w=1}
        local relative = {
            x=point.x-(pivot.x or 0), y=point.y-(pivot.y or 0),
            z=point.z-(pivot.z or 0),
        }
        local rotated = rotateArticulatedHighlightPoint(relative,rotation)
        local transformed = {
            x=rotated.x+(pivot.x or 0), y=rotated.y+(pivot.y or 0),
            z=rotated.z+(pivot.z or 0),
        }
        if current.parentId and current.parentId ~= 0 and targets and targets.parts then
            for _, parent in ipairs(targets.parts) do
                if parent.id == current.parentId then
                    return transformPoint(transformed,parent,visited)
                end
            end
        end
        return transformed
    end
    local corners = {}
    for index, point in ipairs(localCorners) do
        corners[index] = transformPoint(point,target)
    end
    local faces = {
        {1,2,3},{1,3,4},{8,7,6},{8,6,5},
        {5,6,2},{5,2,1},{4,3,7},{4,7,8},
        {2,6,7},{2,7,3},{5,1,4},{5,4,8},
    }
    local vertices = {}
    local isSprite = bSpriteBackedObject == true
    for _, face in ipairs(faces) do
        for _, index in ipairs(face) do
            local point = corners[index]
            vertices[#vertices+1] = point.x
            vertices[#vertices+1] = point.y
            if not isSprite then vertices[#vertices+1] = point.z end
        end
        for index = #face,1,-1 do
            local point = corners[face[index]]
            vertices[#vertices+1] = point.x
            vertices[#vertices+1] = point.y
            if not isSprite then vertices[#vertices+1] = point.z end
        end
    end
    return vertices
end

local function syncArticulatedMeshPartHighlightTransform()
    if not bSpriteBackedObject or not tMesh or not tRigPhysicsArticulatedPartHighlight then return end
    local position = tMesh:getPos() or {}
    local angle = tMesh:getAngle() or {}
    local scaleValue = tMesh:getScale() or {}
    tRigPhysicsArticulatedPartHighlight:setPos(position.x or 0,position.y or 0,position.z or 0)
    tRigPhysicsArticulatedPartHighlight:setAngle(0,0,angle.z or 0)
    tRigPhysicsArticulatedPartHighlight:setScale(scaleValue.x or 1,scaleValue.y or 1,1)
end

local function updateArticulatedMeshPartHighlight(targets)
    local authoring = tRigPhysicsAuthoring
    local draft = authoring and authoring.draft
    if not authoring or authoring.highlightTarget == false then
        destroyArticulatedMeshPartHighlight()
        return
    end
    local target = draft and draft.targetKind == 'part' and targets and targets.parts and
        targets.parts[draft.targetIndex] or nil
    if not target then
        destroyArticulatedMeshPartHighlight()
        return
    end
    if tRigPhysicsArticulatedPartHighlightId == target.id and tRigPhysicsArticulatedPartHighlight then
        syncArticulatedMeshPartHighlightTransform()
        tRigPhysicsArticulatedPartHighlight.visible = true
        return
    end
    destroyArticulatedMeshPartHighlight()
    articulatedPartHighlightGeneration = articulatedPartHighlightGeneration + 1
    local object = shape:new(bSpriteBackedObject and '2dw' or '3d',0,0,0)
    local name = 'rig_physics_articulated_part_highlight_' .. articulatedPartHighlightGeneration
    if not object:create(articulatedPartHighlightVertices(target,targets),nil,name) then
        pcall(function() object:destroy() end)
        return
    end
    object:setPos(0,0,0)
    object:setColor(1,0.55,0.05,0.28)
    object.alwaysRender = true
    object.alwaysOnTop = true
    object.alwaysOnTopPriority = 3
    object.visible = true
    tRigPhysicsArticulatedPartHighlight = object
    tRigPhysicsArticulatedPartHighlightId = target.id
    syncArticulatedMeshPartHighlightTransform()
end

function updateSkeletalRigPhysicsTargetHighlight(targets)
    if not tHighLightPoint then return end
    if ensurePhysicsEditorState().activeWorktree ~= 'rig_physics_skeletal_mesh' or
        not tRigPhysicsAuthoring or tRigPhysicsAuthoring.highlightTarget == false then
        tHighLightPoint.visible = false
        return
    end
    local draft = tRigPhysicsAuthoring.draft
    local targetList = draft and targets and targets[draft.targetKind] or nil
    local target = targetList and targetList[draft.targetIndex] or nil
    if not target then
        tHighLightPoint.visible = false
        tRigPhysicsTargetHighlightSignature = nil
        return
    end
    local point = target.head or {x=target.x or 0,y=target.y or 0,z=target.z or 0}
    local meshPosition = tMesh and tMesh:getPos() or {}
    local position = {
        x=(point.x or 0)+(meshPosition.x or 0),
        y=(point.y or 0)+(meshPosition.y or 0),
        z=(point.z or 0)+(meshPosition.z or 0),
    }
    local signature = table.concat({tostring(draft.targetKind),tostring(target.id or target.boneId or ''),
        string.format('%.7g',position.x),string.format('%.7g',position.y),
        string.format('%.7g',position.z)},'|')
    if signature ~= tRigPhysicsTargetHighlightSignature then
        tHighLightPoint:setPos(position.x,position.y,position.z)
        tRigPhysicsTargetHighlightSignature = signature
    end
    tHighLightPoint.visible = true
end

function alphaPatternVisible()
    return tex_alpha_pattern ~= nil and tex_alpha_pattern.visible == true
end

function setAlphaPatternVisible(visible)
    if tex_alpha_pattern then tex_alpha_pattern.visible = visible == true end
end

do
    local lastAlphaPattern, lastAlphaPatternX, lastAlphaPatternY

    function updateAlphaPatternPosition()
        if not tex_alpha_pattern or not camera2d then
            lastAlphaPattern, lastAlphaPatternX, lastAlphaPatternY = nil, nil, nil
            return
        end

        local cameraX, cameraY = camera2d.x, camera2d.y
        if lastAlphaPattern == tex_alpha_pattern and
            cameraX == lastAlphaPatternX and cameraY == lastAlphaPatternY then
            return
        end

        tex_alpha_pattern:setPos(cameraX, cameraY)
        lastAlphaPattern = tex_alpha_pattern
        lastAlphaPatternX, lastAlphaPatternY = cameraX, cameraY
    end
end

function ensurePhysicsEditorState()
    if type(tPhysicsEditorState) ~= 'table' then
        tPhysicsEditorState = {
            assetKind = 'unknown',
            activeWorktree = 'legacy_physics',
            editTarget = nil,
            presentationContext = 'editor_2d',
            capabilities = {},
        }
    end
    if type(tPhysicsEditorState.capabilities) ~= 'table' then
        tPhysicsEditorState.capabilities = {}
    end
    return tPhysicsEditorState
end

function physicsEditorSafeCount(methodName)
    if not tMesh or type(tMesh[methodName]) ~= 'function' then return 0 end
    local ok, count = dpCall(function() return tMesh[methodName](tMesh) end)
    if not ok then return 0 end
    return tonumber(count) or 0
end

function physicsEditorRefreshCapabilities()
    local state = ensurePhysicsEditorState()
    local path = tostring(sLastEditorFileName or '')
    local lowerPath = path:lower()
    local isSprite = bSpriteBackedObject == true or lowerPath:match('%.spt$') ~= nil
    local isMesh = bIs3d == true or lowerPath:match('%.msh$') ~= nil
    local hasAsset = tMesh ~= nil and path ~= ''
    local skeletalCount = isSprite and 0 or physicsEditorSafeCount('getTotalSkeletalAnimations')
    local articulatedCount = physicsEditorSafeCount('getTotalArticulatedParts')
    local boneCount = tRigPhysicsTargetCatalog and #(tRigPhysicsTargetCatalog.bones or {}) or 0

    state.assetKind = 'unknown'
    if hasAsset and isSprite then
        state.assetKind = articulatedCount > 0 and 'articulated_sprite' or 'sprite'
    elseif hasAsset then
        state.assetKind = (skeletalCount > 0 or boneCount > 0) and 'skeletal_mesh' or
            (articulatedCount > 0 and 'articulated_mesh' or 'mesh')
    end

    state.editTarget = isSprite and 'legacy_2d' or (hasAsset and 'legacy_3d' or nil)
    state.presentationContext = isSprite and 'editor_2d' or 'editor_3d'
    state.capabilities = {
        legacy_physics = hasAsset,
        render_bounds = hasAsset and (lowerPath:match('%.spt$') ~= nil or lowerPath:match('%.msh$') ~= nil),
        box2d_simulation = hasAsset and (isSprite or isMesh) and type(tInfoPhysics) == 'table'
            and #tInfoPhysics > 0,
        rig_physics_skeletal_mesh = hasAsset and not isSprite and tRigPhysics ~= nil and boneCount > 0,
        rig_physics_articulated_mesh = hasAsset and not isSprite and tRigPhysics ~= nil and articulatedCount > 0,
        rig_physics_articulated_sprite = hasAsset and isSprite and tRigPhysics ~= nil and articulatedCount > 0,
        box2d_rig_2_5d = hasAsset and not isSprite and tRigPhysics ~= nil and
            #(tRigPhysics.colliders or {}) > 0 and (skeletalCount > 0 or articulatedCount > 0)
            and type(box2d) == 'table' and type(tRigPhysicsRuntimeModule) == 'table',
        box2d_rig_sprite = hasAsset and isSprite and tRigPhysics ~= nil and
            articulatedCount > 0
            and type(box2d) == 'table' and type(tRigPhysicsRuntimeModule) == 'table',
        bullet3d_simulation = false,
    }
    return state
end

function physicsEditorWorktreeDefinitions()
    return {
        {key='legacy_physics', label=tLang.L('physics_worktree_physics_edit'), capability='legacy_physics', ready=true},
        {key='render_bounds', label=tLang.L('physics_worktree_render_bounds'), capability='render_bounds', ready=true},
        {key='box2d_simulation', label=tLang.L('physics_worktree_box2d_simulation'), capability='box2d_simulation', ready=true},
        {key='rig_physics_skeletal_mesh', label=tLang.L('physics_worktree_rig_physics_skeletal_mesh'), capability='rig_physics_skeletal_mesh', ready=true},
        {key='rig_physics_articulated_mesh', label=tLang.L('physics_worktree_rig_physics_articulated_mesh'), capability='rig_physics_articulated_mesh', ready=true},
        {key='rig_physics_articulated_sprite', label=tLang.L('physics_worktree_rig_physics_articulated_sprite'), capability='rig_physics_articulated_sprite', ready=true},
        {key='box2d_rig_2_5d', label=tLang.L('physics_worktree_box2d_rig_2_5d'), capability='box2d_rig_2_5d', ready=true},
        {key='box2d_rig_sprite', label=tLang.L('physics_worktree_box2d_rig_sprite'), capability='box2d_rig_sprite', ready=true},
        {key='bullet3d_simulation', label=tLang.L('physics_worktree_bullet3d_simulation'), capability='bullet3d_simulation', ready=false},
    }
end

function physicsEditorWorktreeEnabled(definition)
    local state = ensurePhysicsEditorState()
    return definition.ready == true and state.capabilities[definition.capability] == true
end

function physicsEditorRigSimulationActive()
    local key = ensurePhysicsEditorState().activeWorktree
    return key == 'box2d_rig_2_5d' or key == 'box2d_rig_sprite'
end

function setPhysicsEditorVisualVisibility(visible)
    if not visible and tHighLightPoint then tHighLightPoint.visible = false end
    if not tInfoPhysics then return end
    if not visible and tInfoPhysics.highLightPoint then
        tInfoPhysics:highLightPoint(nil)
    end
    for i=1,#tInfoPhysics do
        local physics = tInfoPhysics[i]
        physics.bEditorVisible = visible == true
        syncPhysicsEditorVisibility(physics)
    end
    if visible and tInfoPhysics.updateCircles then
        tInfoPhysics:updateCircles()
    end
end

function setPhysicsEditorReferenceMarkersVisible(visible)
    if tAABBCenterMarker then
        tAABBCenterMarker.visible = visible == true
    end
end

function setPhysicsEditorWorktree(key)
    local state = ensurePhysicsEditorState()
    local selected = nil
    for _,definition in ipairs(physicsEditorWorktreeDefinitions()) do
        if definition.key == key then
            selected = definition
            break
        end
    end
    if not selected or not physicsEditorWorktreeEnabled(selected) then return false end
    if key == 'render_bounds' and not loadRenderBoundsEditor() then return false end
    if state.activeWorktree == key then return true end

    if tRigPhysicsOffsetDrag then
        tRigPhysicsEditor.finishOffsetViewportEdit(tRigPhysicsAuthoring,{
            commitLive=commitArticulatedRigPhysicsLiveEdit},tRigPhysicsOffsetDrag.moved)
        tRigPhysicsOffsetDrag=nil
        bEnableMoveWorld=true
    end

    if tPhysicSimulate or tRigPhysicsRuntime then
        stopPhysicsSimulation()
    end
    if key == 'rig_physics_skeletal_mesh' or key == 'rig_physics_articulated_mesh' or
        key == 'rig_physics_articulated_sprite' then
        stopPhysicsEditorAssetAnimations(tMesh)
    end
    setPhysicsEditorVisualVisibility(false)
    if tRigPhysicsAuthoring then
        tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,false)
    end
    setRigPhysicsSkeletonVisualVisibility(false)
    if key ~= 'rig_physics_articulated_mesh' and key ~= 'rig_physics_articulated_sprite' then
        destroyArticulatedMeshPartHighlight()
    end
    if key ~= 'rig_physics_articulated_sprite' then
        destroyRigPhysicsViewportHandles()
    end
    setPhysicsEditorReferenceMarkersVisible(false)
    if tRenderBoundsVisual then tRenderBoundsVisual.visible = false end
    for _,handle in ipairs(tRenderBoundsHandles or {}) do handle.visible = false end
    state.activeWorktree = key
    if (key == 'rig_physics_skeletal_mesh' or key == 'rig_physics_articulated_mesh' or
        key == 'rig_physics_articulated_sprite') and
        tRigPhysicsAuthoring then
        tRigPhysicsAuthoring.visualsDirty = true
    end
    if key == 'rig_physics_skeletal_mesh' then
        tRigPhysicsSkeletonVisualsDirty = true
    end
    if key == 'legacy_physics' then
        setPhysicsEditorVisualVisibility(true)
        setPhysicsEditorReferenceMarkersVisible(true)
    elseif key == 'render_bounds' then
        updateRenderBoundsVisual()
    elseif key == 'box2d_simulation' then
        startBox2dSimulation()
    elseif key == 'rig_physics_skeletal_mesh' then
        tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,true)
        setRigPhysicsSkeletonVisualVisibility(true)
    elseif key == 'rig_physics_articulated_mesh' then
        tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,true)
    elseif key == 'rig_physics_articulated_sprite' then
        tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,true)
    elseif key == 'box2d_rig_2_5d' then
        startRigPhysicsSimulation()
    elseif key == 'box2d_rig_sprite' then
        startRigPhysicsSimulation()
    end
    return true
end

function showPhysicsEditorWorktreeShell(content)
    local state = ensurePhysicsEditorState()
    tImGui.Separator()
    for _,definition in ipairs(physicsEditorWorktreeDefinitions()) do
        local enabled = physicsEditorWorktreeEnabled(definition)
        local selected = state.activeWorktree == definition.key
        tImGui.SetNextItemOpen(selected, tImGui.Flags('ImGuiCond_Always'))
        tImGui.BeginDisabled(not enabled)
        local isOpen = tImGui.TreeNodeEx(definition.label, 0,
            '##physicsWorktree_' .. definition.key)
        tImGui.EndDisabled()
        if enabled and tImGui.IsItemClicked() and not selected then
            setPhysicsEditorWorktree(definition.key)
        end
        if isOpen then
            if selected then
                if definition.key == 'legacy_physics' and content then
                    content()
                elseif definition.key == 'render_bounds' then
                    showRenderBoundsWorktree()
                elseif definition.key == 'box2d_simulation' then
                    showBox2dSimulationWorktree()
                elseif definition.key == 'rig_physics_skeletal_mesh' then
                    showSkeletalRigPhysicsWorktree()
                elseif definition.key == 'rig_physics_articulated_mesh' then
                    showArticulatedMeshRigPhysicsWorktree(false)
                elseif definition.key == 'rig_physics_articulated_sprite' then
                    showArticulatedMeshRigPhysicsWorktree(true)
                elseif definition.key == 'box2d_rig_2_5d' or definition.key == 'box2d_rig_sprite' then
                    showBox2dRig2d5Worktree()
                else
                    tImGui.TextDisabled(tLang.L('physics_worktree_pending'))
                end
            else
                tImGui.TextDisabled(tLang.L('physics_worktree_select'))
            end
            tImGui.TreePop()
        end
        if not enabled then
            tImGui.TextDisabled(definition.ready and tLang.L('physics_worktree_unavailable')
                or tLang.L('physics_worktree_pending'))
        end
    end
    tImGui.Separator()
end

function onInitScene()
    tRigPhysicsRuntimeModule = nil
    tRigPhysicsProjectionModule = nil
    tRigPhysicsModuleLoadError = nil
    local okRuntime, runtimeModule = dpCall(function() return require "rig_physics_runtime" end)
    if okRuntime then
        tRigPhysicsRuntimeModule = runtimeModule
    else
        tRigPhysicsModuleLoadError = runtimeModule
    end
    local okProjection, projectionModule = dpCall(function() return require "rig_physics_runtime_projection" end)
    if okProjection then
        tRigPhysicsProjectionModule = projectionModule
    elseif not tRigPhysicsModuleLoadError then
        tRigPhysicsModuleLoadError = projectionModule
    end
    camera2d		     = mbm.getCamera("2d")
    camera2d:setPos(-150,0)
    camera3d             = mbm.getCamera("3d")
    tCam3d               = {azimuth=0, elevation=0.4, distance=600, fx=0, fy=0, fz=0}
    lastMouse3d          = {x=0, y=0}
    cameraMousePan       = {active=false, x=0, y=0}
    cameraMove           = {forward=0, right=0, vertical=0}
    tLineCenterX         = line:new("2dw",0,0,50)
    tLineCenterY         = line:new("2dw",0,0,50)
    bEnableMoveWorld     = true
    tColorBackGround     = {r=0,g=0,b=0}
    bShowOrigin          = false
    bUseSolidColorBackGround = true
    tMesh                = nil
    tInfoPhysics         = nil
    tRenderBoundsDebug   = nil
    tRenderBounds        = nil
    tRenderBoundsPath    = nil
    tRenderBoundsDirty   = false
    tRenderBoundsSource  = nil
    tRenderBoundsVisual  = nil
    tRenderBoundsHandles = {}
    tRenderBoundsDragging = nil
    bShowEditPhysics     = false
    bIs3d                = false
    bSpriteBackedObject  = false
    scale                = 1
    tSimulate            = {}
    tRigPhysics          = nil
    tRigPhysicsLoadError = nil
    tRigPhysicsBoneMetadata = {}
    tRigPhysicsAuthoring = tRigPhysicsEditor.newState()
    tRigPhysicsArticulatedPartHighlight = nil
    tRigPhysicsArticulatedPartHighlightId = nil
    tRigPhysicsViewportHandles = {}
    tRigPhysicsViewportGeometry = nil
    tRigPhysicsViewportEdit = nil
    tRigPhysicsOffsetDrag = nil
    tRigPhysicsTargetMeshDebug = nil
    tRigPhysicsTargetCatalog = nil
    tRigPhysicsSkeletonVisuals = {joints={},links={},jointsByIndex={},linksByIndex={},
        selectedBoneIndex=nil,transform=nil}
    tRigPhysicsSkeletonVisualsDirty = true
    tRigPhysicsSkeletonVisualsTransform = nil
    tRigPhysicsSkeletonVisualGeneration = 0
    tRigPhysicsBonePickPressed = false
    keyShiftPressed = false
    tRigPhysicsRuntime   = nil
    tRigSimulationValidationIssues = {}
    tRigSimulation       = nil
    tBox2dSimulation     = nil
    tBox2dSimulationOptions = {
        kindIndex = 1,
        clipIndex = 1,
        facingMode = 'front',
        rectangle = {width=100,height=100},
        circle = {width=100,height=100},
        triangle = {width=100,height=100},
        asset = {scale=1},
    }
    tRigSimulationOptions = {
        clipIndex=1,
        transform={x=0,y=0,z=0,rotationZ=0,visualY=0,facing=1,facingMode='front'},
    }
    tRigSimulationOptions.addKindIndex = 1
    tRigSimulationOptions.rectangle = {width=100,height=100}
    tRigSimulationOptions.circle = {width=100,height=100}
    tRigSimulationOptions.triangle = {width=100,height=100}
    tRigSimulationOptions.cube = {width=100,height=100,depth=100}
    tRigSimulationOptions.selectedColliderIndex = 1
    tRigSimulationPointer = {
        active=false,moved=false,dragging=false,draggingMesh=false,
        x=0,y=0,meshOffsetX=0,meshOffsetY=0,
    }
    tMouseJoint          = nil --point to mouse joint when created
    tMeshJoint           = nil --point to mesh that we have selected (clicked)
    tJoint =
    {
        name                = 'mouse',
        target              = {x=0,y=0}, -- updated in the moment that we click on object and keep clicked
        maxForce            = 0,         -- updated according to mass
        frequencyHz         = 30.0,
        dampingRatio        = 0.7,
        collideConnected    = false,
    }
    tLineCenterX:add({-9999999,0, 9999999,0})
    tLineCenterY:add({0,-9999999, 0,9999999})
    tLineCenterX:setColor(1,0,0)
    tLineCenterY:setColor(0,1,0)
    tLineCenterX.visible = bShowOrigin
    tLineCenterY.visible = bShowOrigin
    vec_a = vec2:new()
    vec_b = vec2:new()
    vector_aux = vec2:new()
    tHighLightPoint = nil

    tUtil.sMessageOverlay= 'Welcome to Physic Editor!\n\nFirst add an existent Mesh / sprite!'
    tUtil.bRightSide = true
    local sTextureFileName = tUtil.createAlphaPattern(1024,768,32,{r=240,g=240,b=240},{r=125,g=125,b=125})
    if sTextureFileName ~= nil then
        local iW, iH      = mbm.getSizeScreen()
        tex_alpha_pattern  = texture:new('2dw')
        tex_alpha_pattern:load(sTextureFileName)
        tex_alpha_pattern:setSize(iW, iH)
        tex_alpha_pattern.z       = 99
        tex_alpha_pattern.visible = false
     else
        print('Could not create the alpha pattern!')
     end

     sLastEditorFileName = ''

     tWindowsTitle        = {title_edit_physics = "title_edit_physics"}
     tPhysicsOptions      = {
        iIndexPrimitiveType = 1,
        iPrimitivesRectangle  = 2,
        iPrimitivesCircle  = 5,
        iConvexPolyhedronPoints = 8
        }
    tPhysicsEditorState = {
        assetKind = 'unknown',
        activeWorktree = 'legacy_physics',
        editTarget = nil,
        presentationContext = 'editor_2d',
        capabilities = {},
    }
    physicsEditorRefreshCapabilities()
end

function rigPhysicsFromEmbedded(raw)
    if type(raw) ~= 'table' then return nil, 'embedded physics rig is not a table' end
    local data = tRigPhysicsModel.new()
    data.colliders = tRigPhysicsModel.copy(raw.colliders or {})
    local nextId = 1
    for _, collider in ipairs(data.colliders) do
        local numericId = type(collider.id) == 'string' and collider.id:match('^collider_(%d+)$') or nil
        numericId = tonumber(numericId)
        if numericId and numericId >= nextId then nextId = numericId + 1 end
    end
    data.nextColliderId = nextId
    local valid, errorMessage = dpCall(function() return tRigPhysicsModel.validate(data) end)
    if not valid then return nil, errorMessage end
    return data
end

function loadRigPhysicsDefinition(path)
    tRigPhysics = nil
    tRigPhysicsLoadError = nil
    if not path or path == '' or not path:lower():match('%.msh$') and
        not path:lower():match('%.spt$') then return end
    if not meshDebug or type(meshDebug.new) ~= 'function' then
        tRigPhysicsLoadError = 'meshDebug is unavailable to read PHYSICS_RIG'
        return
    end
    local ok, debugMesh = dpCall(function()
        local value = meshDebug:new()
        if not value:load(path) then return nil end
        return value
    end)
    if not ok or not debugMesh then
        tRigPhysicsLoadError = debugMesh or 'could not load mesh for PHYSICS_RIG'
        return
    end
    local okRig, rawRig = dpCall(function() return debugMesh:getPhysicsRig() end)
    if not okRig then
        tRigPhysicsLoadError = rawRig
        return
    end
    if rawRig == nil then
        tRigPhysics = tRigPhysicsModel.new()
        return
    end
    local loaded, loadError = rigPhysicsFromEmbedded(rawRig)
    if loaded then
        tRigPhysics = loaded
    else
        tRigPhysicsLoadError = loadError
    end
end

function loadRigPhysicsTargetCatalog(path)
    tRigPhysicsTargetMeshDebug = nil
    tRigPhysicsTargetCatalog = nil
    if not path or path == '' or (not path:lower():match('%.msh$') and
        not path:lower():match('%.spt$')) or
        not meshDebug or type(meshDebug.new) ~= 'function' then
        return
    end
    local ok, debugMesh = dpCall(function()
        local value = meshDebug:new()
        if not value:load(path) then return nil end
        return value
    end)
    if ok and debugMesh then
        tRigPhysicsTargetMeshDebug = debugMesh
        local okBounds, renderBounds = dpCall(function()
            return debugMesh:getRenderBounds()
        end)
        if okBounds and type(renderBounds) == 'table' and type(renderBounds.min) == 'table' and
            type(renderBounds.max) == 'table' then
            tRigPhysicsTargetCatalog = {meshExtent=math.max(
                (renderBounds.max.x or 0)-(renderBounds.min.x or 0),
                (renderBounds.max.y or 0)-(renderBounds.min.y or 0),
                (renderBounds.max.z or 0)-(renderBounds.min.z or 0),0.001)}
        end
        local okBindReport, bindReport = dpCall(function()
            return debugMesh:getSkeletonBindReport(false)
        end)
        local bones = okBindReport and tRigPhysicsTargets.bonesFromBindReport(bindReport) or {}
        local targets = tRigPhysicsTargets.collect(debugMesh,bones)
        if tRigPhysicsTargetCatalog then targets.meshExtent=tRigPhysicsTargetCatalog.meshExtent end
        tRigPhysicsTargetCatalog = targets
        tRigPhysicsTargets.updatePartTransforms(tRigPhysicsTargetCatalog,tMesh)
        tRigPhysicsSkeletonVisualsDirty = true
    end
end

function loadRigPhysicsBoneMetadata(path)
    tRigPhysicsBoneMetadata = {}
    if not path or path == '' or not path:lower():match('%.msh$') or
        not meshDebug or type(meshDebug.new) ~= 'function' then
        return
    end
    local okDebug, debugMesh = dpCall(function()
        local value = meshDebug:new()
        if not value:load(path) then
            return nil
        end
        return value
    end)
    if not okDebug or not debugMesh then return end

    local okReport, report = dpCall(function() return debugMesh:getSkeletonBindReport(false) end)
    if okReport and type(report) == 'table' and type(report.bones) == 'table' then
        for _, bone in ipairs(report.bones) do
            if bone.boneId ~= nil and type(bone.tailOffset) == 'table' then
                tRigPhysicsBoneMetadata[tostring(bone.boneId)] = {
                    tailOffset=tRigPhysicsModel.copy(bone.tailOffset),
                }
            end
        end
    end
    -- meshDebug userdata has no destroy method; dropping the local releases it by GC.
    debugMesh = nil
end

function destroySimulationBody(world, body)
    if not world or not body then return end
    world:destroyBody(body)
    if body.destroy then body:destroy() end
end

function stopBox2dSimulation()
    local simulation = tBox2dSimulation
    if tPhysicSimulate then
        for i=1,#tSimulate do
            destroySimulationBody(tPhysicSimulate,tSimulate[i])
        end
    end
    tPhysicSimulate = nil
    tSimulate = {}
    tBox2dSimulation = nil
    tMouseJoint = nil
    tMeshJoint = nil
    if simulation and simulation.camera3d then
        local camera = simulation.camera3d
        tCam3d.azimuth = camera.azimuth
        tCam3d.elevation = camera.elevation
        tCam3d.distance = camera.distance
        tCam3d.fx = camera.fx
        tCam3d.fy = camera.fy
        tCam3d.fz = camera.fz
        applyCam3d(tCam3d)
    end
    if simulation and simulation.camera2d then
        camera2d:setPos(simulation.camera2d.x,simulation.camera2d.y)
    elseif simulation then
        camera2d:setPos(0,0)
    end
end

function stopPhysicsSimulation()
    local hadRigSimulation = tRigSimulation ~= nil
    local articulatedClip = tRigSimulation and tRigSimulation.animationKind == 'articulated' and
        tRigSimulation.clipName or nil
    if tRigSimulationPointer then
        tRigSimulationPointer.active = false
        tRigSimulationPointer.dragging = false
        tRigSimulationPointer.draggingMesh = false
    end
    local initialMeshPosition = tRigSimulation and tRigSimulation.meshInitialPosition
    local initialMeshAngle = tRigSimulation and tRigSimulation.meshInitialAngle
    if initialMeshPosition and tMesh then
        tMesh:setPos(initialMeshPosition.x,initialMeshPosition.y,initialMeshPosition.z)
    end
    if initialMeshAngle and tMesh then
        tMesh:setAngle(initialMeshAngle.x,initialMeshAngle.y,initialMeshAngle.z)
    end
    if tRigPhysicsRuntime then
        local ok, errorMessage = dpCall(function()
            tRigPhysicsRuntime:destroy()
        end)
        if not ok then print('[physic_editor] failed to destroy rig runtime: ' .. tostring(errorMessage)) end
        tRigPhysicsRuntime = nil
    end

    if tRigSimulation and tRigSimulation.nativeAttached and tPhysicSimulate and tMesh then
        local ok, detached = dpCall(function()
            return tPhysicSimulate:detachRigPhysics(tMesh)
        end)
        if not ok or detached == false then
            print('[physic_editor] failed to detach native rig physics')
        end
        tRigSimulation.nativeAttached = nil
    end

    stopBox2dSimulation()
    tRigSimulation = nil
    if tMesh and tMesh.stopSkeletalAnimation then
        tMesh:stopSkeletalAnimation()
    end
    if tMesh and articulatedClip and tMesh.disableArticulatedAnimation then
        tMesh:disableArticulatedAnimation(articulatedClip)
    end
    if hadRigSimulation then syncRigSimulationTransformOptionsFromMesh() end
end

function getBox2dSimulationSelectedKind()
    local kinds = {'rectangle','circle','triangle','asset'}
    return kinds[tBox2dSimulationOptions.kindIndex] or kinds[1]
end

function box2dSimulationViewportCenter()
    if tBox2dSimulation and tBox2dSimulation.is3d then
        local screenW,screenH = mbm.getSizeScreen()
        local centerX,centerY = box2dSimulationScreenToWorld(screenW * 0.5,screenH * 0.5)
        if centerX and centerY then return centerX,centerY end
        local focus = tBox2dSimulation.cameraFocus or {}
        return focus.x or 0,focus.y or 0
    end
    local screenW,screenH = mbm.getSizeScreen()
    return mbm.to2dw(screenW * 0.5,screenH * 0.5)
end

function box2dSimulationScreenToWorld(screenX,screenY)
    if not tBox2dSimulation or not tBox2dSimulation.is3d then
        return mbm.to2dw(screenX,screenY)
    end
    local ok,ox,oy,oz,dx,dy,dz = dpCall(mbm.getPickRay,screenX,screenY)
    if not ok or not ox or not oy or not oz or not dx or not dy or not dz or
        math.abs(dz) < 0.000001 then
        return nil
    end
    local distance = ((tBox2dSimulation.z or 0) - oz) / dz
    if distance < 0 then return nil end
    return ox + dx * distance,oy + dy * distance
end

function box2dSimulationAnimationClips()
    local cache = tBox2dSimulationOptions.animationClipCache
    local clips = cache and cache.mesh == tMesh and cache.clips or nil
    if not clips then
        clips = {}
        if not tMesh then return clips,{} end

        if not bSpriteBackedObject and type(tMesh.getTotalSkeletalAnimations) == 'function' and
            type(tMesh.getSkeletalAnimationName) == 'function' then
            local total = tonumber(tMesh:getTotalSkeletalAnimations()) or 0
            for index=1,total do
                local name = tMesh:getSkeletalAnimationName(index) or ('Clip ' .. tostring(index))
                clips[#clips + 1] = {kind='skeletal',name=name}
            end
        end
        if type(tMesh.getTotalArticulatedAnimations) == 'function' and
            type(tMesh.getArticulatedAnimationName) == 'function' then
            local total = tonumber(tMesh:getTotalArticulatedAnimations()) or 0
            for index=1,total do
                local name = tMesh:getArticulatedAnimationName(index) or ('Clip ' .. tostring(index))
                clips[#clips + 1] = {kind='articulated',name=name}
            end
        end
        tBox2dSimulationOptions.animationClipCache = {mesh=tMesh,clips=clips}
    end
    local labels = {}
    for index,clip in ipairs(clips) do
        local typeKey = clip.kind == 'skeletal' and 'mesh_debug_skeletal_animation'
            or 'articulated_animation'
        labels[index] = tLang.L(typeKey) .. ': ' .. clip.name
    end
    return clips,labels
end

function box2dSimulationSelectedClip(clips)
    if not clips then clips = box2dSimulationAnimationClips() end
    local clipCount = #clips
    if clipCount == 0 then
        tBox2dSimulationOptions.clipIndex = 1
        return nil
    end
    local clipIndex = math.tointeger(tonumber(tBox2dSimulationOptions.clipIndex) or 1) or 1
    if clipIndex < 1 or clipIndex > clipCount then clipIndex = 1 end
    tBox2dSimulationOptions.clipIndex = clipIndex
    return clips[clipIndex]
end

function box2dSimulationPlayClipOnObject(object,clip)
    if not object or not clip then return false end
    if clip.kind == 'articulated' then
        if type(object.playArticulatedAnimation) ~= 'function' then return false end
        return object:playArticulatedAnimation(clip.name)
    end
    if clip.kind == 'skeletal' then
        if type(object.playSkeletalAnimation) ~= 'function' then return false end
        return object:playSkeletalAnimation(clip.name)
    end
    return false
end

function box2dSimulationStartSelectedClip(object)
    local clip = box2dSimulationSelectedClip()
    if not clip then return nil end
    local ok,started = dpCall(function()
        return box2dSimulationPlayClipOnObject(object,clip)
    end)
    if not ok or not started then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_animation_failed'))
        return nil
    end
    return clip
end

function changeBox2dSimulationAnimation(clip)
    local simulation = tBox2dSimulation
    if not simulation or not simulation.object or not clip then return false end
    local object = simulation.object
    if simulation.clipKind == 'articulated' and simulation.clipName and
        (clip.kind ~= simulation.clipKind or clip.name ~= simulation.clipName) then
        dpCall(function() return object:disableArticulatedAnimation(simulation.clipName) end)
    elseif simulation.clipKind == 'skeletal' and clip.kind ~= simulation.clipKind then
        dpCall(function() return object:stopSkeletalAnimation() end)
    end
    local ok,started = dpCall(function()
        return box2dSimulationPlayClipOnObject(object,clip)
    end)
    if not ok or not started then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_animation_failed'))
        return false
    end
    simulation.clipKind = clip.kind
    simulation.clipName = clip.name
    simulation.animationPaused = false
    return true
end

function playBox2dSimulationAnimation()
    local simulation = tBox2dSimulation
    local clip = box2dSimulationSelectedClip()
    if not simulation or not simulation.object or not clip then return false end
    if simulation.animationPaused and simulation.clipKind == clip.kind and
        simulation.clipName == clip.name then
        local ok,resumed = dpCall(function()
            if clip.kind == 'articulated' then
                return simulation.object:resumeArticulatedAnimation(clip.name)
            end
            return simulation.object:resumeSkeletalAnimation()
        end)
        if ok and resumed then
            simulation.animationPaused = false
            return true
        end
    end
    return changeBox2dSimulationAnimation(clip)
end

function pauseBox2dSimulationAnimation()
    local simulation = tBox2dSimulation
    if not simulation or not simulation.object or not simulation.clipKind or not simulation.clipName then
        return false
    end
    local ok,paused = dpCall(function()
        if simulation.clipKind == 'articulated' then
            return simulation.object:pauseArticulatedAnimation(simulation.clipName)
        end
        return simulation.object:pauseSkeletalAnimation()
    end)
    if not ok or not paused then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_animation_failed'))
        return false
    end
    simulation.animationPaused = true
    return true
end

function resetBox2dSimulationAnimation()
    local clip = box2dSimulationSelectedClip()
    if not clip or not changeBox2dSimulationAnimation(clip) then return false end
    return pauseBox2dSimulationAnimation()
end

function setBox2dSimulationFacing(facingMode)
    if facingMode ~= 'front' and facingMode ~= 'left' and facingMode ~= 'right' and
        facingMode ~= 'back' then return false end
    tBox2dSimulationOptions.facingMode = facingMode
    local simulation = tBox2dSimulation
    if not simulation or not simulation.is3d or not simulation.object then return true end
    local angle = simulation.object:getAngle() or {}
    local x,y,z = rigSimulationMeshEuler(facingMode,angle.z or 0)
    simulation.object:setAngle(x,y,z)
    simulation.facingMode = facingMode
    local position = simulation.object:getPos() or {}
    local ok = dpCall(function()
        return tPhysicSimulate:setTransform(simulation.object,position.x or 0,
            position.y or 0,z)
    end)
    if not ok then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_world_failed'))
        return false
    end
    return true
end

function createBox2dSimulationSprite(x,y,initialScale)
    local meshDebugObject = meshDebug:new()
    if not meshDebugObject:load(sLastEditorFileName) then return nil end
    meshDebugObject:setPhysicsColliders(tInfoPhysics)
    local temporaryPath = tUtil.getTemporaryFilePath('.xxx')
    if not meshDebugObject:save(temporaryPath) then return nil end
    local simulationSprite = sprite:new('2dw',x,y)
    if not simulationSprite:load(temporaryPath) then
        simulationSprite:destroy()
        return nil
    end
    simulationSprite:setAnim(select(2,tMesh:getAnim()))
    local spriteScale = math.max(tonumber(initialScale) or 1,0.05)
    simulationSprite:setScale(spriteScale,spriteScale,spriteScale)
    return simulationSprite
end

function createBox2dSimulationMesh(x,y,z,initialScale)
    local meshDebugObject = meshDebug:new()
    if not meshDebugObject:load(sLastEditorFileName) then return nil end
    meshDebugObject:setPhysicsColliders(tInfoPhysics)
    local temporaryPath = tUtil.getTemporaryFilePath('.xxx')
    if not meshDebugObject:save(temporaryPath) then return nil end
    local simulationMesh = mesh:new('3d')
    if not simulationMesh:load(temporaryPath) then
        simulationMesh:destroy()
        return nil
    end
    simulationMesh:setAnim(select(2,tMesh:getAnim()))
    local sourceAngle = tMesh:getAngle() or {}
    local sourceScale = tMesh:getScale() or {}
    local factor = math.max(tonumber(initialScale) or 1,0.05)
    simulationMesh:setPos(x,y,z)
    -- Box2D uses XY colliders. Z depth and X/Y rotation stay out of the 2D simulation;
    -- rotation around Z maps to Box2D's angle.
    local angleX,angleY,angleZ = rigSimulationMeshEuler(
        tBox2dSimulationOptions.facingMode or 'front',sourceAngle.z or 0)
    simulationMesh:setAngle(angleX,angleY,angleZ)
    simulationMesh:setScale((sourceScale.x or 1) * factor,
        (sourceScale.y or 1) * factor,(sourceScale.z or 1) * factor)
    simulationMesh.alwaysRender = true
    return simulationMesh
end

function box2dSimulationCameraState()
    ensureCam3dState()
    return {azimuth=tCam3d.azimuth,elevation=tCam3d.elevation,distance=tCam3d.distance,
        fx=tCam3d.fx,fy=tCam3d.fy,fz=tCam3d.fz}
end

function createBox2dSimulationAsset(x,y,z,initialScale)
    if bSpriteBackedObject then
        return createBox2dSimulationSprite(x,y,initialScale)
    end
    return createBox2dSimulationMesh(x,y,z,initialScale)
end

function startBox2dSimulation()
    if not tMesh or (not bSpriteBackedObject and not bIs3d) or not tInfoPhysics or #tInfoPhysics == 0 then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_requires_physics'))
        return false
    end
    stopBox2dSimulation()

    local gravityX,gravityY = 0,-90.8
    local world = box2d:new(gravityX,gravityY,10,10,3,1)
    if not world then
        tUtil.showMessageWarn(tLang.L('box2d_simulation_world_failed'))
        return false
    end
    tPhysicSimulate = world

    local is3d = not bSpriteBackedObject
    local sourcePosition = is3d and (tMesh:getPos() or {}) or nil
    local simulationX = is3d and ((sourcePosition.x or 0) + 10000) or 100000
    local camera3dBefore = is3d and box2dSimulationCameraState() or nil
    tBox2dSimulation = {
        assetPath=sLastEditorFileName,is3d=is3d,camera3d=camera3dBefore,cameraX=simulationX,
        facingMode=tBox2dSimulationOptions.facingMode or 'front',
        camera2d=is3d and {x=camera2d.x,y=camera2d.y} or nil,
    }
    tSimulate = {}

    local simulationObject,ground,simulationCenterX,simulationCenterY,simulationCenterZ
    if is3d then
        simulationObject = createBox2dSimulationAsset(simulationX,sourcePosition.y or 0,
            sourcePosition.z or 0,1)
        if not simulationObject then
            stopBox2dSimulation()
            tUtil.showMessageWarn(tLang.L('box2d_simulation_asset_failed'))
            return false
        end

        local centerX,centerY,centerZ = simulationObject:getAABBCenter(true)
        local width,height,depth = simulationObject:getAABB(true)
        simulationCenterX = centerX or simulationX
        simulationCenterY = centerY or sourcePosition.y or 0
        simulationCenterZ = centerZ or sourcePosition.z or 0
        width,height,depth = math.abs(width or 300),math.abs(height or 300),math.abs(depth or 0)

        local cameraDistance = math.max(width,height,depth,300) * 3
        tBox2dSimulation.cameraFocus = {x=simulationCenterX,y=simulationCenterY,z=simulationCenterZ}
        tBox2dSimulation.cameraDistance = cameraDistance
        tBox2dSimulation.z = simulationCenterZ
        tCam3d.fx,tCam3d.fy,tCam3d.fz = simulationCenterX,simulationCenterY,simulationCenterZ
        tCam3d.distance = cameraDistance
        tCam3d.azimuth,tCam3d.elevation = 0,0
        applyCam3d(tCam3d)

        local groundHeight = math.max(height * 0.12,30)
        local groundWidth = math.max(width * 3,1500)
        local groundY = simulationCenterY - height * 0.5 - groundHeight * 0.5
        ground = shape:new('3d',simulationCenterX,groundY,simulationCenterZ)
        ground:create('rectangle',groundWidth,groundHeight)
        ground:setColor(0.35,0.35,0.35,0.35)
        ground.alwaysOnTop = true
    else
        local screenW,screenH = mbm.getSizeScreen()
        camera2d:setPos(simulationX,0)
        local _,groundY = mbm.to2dw(0,screenH)
        ground = shape:new('2dw',simulationX,groundY)
        ground:create('rectangle',math.max(screenW * 4,2000),200)
        ground:setColor(0.35,0.35,0.35,0.35)
        ground.alwaysOnTop = true
        local objectX,objectY = box2dSimulationViewportCenter()
        simulationObject = createBox2dSimulationAsset(objectX,objectY,0,1)
    end

    if not simulationObject then
        ground:destroy()
        stopBox2dSimulation()
        tUtil.showMessageWarn(tLang.L('box2d_simulation_asset_failed'))
        return false
    end
    local initialClip = box2dSimulationStartSelectedClip(simulationObject)
    tBox2dSimulation.clipKind = initialClip and initialClip.kind or nil
    tBox2dSimulation.clipName = initialClip and initialClip.name or nil
    tBox2dSimulation.animationPaused = false
    if not world:addStaticBody(ground) then
        ground:destroy()
        simulationObject:destroy()
        stopBox2dSimulation()
        tUtil.showMessageWarn(tLang.L('box2d_simulation_world_failed'))
        return false
    end
    tSimulate = {ground}
    if not world:addDynamicBody(simulationObject) then
        simulationObject:destroy()
        stopBox2dSimulation()
        tUtil.showMessageWarn(tLang.L('box2d_simulation_world_failed'))
        return false
    end
    table.insert(tSimulate,simulationObject)
    if not is3d then camera2d.mx,camera2d.my = simulationX,0 end
    tBox2dSimulation.ground = ground
    tBox2dSimulation.object = simulationObject
    return true
end

function resetBox2dSimulation()
    return startBox2dSimulation()
end

function addBox2dSimulationPrimitive(kind,worldX,worldY)
    if not tPhysicSimulate or not tBox2dSimulation then return false end
    if worldX == nil or worldY == nil then
        worldX,worldY = box2dSimulationViewportCenter()
    end
    local x,y = worldX,worldY
    local options = tBox2dSimulationOptions[kind]
    local is3d = tBox2dSimulation.is3d == true
    local z = is3d and (tBox2dSimulation.z or 0) or nil
    if kind == 'asset' then
        local object = createBox2dSimulationAsset(x,y,z,options and options.scale or 1)
        if not object then return false end
        if box2dSimulationSelectedClip() then
            box2dSimulationStartSelectedClip(object)
        end
        if not tPhysicSimulate:addDynamicBody(object) then
            object:destroy()
            return false
        end
        table.insert(tSimulate,object)
        return true
    end
    local object = shape:new(is3d and '3d' or '2dw',x,y,z)
    local width = options and options.width or 100
    local height = options and options.height or 100
    if kind == 'circle' then
        object:create('circle',width,height)
        object:setColor(1,1,0,0.3)
    elseif kind == 'triangle' then
        object:create('triangle',width,height)
        object:setColor(0,1,1,0.3)
    else
        object:create('rectangle',width,height)
        object:setColor(1,1,1,0.3)
    end
    if not tPhysicSimulate:addDynamicBody(object) then
        object:destroy()
        return false
    end
    table.insert(tSimulate,object)
    return true
end

function showBox2dSimulationAnimationControls()
    local clips,clipLabels = box2dSimulationAnimationClips()
    if #clips == 0 then return end
    box2dSimulationSelectedClip(clips)
    local clipIndex = tBox2dSimulationOptions.clipIndex
    tImGui.Separator()
    tImGui.Text(tLang.L('box2d_simulation_animation'))
    local changed,nextClipIndex = tImGui.Combo(
        tLang.L('box2d_simulation_clip') .. '##box2dSimulationAnimationClip',
        clipIndex,clipLabels,-1)
    if changed then
        tBox2dSimulationOptions.clipIndex = nextClipIndex
        local selectedClip = clips[nextClipIndex]
        if tBox2dSimulation then changeBox2dSimulationAnimation(selectedClip) end
    end
    if not tBox2dSimulation then return end
    if tImGui.Button(tLang.L('box2d_simulation_animation_play') ..
        '##box2dSimulationAnimationPlay') then
        playBox2dSimulationAnimation()
    end
    tImGui.SameLine()
    if tImGui.Button(tLang.L('box2d_simulation_animation_pause') ..
        '##box2dSimulationAnimationPause') then
        pauseBox2dSimulationAnimation()
    end
    tImGui.SameLine()
    if tImGui.Button(tLang.L('box2d_simulation_animation_reset') ..
        '##box2dSimulationAnimationReset') then
        resetBox2dSimulationAnimation()
    end
end

function showBox2dSimulationFacingControls()
    if bSpriteBackedObject then return end
    local facingMode = tBox2dSimulation and tBox2dSimulation.facingMode or
        tBox2dSimulationOptions.facingMode or 'front'
    local selectedFacing = facingMode == 'left' and 2 or facingMode == 'right' and 3
        or facingMode == 'back' and 4 or 1
    tImGui.Separator()
    tImGui.Text(tLang.L('box2d_simulation_facing'))
    selectedFacing = tImGui.RadioButton(tLang.L('facing_front') ..
        '##box2dSimulationFacingFront',selectedFacing,1)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_left') ..
        '##box2dSimulationFacingLeft',selectedFacing,2)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_right') ..
        '##box2dSimulationFacingRight',selectedFacing,3)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_back') ..
        '##box2dSimulationFacingBack',selectedFacing,4)
    local selectedMode = selectedFacing == 2 and 'left' or selectedFacing == 3 and 'right'
        or selectedFacing == 4 and 'back' or 'front'
    if selectedMode ~= facingMode then setBox2dSimulationFacing(selectedMode) end
end

function showBox2dSimulationWorktree()
    tImGui.Text(tLang.L('box2d_simulation_title'))
    tImGui.TextDisabled(tLang.L('box2d_simulation_changes'))
    if not tBox2dSimulation then
        tImGui.TextDisabled(tLang.L('box2d_simulation_stopped'))
        showBox2dSimulationAnimationControls()
        showBox2dSimulationFacingControls()
        if tImGui.Button(tLang.L('box2d_simulation_start') .. '##box2dSimulationStart') then
            startBox2dSimulation()
        end
        return
    end

    tImGui.Text(tLang.L('box2d_simulation_running'))
    if tImGui.Button(tLang.L('stop_simulation') .. '##box2dSimulationStop') then
        stopBox2dSimulation()
        return
    end
    if tImGui.Button(tLang.L('box2d_simulation_reset') .. '##box2dSimulationReset') then
        resetBox2dSimulation()
        return
    end
    tImGui.TextDisabled(string.format(tLang.L('box2d_simulation_status_fmt'),#tSimulate))
    showBox2dSimulationAnimationControls()
    showBox2dSimulationFacingControls()
    tImGui.Separator()
    tImGui.Text(tLang.L('box2d_simulation_add_type'))
    local kindIndex = tBox2dSimulationOptions.kindIndex
    kindIndex = tImGui.RadioButton(tLang.L('rectangle') .. '##box2dSimulationRectangle',kindIndex,1)
    kindIndex = tImGui.RadioButton(tLang.L('circle') .. '##box2dSimulationCircle',kindIndex,2)
    kindIndex = tImGui.RadioButton(tLang.L('triangle') .. '##box2dSimulationTriangle',kindIndex,3)
    kindIndex = tImGui.RadioButton(tLang.L('box2d_simulation_current_asset') .. '##box2dSimulationAsset',kindIndex,4)
    tBox2dSimulationOptions.kindIndex = kindIndex
    local selectedKind = getBox2dSimulationSelectedKind()
    local selectedOptions = tBox2dSimulationOptions[selectedKind]
    if tBox2dSimulation.is3d then
        tImGui.TextDisabled(tLang.L('box2d_simulation_xy_projection'))
    end
    if selectedKind == 'asset' then
        local changed,newScale = tImGui.DragFloat(tLang.L('scale') .. '##box2dSimulationScale',
            selectedOptions.scale,0.05,0.05,100,'%.2f')
        if changed then selectedOptions.scale = math.max(newScale,0.05) end
    else
        local widthChanged,newWidth = tImGui.DragFloat(tLang.L('width') .. '##box2dSimulationWidth',
            selectedOptions.width,1,1,10000,'%.1f')
        if widthChanged then selectedOptions.width = math.max(newWidth,1) end
        local heightChanged,newHeight = tImGui.DragFloat(tLang.L('height') .. '##box2dSimulationHeight',
            selectedOptions.height,1,1,10000,'%.1f')
        if heightChanged then selectedOptions.height = math.max(newHeight,1) end
    end
    if tImGui.Button(tLang.L('box2d_simulation_add_selected') .. '##box2dSimulationAdd') then
        addBox2dSimulationPrimitive(selectedKind)
    end
end

function rigSimulationMeshWorldCenter()
    if not tMesh then return {x=0,y=0,z=0} end
    local cx,cy,cz = tMesh:getAABBCenter(true)
    local position = tMesh:getPos() or {}
    return {
        -- getAABBCenter(true) already returns the true world-space center.
        x=cx or position.x or 0,
        y=cy or position.y or 0,
        z=cz or position.z or 0,
    }
end

function rigSimulationPlaneDepth()
    local position = tMesh and tMesh:getPos() or {}
    return position.z or 0
end

function rigSimulationRenderPosition(_,x,y,depth)
    return {x=x,y=y,z=depth}
end

function rigSimulationVisualRotation(_,angle)
    return {x=0,y=0,z=angle or 0}
end

function rigSimulationProjectionSpec()
    local center = rigSimulationMeshWorldCenter()
    local width,height,depth = tMesh:getSize()
    local objectScale = tMesh:getScale() or {}
    local sx,sy,sz = math.abs(objectScale.x or 1),math.abs(objectScale.y or 1),math.abs(objectScale.z or 1)
    local uCenter,vCenter = center.x,center.y
    local uSize,vSize = math.abs(width or 300) * sx,math.abs(height or 300) * sy
    return {uCenter=uCenter,uSize=uSize,vCenter=vCenter,vSize=vSize,
        depth=rigSimulationPlaneDepth()}
end

function rigSimulationCreateGround(projection)
    local spec = rigSimulationProjectionSpec(projection)
    local groundHeight = bSpriteBackedObject and math.max(spec.vSize * 0.12,30) or
        math.max(spec.vSize * 0.08,20)
    local groundMargin = math.max(spec.vSize * 0.12,30)
    local groundWidth = bSpriteBackedObject and math.max(spec.uSize * 3,1500) or
        math.max(spec.uSize * 2,1000)
    local groundU = spec.uCenter
    local groundV = spec.vCenter - spec.vSize * 0.5 - groundMargin - groundHeight * 0.5
    local renderPosition = rigSimulationRenderPosition(projection,groundU,groundV,spec.depth)
    local ground = shape:new(bSpriteBackedObject and '2dw' or '3d',
        renderPosition.x,renderPosition.y,renderPosition.z)
    ground:create('rectangle',groundWidth,groundHeight)
    ground:setColor(0.35,0.35,0.35,0.35)
    ground.alwaysOnTop = true
    ground:setPos(groundU,groundV,0)
    ground:setAngle(0,0,0)
    return ground,{physicsPosition={x=groundU,y=groundV},renderPosition=renderPosition,
        renderRotation=rigSimulationVisualRotation(projection,0)}
end

function rigSimulationApplyGroundTransform(ground,transform,world)
    local renderPosition,rotation = transform.renderPosition,transform.renderRotation
    ground:setPos(renderPosition.x,renderPosition.y,renderPosition.z)
    ground:setAngle(rotation.x,rotation.y,rotation.z)
    world:setTransform(ground,transform.physicsPosition.x,transform.physicsPosition.y,0)
end

function rigSimulationShapeFactory(state,id,suffix)
    local position = state.renderPosition or state.position or {}
    local object = shape:new(bSpriteBackedObject and '2dw' or '3d',
        position.x or 0,position.y or 0,position.z or 0)
    object.name = 'rig_physics_simulation_' .. tostring(id) .. (suffix or '')
    object.visible = true
    object.alwaysRender = true
    object.alwaysOnTop = true
    return object
end

function rigSimulationVisualSpec(definition, state)
    local dimensions = definition.dimensions or {}
    local scale = definition.scale or {x=1,y=1,z=1}
    local meshScale = tMesh and tMesh:getScale() or {}
    local scaleX = math.abs(tonumber(scale.x) or 1) * math.abs(tonumber(meshScale.x) or 1)
    local scaleY = math.abs(tonumber(scale.y) or 1) * math.abs(tonumber(meshScale.y) or 1)
    if definition.shape == 'sphere' then
        local diameter = math.max((tonumber(dimensions.radius) or 0.5) * 2 * math.max(scaleX,scaleY),0.001)
        return {kind='circle',width=diameter,height=diameter}
    end
    if definition.shape == 'cube' then
        return {kind='rectangle',width=math.max((tonumber(dimensions.x) or 1) * scaleX,0.001),
            height=math.max((tonumber(dimensions.y) or 1) * scaleY,0.001)}
    end
    if definition.shape == 'triangle' then
        local authoredPoints = definition.dimensions and definition.dimensions.points
        local points = {}
        if type(authoredPoints) == 'table' and #authoredPoints == 3 then
            for _, point in ipairs(authoredPoints) do
                -- ShapeMesh's explicit triangle API is a 2D six-number form,
                -- including when the owner is rendered in the 3D viewport.
                points[#points + 1] = (point.x or 0) * scaleX
                points[#points + 1] = (point.y or 0) * scaleY
            end
            return {kind='points',points=points}
        end
        local halfWidth=math.max((tonumber(dimensions.x) or 1) * scaleX * 0.5,0.001)
        local halfHeight=math.max((tonumber(dimensions.y) or 1) * scaleY * 0.5,0.001)
        return {kind='points',points={-halfWidth,-halfHeight,halfWidth,-halfHeight,0,halfHeight}}
    end
    local axisProjection=math.max(tonumber(state.axisProjection) or 1,0)
    local length=math.max((tonumber(dimensions.length) or 1) *
        math.abs(tonumber((definition.scale or {}).y) or 1) * axisProjection,0.001)
    local diameter=math.max((tonumber(dimensions.radius) or 0.5)*2*math.max(scaleX,scaleY),0.001)
    if definition.shape == 'capsule' then
        return {kind='capsule',length=math.max(length,0.001),diameter=diameter}
    end
    return {kind='rectangle',width=math.max(length,0.001),height=diameter}
end

function rigSimulationVisualSignature(spec)
    if spec.kind == 'points' then return spec.kind .. '|' .. table.concat(spec.points,'|') end
    if spec.kind == 'capsule' then
        return string.format('%s|%.9g|%.9g',spec.kind,spec.length,spec.diameter)
    end
    return string.format('%s|%.9g|%.9g',spec.kind,spec.width,spec.height)
end

function rigSimulationVisualTransform(object,state,offsetX)
    local position=state.renderPosition or state.position or {}
    local rotation=state.renderRotation or {x=0,y=0,z=state.angle or 0}
    local angle=rotation.z or 0
    local localOffsetX=offsetX or 0
    local offsetWorldX=localOffsetX*math.cos(angle)
    local offsetWorldY=localOffsetX*math.sin(angle)
    object:setPos((position.x or 0)+offsetWorldX,(position.y or 0)+offsetWorldY,position.z or 0)
    object:setAngle(rotation.x or 0,rotation.y or 0,rotation.z or 0)
end

function rigSimulationVisualDestroy(handle)
    if not handle then return end
    for _,part in ipairs(handle.parts or {}) do
        if part.object then part.object:destroy() end
    end
    if handle.object then handle.object:destroy() end
end

function rigSimulationVisualBackend()
    local backend={}
    function backend.create(definition,state)
        local authority=state.authority or definition.authority or 'pose'
        -- An externally controlled kinematic body has no pose update in the
        -- native backend. Keep the editor overlay at the same initial state so
        -- it does not visually suggest that the body still follows animation.
        local visualState=state
        local spec=rigSimulationVisualSpec(definition,visualState)
        local parts={}
        local function createPart(kind,width,height,suffix)
            local object=rigSimulationShapeFactory(state,definition.id,suffix)
            local created
            if kind == 'points' then
                -- Do not provide a fixed mesh nickname: ShapeMesh caches explicit
                -- triangles by nickname, so scale changes must derive a new name
                -- from the current point values.
                created=object:create('triangle',spec.points)
            else
                created=object:create(kind,width,height)
            end
            if not created then
                object:destroy()
                return nil
            end
            object:setColor(definition.sensor == false and 1 or 0.2,
                definition.sensor == false and 0.35 or 0.8,
                definition.sensor == false and 0.1 or 1,0.35)
            object.alwaysOnTop=true
            parts[#parts + 1]={object=object,offsetX=0}
            return object
        end
        if spec.kind == 'capsule' then
            if not createPart('rectangle',spec.length,spec.diameter,'_body') or
                not createPart('circle',spec.diameter,spec.diameter,'_start') or
                not createPart('circle',spec.diameter,spec.diameter,'_finish') then
                for _,part in ipairs(parts) do part.object:destroy() end
                error('rig_physics_visual_shape_creation_failed')
            end
            parts[2].offsetX=-spec.length*0.5
            parts[3].offsetX=spec.length*0.5
        elseif spec.kind == 'points' then
            if not createPart('points',nil,nil,'') then
                error('rig_physics_visual_shape_creation_failed')
            end
        elseif not createPart(spec.kind,spec.width,spec.height,'') then
            error('rig_physics_visual_shape_creation_failed')
        end
        for _,part in ipairs(parts) do
            rigSimulationVisualTransform(part.object,visualState,part.offsetX)
        end
        return {object=parts[1].object,parts=parts,signature=rigSimulationVisualSignature(spec),
            authority=authority,visualState=visualState}
    end
    function backend.update(handle, state, definition)
        local authority=state.authority or definition.authority or 'pose'
        if handle.authority ~= authority then
            rigSimulationVisualDestroy(handle)
            return backend.create(definition,state)
        end
        local visualState=authority == 'pose' and state or handle.visualState or state
        local spec=rigSimulationVisualSpec(definition,visualState)
        local signature=rigSimulationVisualSignature(spec)
        if signature ~= handle.signature then
            rigSimulationVisualDestroy(handle)
            return backend.create(definition,visualState)
        end
        if authority == 'pose' then
            for _,part in ipairs(handle.parts or {}) do
                rigSimulationVisualTransform(part.object,state,part.offsetX)
            end
        end
        return handle
    end
    function backend.destroy(handle)
        rigSimulationVisualDestroy(handle)
    end
    return backend
end

function attachRigSimulationNative()
    if not tRigSimulation or not tPhysicSimulate or not tMesh then return false end
    local facingMode=tRigSimulation.facingMode or 'front'
    local options={
        density=1.0,
        friction=0.3,
        restitution=0.0,
        facing=tRigSimulation.facing or 1,
        facingAngleY=rigSimulationFacingVisualY(facingMode),
        rotationZ=tRigSimulation.rotationZ or 0,
        replaceExisting=true,
        -- Use the in-memory PHYSICS_RIG so switching worktrees does not require
        -- saving the MSH before the native editor simulation is rebuilt.
        physicsRig=tRigSimulation.rig,
    }
    local ok,attached=dpCall(function()
        return tPhysicSimulate:attachRigPhysics(tMesh,options)
    end)
    if not ok or type(attached) ~= 'table' or tonumber(attached.colliderCount) == nil then
        tRigSimulation.nativeAttached=nil
        return false
    end
    tRigSimulation.nativeAttached=attached
    return true
end

function rigSimulationDefinition(requestedAngleY)
    tRigSimulationValidationIssues = {}
    if not tRigPhysics then return nil,nil,'rig_simulation_no_rig' end
    if type(tRigPhysicsProjectionModule) ~= 'table' then
        return nil,nil,'rig_simulation_projection_validator_unavailable'
    end
    local rig = tRigPhysicsModel.copy(tRigPhysics)
    local projectedCount = 0
    local effectiveProjection = nil
    for _,definition in ipairs(rig.colliders) do
        if definition.enabled ~= false then
            if bSpriteBackedObject and definition.target and definition.target.kind ~= 'part' then
                return nil,nil,'rig_simulation_sprite_target_unsupported'
            end
            if bSpriteBackedObject and definition.targetEnd and definition.targetEnd.kind ~= 'part' then
                return nil,nil,'rig_simulation_sprite_target_unsupported'
            end
            if definition.target and definition.target.kind == 'bone' then
                local metadata = tRigPhysicsBoneMetadata and
                    tRigPhysicsBoneMetadata[tostring(definition.target.id)] or nil
                if metadata and metadata.tailOffset then
                    definition.target.tailOffset = tRigPhysicsModel.copy(metadata.tailOffset)
                end
            end
            projectedCount = projectedCount + 1
            effectiveProjection = 'xy'
            if definition.motion == 'dynamic' then
                return nil,nil,'rig_simulation_dynamic_not_supported'
            end
        end
    end
    if projectedCount == 0 then return nil,nil,'rig_simulation_no_projected_colliders' end
    local transform = tRigSimulationOptions and tRigSimulationOptions.transform or {}
    local angleY = requestedAngleY ~= nil and requestedAngleY or transform.visualY
    if angleY == nil and tMesh and type(tMesh.getAngle) == 'function' then
        angleY = (tMesh:getAngle() or {}).y or 0
    end
    local valid, issues = tRigPhysicsProjectionModule.validate(rig,
        {angleY=angleY})
    if not valid then
        tRigSimulationValidationIssues = issues
        return nil,nil,'rig_simulation_projection_incompatible'
    end
    return rig,effectiveProjection
end

function rigSimulationFacingModeFromAngle(angleY)
    angleY = tonumber(angleY) or 0
    local tolerance = 0.0001
    local halfPi = math.pi * 0.5
    local pi = math.pi
    if math.abs(angleY) <= tolerance then return 'front' end
    if math.abs(angleY + halfPi) <= tolerance then return 'left' end
    if math.abs(angleY - halfPi) <= tolerance then return 'right' end
    if math.abs(math.abs(angleY) - pi) <= tolerance then return 'back' end
    return 'custom'
end

function rigSimulationFacingSign(mode)
    return (mode == 'left' or mode == 'back') and -1 or 1
end

function rigSimulationFacingVisualY(mode)
    if mode == 'left' then return -math.pi * 0.5 end
    if mode == 'right' then return math.pi * 0.5 end
    if mode == 'back' then return math.pi end
    return 0
end

function rigSimulationMeshEuler(facingMode, rotationZ)
    -- The desired point transform is Y(facing) followed by Z(world 2D
    -- rotation). Decompose that matrix into the engine's Euler convention.
    local visualY = rigSimulationFacingVisualY(facingMode)
    local sineY, cosineY = math.sin(visualY), math.cos(visualY)
    local sineZ, cosineZ = math.sin(rotationZ or 0), math.cos(rotationZ or 0)
    local x = math.atan(-sineY * sineZ, cosineY)
    local y = math.asin(math.max(-1,math.min(1,sineY * cosineZ)))
    local z = math.atan(sineZ, cosineY * cosineZ)
    if math.abs(rotationZ or 0) < 0.000001 then
        x,y,z = 0,visualY,0
    end
    return x,y,z
end

function applyRigSimulationMeshOrientation(facingMode, rotationZ)
    if not tMesh then return end
    local x,y,z = rigSimulationMeshEuler(facingMode, rotationZ)
    tMesh:setAngle(x,y,z)
end

function rigSimulationProjectionIssueText(issue)
    local messages = {
        unsupported_shape='rig_simulation_projection_issue_unsupported_shape',
        non_planar_rotation='rig_simulation_projection_issue_non_planar_rotation',
        unsupported_y_rotation='rig_simulation_projection_issue_unsupported_y_rotation',
    }
    local key = messages[issue and issue.code] or 'rig_simulation_projection_issue_unknown'
    return string.format(tLang.L('rig_simulation_projection_issue_fmt'),
        tostring(issue and issue.colliderId or '?'),tLang.L(key))
end

function rigSimulationAnimationKind()
    local hasPartTarget = false
    for _, definition in ipairs(tRigPhysics and tRigPhysics.colliders or {}) do
        local target = definition.target or {}
        local targetEnd = definition.targetEnd or {}
        if definition.enabled ~= false and (target.kind == 'part' or targetEnd.kind == 'part') then
            hasPartTarget = true
            break
        end
    end
    if hasPartTarget and tMesh and tMesh.getTotalArticulatedAnimations then
        if (tonumber(tMesh:getTotalArticulatedAnimations()) or 0) > 0 then return 'articulated' end
        return 'none'
    end
    if tMesh and tMesh.getTotalSkeletalAnimations and
            (tonumber(tMesh:getTotalSkeletalAnimations()) or 0) > 0 then
        return 'skeletal'
    end
    return 'none'
end

function rigSimulationClipNames()
    local names = {}
    local animationKind = rigSimulationAnimationKind()
    if animationKind == 'none' then return names end
    if animationKind == 'articulated' then
        if not tMesh or not tMesh.getTotalArticulatedAnimations then return names end
        local total = tonumber(tMesh:getTotalArticulatedAnimations()) or 0
        for index=1,total do
            names[index] = tMesh:getArticulatedAnimationName(index) or ('Clip ' .. tostring(index))
        end
        return names
    end
    if not tMesh or not tMesh.getTotalSkeletalAnimations then return names end
    local total = tonumber(tMesh:getTotalSkeletalAnimations()) or 0
    for index=1,total do
        names[index] = tMesh:getSkeletalAnimationName(index) or ('Clip ' .. tostring(index))
    end
    return names
end

function startRigPhysicsSimulation()
    if not tMesh or not tRigPhysics or
        type(tRigPhysicsRuntimeModule) ~= 'table' then
        tUtil.showMessageWarn(tLang.L('rig_simulation_requires_rig'))
        return false
    end
    local animationKind = rigSimulationAnimationKind()
    local clipNames = rigSimulationClipNames()
    local clipName = clipNames[tRigSimulationOptions.clipIndex]
    if animationKind ~= 'none' and not clipName then
        tUtil.showMessageWarn(tLang.L('rig_simulation_requires_clip'))
        return false
    end
    local rig, effectiveProjection, rigError = rigSimulationDefinition()
    if not rig then
        local message
        if rigError == 'rig_simulation_dynamic_not_supported' then
            message = tLang.L('rig_simulation_dynamic_not_supported')
        elseif rigError == 'rig_simulation_projection_incompatible' then
            message = tLang.L('rig_simulation_projection_incompatible')
            for _,issue in ipairs(tRigSimulationValidationIssues or {}) do
                print('[physic_editor] ' .. rigSimulationProjectionIssueText(issue))
            end
        elseif rigError == 'rig_simulation_projection_validator_unavailable' then
            message = tLang.L('rig_simulation_projection_validator_unavailable')
        elseif rigError == 'rig_simulation_sprite_target_unsupported' then
            message = tLang.L('rig_simulation_sprite_target_unsupported')
        else
            message = tLang.L('rig_simulation_no_projected_colliders')
        end
        tUtil.showMessageWarn(message)
        return false
    end

    stopPhysicsSimulation()
    local initialMeshPosition = tMesh:getPos() or {}
    local initialMeshAngle = tMesh:getAngle() or {}
    local pendingTransform = tRigSimulationOptions.transform or {}
    local initialFacingMode = pendingTransform.facingMode or
        rigSimulationFacingModeFromAngle(initialMeshAngle.y)
    local initialFacing = rigSimulationFacingSign(initialFacingMode)
    local initialRotationZ = pendingTransform.rotationZ ~= nil and pendingTransform.rotationZ
        or initialMeshAngle.z or 0
    tMesh:setPos(pendingTransform.x or initialMeshPosition.x or 0,
        pendingTransform.y or initialMeshPosition.y or 0,
        pendingTransform.z or initialMeshPosition.z or 0)
    if not bSpriteBackedObject then
        applyRigSimulationMeshOrientation(initialFacingMode, initialRotationZ)
    end
    local animationStarted = animationKind == 'none'
    if animationKind == 'skeletal' then
        animationStarted = tMesh:playSkeletalAnimation(clipName)
    elseif animationKind == 'articulated' then
        animationStarted = tMesh:playArticulatedAnimation(clipName)
    end
    if not animationStarted then
        tMesh:setPos(initialMeshPosition.x or 0,initialMeshPosition.y or 0,initialMeshPosition.z or 0)
        tMesh:setAngle(initialMeshAngle.x or 0,initialMeshAngle.y or 0,initialMeshAngle.z or 0)
        tUtil.showMessageWarn(tLang.L('rig_simulation_clip_failed'))
        return false
    end

    tPhysicSimulate = box2d:new(0,-90.8,10,10,3,1)
    local ground,groundTransform = rigSimulationCreateGround(effectiveProjection)
    if not tPhysicSimulate:addStaticBody(ground) then
        ground:destroy()
        tPhysicSimulate = nil
        tMesh:setPos(initialMeshPosition.x or 0,initialMeshPosition.y or 0,initialMeshPosition.z or 0)
        tMesh:setAngle(initialMeshAngle.x or 0,initialMeshAngle.y or 0,initialMeshAngle.z or 0)
        if animationKind == 'articulated' then
            tMesh:disableArticulatedAnimation(clipName)
        else
            tMesh:stopSkeletalAnimation()
        end
        tUtil.showMessageWarn(tLang.L('rig_simulation_world_failed'))
        return false
    end
    rigSimulationApplyGroundTransform(ground,groundTransform,tPhysicSimulate)
    tSimulate = {ground}
    tRigSimulation = {
        animationKind=animationKind,
        clipName=clipName,
        mapping='XY',
        rig=rig,
        meshInitialPosition={x=initialMeshPosition.x or 0,y=initialMeshPosition.y or 0,
            z=initialMeshPosition.z or 0},
        meshInitialAngle={x=initialMeshAngle.x or 0,y=initialMeshAngle.y or 0,
            z=initialMeshAngle.z or 0},
        facing=initialFacing,
        facingMode=initialFacingMode,
        rotationZ=initialRotationZ,
        animationPaused=false,
        lastError=nil,
        errorShown=false,
    }
    if not attachRigSimulationNative() then
        stopPhysicsSimulation()
        tUtil.showMessageWarn(tLang.L('rig_simulation_world_failed'))
        return false
    end
    local runtimeOk, runtimeOrError = dpCall(function()
        return tRigPhysicsRuntimeModule.new(tMesh,rig,rigSimulationVisualBackend())
    end)
    if not runtimeOk then
        stopPhysicsSimulation()
        tUtil.showMessageWarn(string.format(tLang.L('rig_simulation_update_failed_fmt'),
            tostring(runtimeOrError)))
        return false
    end
    tRigPhysicsRuntime = runtimeOrError
    tRigPhysicsRuntime:setFacing(initialFacing, rigSimulationFacingVisualY(initialFacingMode))
    if tRigPhysicsRuntime.setWorldRotationZ then
        tRigPhysicsRuntime:setWorldRotationZ(initialRotationZ)
    end
    if bSpriteBackedObject then
        camera2d:setPos(0,0)
    else
        initRigCameraProjection(effectiveProjection)
    end
    return true
end

function rigSimulationSelectedClipName()
    local clipNames = rigSimulationClipNames()
    return clipNames[tRigSimulationOptions.clipIndex]
end

function changeRigSimulationAnimation(clipIndex)
    if not tRigSimulation or not tMesh then return false end
    local clipNames = rigSimulationClipNames()
    local clipName = clipNames[clipIndex]
    if not clipName then return false end
    local animationKind = tRigSimulation.animationKind or rigSimulationAnimationKind()
    local played
    if animationKind == 'articulated' then
        played = tMesh:playArticulatedAnimation(clipName)
    else
        played = tMesh:playSkeletalAnimation(clipName)
    end
    if not played then
        tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
        return false
    end
    tRigSimulationOptions.clipIndex = clipIndex
    tRigSimulation.clipName = clipName
    tRigSimulation.animationPaused = false
    return true
end

function playRigSimulationAnimation()
    if not tRigSimulation or not tMesh then return false end
    local clipName = tRigSimulation.clipName or rigSimulationSelectedClipName()
    if not clipName then return false end
    local animationKind = tRigSimulation.animationKind or rigSimulationAnimationKind()
    local played
    if tRigSimulation.animationPaused then
        if animationKind == 'articulated' then
            played = tMesh:resumeArticulatedAnimation(clipName)
        else
            played = tMesh:resumeSkeletalAnimation()
        end
    else
        if animationKind == 'articulated' then
            played = tMesh:playArticulatedAnimation(clipName)
        else
            played = tMesh:playSkeletalAnimation(clipName)
        end
    end
    if not played then
        tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
        return false
    end
    tRigSimulation.animationPaused = false
    return true
end

function pauseRigSimulationAnimation()
    if not tRigSimulation or not tMesh then return false end
    local animationKind = tRigSimulation.animationKind or rigSimulationAnimationKind()
    local paused
    if animationKind == 'articulated' then
        paused = tMesh:pauseArticulatedAnimation(tRigSimulation.clipName)
    else
        paused = tMesh:pauseSkeletalAnimation()
    end
    if not paused then
        tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
        return false
    end
    tRigSimulation.animationPaused = true
    return true
end

function resetRigSimulationAnimation()
    if not tRigSimulation or not tMesh then return false end
    local clipName = tRigSimulation.clipName or rigSimulationSelectedClipName()
    local animationKind = tRigSimulation.animationKind or rigSimulationAnimationKind()
    local played = false
    if clipName then
        if animationKind == 'articulated' then
            played = tMesh:playArticulatedAnimation(clipName)
        else
            played = tMesh:playSkeletalAnimation(clipName)
        end
    end
    if not clipName or not played then
        tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
        return false
    end
    local paused
    if animationKind == 'articulated' then
        paused = tMesh:pauseArticulatedAnimation(clipName)
    else
        paused = tMesh:pauseSkeletalAnimation()
    end
    if not paused then
        tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
        return false
    end
    tRigSimulation.animationPaused = true
    return true
end

function showRigSimulationAnimationControls()
    if not tMesh then return end
    local animationKind = rigSimulationAnimationKind()
    local clipNames = rigSimulationClipNames()
    if animationKind == 'none' or #clipNames == 0 then return end
    tImGui.Separator()
    tImGui.Text(tLang.L('rig_simulation_animation'))
    local selected = tRigSimulationOptions.clipIndex
    local changed,clipIndex = tImGui.Combo(tLang.L('rig_simulation_clip') .. '##rigSimulationAnimationClip',
        selected,clipNames,-1)
    if changed then
        if tRigSimulation then
            changeRigSimulationAnimation(clipIndex)
        else
            tRigSimulationOptions.clipIndex = clipIndex
        end
    end
    if not tRigSimulation then return end
    if tImGui.Button(tLang.L('rig_simulation_animation_play') .. '##rigSimulationAnimationPlay') then
        playRigSimulationAnimation()
    end
    tImGui.SameLine()
    if tImGui.Button(tLang.L('rig_simulation_animation_pause') .. '##rigSimulationAnimationPause') then
        pauseRigSimulationAnimation()
    end
    tImGui.SameLine()
    if tImGui.Button(tLang.L('rig_simulation_animation_reset') .. '##rigSimulationAnimationReset') then
        resetRigSimulationAnimation()
    end
    local clipDuration
    local clipTime
    if animationKind == 'articulated' then
        clipDuration = tonumber(tMesh:getArticulatedAnimationDuration(tRigSimulation.clipName))
        clipTime = tonumber(tMesh:getArticulatedAnimationTime(tRigSimulation.clipName))
    else
        clipDuration = tonumber(tMesh:getSkeletalAnimationDuration(tRigSimulationOptions.clipIndex))
        clipTime = tonumber(tMesh:getSkeletalAnimationTime())
    end
    if clipDuration and clipDuration > 0 and clipTime then
        clipTime = math.max(0, math.min(clipDuration, clipTime))
        tImGui.BeginDisabled(not tRigSimulation.animationPaused)
        local timeChanged, nextTime = tImGui.SliderFloat(
            tLang.L('rig_simulation_animation_time') .. '##rigSimulationAnimationTime',
            clipTime, 0, clipDuration, '%.3f s')
        tImGui.EndDisabled()
        if timeChanged and tRigSimulation.animationPaused then
            local seekOk, seeked = dpCall(function()
                if animationKind == 'articulated' then
                    return tMesh:seekArticulatedAnimation(tRigSimulation.clipName, nextTime)
                end
                return tMesh:seekSkeletalAnimation(nextTime)
            end)
            if not seekOk or not seeked then
                tUtil.showMessageWarn(tLang.L('rig_simulation_animation_failed'))
            end
        end
    end
end

function setRigSimulationFacing(facingMode)
    if bSpriteBackedObject then return true end
    if not tRigSimulation or not tMesh then return end
    if type(facingMode) ~= 'string' then
        facingMode = tonumber(facingMode) and tonumber(facingMode) < 0 and 'left' or 'right'
    end
    if facingMode ~= 'front' and facingMode ~= 'left' and facingMode ~= 'right' and
        facingMode ~= 'back' then return false end
    local _,_,validationError = rigSimulationDefinition(rigSimulationFacingVisualY(facingMode))
    if validationError then
        local message = validationError == 'rig_simulation_projection_incompatible'
            and tLang.L('rig_simulation_projection_incompatible')
            or tLang.L('rig_simulation_no_projected_colliders')
        tUtil.showMessageWarn(message)
        for _,issue in ipairs(tRigSimulationValidationIssues or {}) do
            print('[physic_editor] ' .. rigSimulationProjectionIssueText(issue))
        end
        return false
    end
    local facing = rigSimulationFacingSign(facingMode)
    tRigSimulation.facing = facing
    tRigSimulation.facingMode = facingMode
    if tRigPhysicsRuntime and tRigPhysicsRuntime.setFacing then
        tRigPhysicsRuntime:setFacing(facing, rigSimulationFacingVisualY(facingMode))
    end
    applyRigSimulationMeshOrientation(facingMode, tRigSimulation.rotationZ or 0)
    if not attachRigSimulationNative() then
        tUtil.showMessageWarn(tLang.L('rig_simulation_world_failed'))
        return false
    end
    return true
end

function syncRigSimulationTransformOptionsFromMesh()
    if not tMesh or not tRigSimulationOptions then return end
    local position = tMesh:getPos() or {}
    local angle = tMesh:getAngle() or {}
    local facingMode = rigSimulationFacingModeFromAngle(angle.y)
    local facing = rigSimulationFacingSign(facingMode)
    tRigSimulationOptions.transform = {
        x=position.x or 0,y=position.y or 0,z=position.z or 0,
        rotationZ=angle.z or 0,visualY=angle.y or 0,facing=facing,facingMode=facingMode,
    }
end

function showRigSimulationTransformControls()
    tImGui.Separator()
    tImGui.Text(tLang.L('rig_simulation_transform'))
    if not tMesh then
        tImGui.TextDisabled(tLang.L('rig_simulation_transform_requires_running'))
        return
    end
    local isRunning = tRigSimulation ~= nil
    local position = isRunning and (tMesh:getPos() or {}) or (tRigSimulationOptions.transform or {})
    local rotationZ = isRunning and (tRigSimulation.rotationZ or 0)
        or (position.rotationZ or 0)
    local changedX,newX = tImGui.DragFloat(tLang.L('position_x') .. '##rigSimulationPositionX',
        position.x or 0,1,-100000,100000,'%.2f')
    local changedY,newY = tImGui.DragFloat(tLang.L('position_y') .. '##rigSimulationPositionY',
        position.y or 0,1,-100000,100000,'%.2f')
    local changedZ,newZ = tImGui.DragFloat(tLang.L('position_z') .. '##rigSimulationPositionZ',
        position.z or 0,1,-100000,100000,'%.2f')
    if isRunning then
        if changedX or changedY or changedZ then
            tMesh:setPos(changedX and newX or position.x,changedY and newY or position.y,
                changedZ and newZ or position.z)
        end
    else
        if changedX then position.x = newX end
        if changedY then position.y = newY end
        if changedZ then position.z = newZ end
    end

    local changedRotation,newRotationDegrees = tImGui.DragFloat(
        tLang.L('rig_simulation_rotation_z_deg') .. '##rigSimulationRotationZ',
        math.deg(rotationZ),1,-360 * 8,360 * 8,'%.1f')
    if isRunning then
        if changedRotation then
            local newRotation = math.rad(newRotationDegrees)
            tRigSimulation.rotationZ = newRotation
            if tRigPhysicsRuntime and tRigPhysicsRuntime.setWorldRotationZ then
                tRigPhysicsRuntime:setWorldRotationZ(newRotation)
            end
            applyRigSimulationMeshOrientation(tRigSimulation.facingMode or 'front',newRotation)
            if not attachRigSimulationNative() then
                tUtil.showMessageWarn(tLang.L('rig_simulation_world_failed'))
            end
        end
    elseif changedRotation then
        position.rotationZ = math.rad(newRotationDegrees)
    end

    if bSpriteBackedObject then
        if not isRunning then tRigSimulationOptions.transform = position end
        return
    end
    local facingMode = isRunning and (tRigSimulation.facingMode or 'front')
        or (position.facingMode or 'front')
    local selectedFacing = facingMode == 'left' and 2 or facingMode == 'right' and 3
        or facingMode == 'back' and 4 or 1
    selectedFacing = tImGui.RadioButton(tLang.L('facing_front') .. '##rigSimulationFacingFront',
        selectedFacing,1)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_left') .. '##rigSimulationFacingLeft',
        selectedFacing,2)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_right') .. '##rigSimulationFacingRight',
        selectedFacing,3)
    selectedFacing = tImGui.RadioButton(tLang.L('facing_back') .. '##rigSimulationFacingBack',
        selectedFacing,4)
    local selectedMode = selectedFacing == 2 and 'left' or selectedFacing == 3 and 'right'
        or selectedFacing == 4 and 'back' or 'front'
    if selectedMode ~= facingMode then
        if isRunning then
            setRigSimulationFacing(selectedMode)
        else
            position.facingMode = selectedMode
            position.facing = rigSimulationFacingSign(selectedMode)
            position.visualY = rigSimulationFacingVisualY(selectedMode)
        end
    end
    if not isRunning then tRigSimulationOptions.transform = position end
end

function getRigSimulationSelectedKind()
    local kinds = bSpriteBackedObject and {'rectangle','circle','triangle'} or
        {'rectangle','circle','triangle','cube'}
    return kinds[tRigSimulationOptions.addKindIndex] or kinds[1]
end

function syncRigSimulationCubeFromCollider(definition)
    if not definition or not tRigSimulationOptions then return end
    local dimensions = definition.dimensions or {}
    local width,height,depth
    if definition.shape == 'cube' or definition.shape == 'triangle' then
        width,height,depth = dimensions.x,dimensions.y,dimensions.z
    elseif definition.shape == 'sphere' then
        local diameter = (dimensions.radius or 50) * 2
        width,height,depth = diameter,diameter,diameter
    else
        local radius = dimensions.radius or 50
        local length = dimensions.length or 100
        width,height,depth = radius * 2,length,radius * 2
    end
    local selectedOptions = bSpriteBackedObject and tRigSimulationOptions.rectangle or
        tRigSimulationOptions.cube
    selectedOptions.width = math.max(tonumber(width) or 100,1)
    selectedOptions.height = math.max(tonumber(height) or 100,1)
    selectedOptions.depth = math.max(tonumber(depth) or selectedOptions.width,1)
end

function rigSimulationPlaneHit(screenX,screenY)
    if not tRigSimulation then return nil end
    if bSpriteBackedObject then
        return mbm.to2dw(screenX,screenY)
    end
    local ok,ox,oy,oz,dx,dy,dz = dpCall(mbm.getPickRay,screenX,screenY)
    if not ok then return nil end
    local depth = rigSimulationPlaneDepth()
    local denominator,planeOrigin = dz,depth
    if math.abs(denominator) < 0.000001 then return nil end
    local distance
    distance = (planeOrigin - oz) / denominator
    if distance < 0 then return nil end
    local worldX,worldY,worldZ = ox + dx * distance,oy + dy * distance,oz + dz * distance
    return worldX,worldY
end

function syncRigSimulationPrimitives()
    if not tPhysicSimulate or not tRigSimulation then return end
    local depth = rigSimulationPlaneDepth()
    local physicsScale = tPhysicSimulate:getScale()
    for index=2,#tSimulate do
        local object = tSimulate[index]
        local physicsX,physicsY = tPhysicSimulate:getPosition(object)
        if physicsX and physicsY then
            local worldX,worldY = physicsX * physicsScale,physicsY * physicsScale
            local angle = (object:getAngle() or {}).z or 0
            local position = rigSimulationRenderPosition('xy',worldX,worldY,depth)
            local rotation = rigSimulationVisualRotation('xy',angle)
            object:setPos(position.x,position.y,position.z)
            object:setAngle(rotation.x,rotation.y,rotation.z)
        end
    end
end

function addRigSimulationPrimitive(kind,worldX,worldY)
    if not tPhysicSimulate or not tRigSimulation then return end
    local options = tRigSimulationOptions[kind] or {}
    local spec = rigSimulationProjectionSpec()
    local x,y = worldX,worldY
    if x == nil or y == nil then
        x,y = spec.uCenter,spec.vCenter
    end
    local renderPosition = rigSimulationRenderPosition('xy',x,y,spec.depth)
    local object = shape:new(bSpriteBackedObject and '2dw' or '3d',
        renderPosition.x,renderPosition.y,renderPosition.z)
    local width = options.width or 100
    local height = options.height or 100
    if kind == 'circle' then
        object:create('circle',width,height)
        object:setColor(1,1,0,0.4)
    elseif kind == 'triangle' then
        object:create('triangle',width,height)
        object:setColor(0,1,1,0.4)
    else
        object:create('rectangle',width,height)
        object:setColor(1,1,1,0.4)
    end
    object:setPos(x,y,0)
    object:setAngle(0,0,0)
    object.alwaysOnTop = true
    local added = tPhysicSimulate:addDynamicBody(object)
    object:setPos(renderPosition.x,renderPosition.y,renderPosition.z)
    object:setAngle(0,0,0)
    tPhysicSimulate:setTransform(object,x,y,0)
    if not added then
        object:destroy()
        return
    end
    table.insert(tSimulate,object)
end

function rigPhysicsPreviewDefaultPath()
    if not sLastEditorFileName or sLastEditorFileName == '' then
        return 'rig-physics-box2d-preview.lua'
    end
    local base = sLastEditorFileName:gsub('%.msh$', ''):gsub('%.spt$', '')
    return base .. '-box2d-preview.lua'
end

function rigPhysicsPreviewConfig()
    if not tMesh or not tRigPhysics then return nil end
    local isSprite = bSpriteBackedObject == true
    local animationKind = rigSimulationAnimationKind()
    local clipNames = rigSimulationClipNames()
    local transform = tRigSimulationOptions and tRigSimulationOptions.transform or {}
    local facingMode = transform.facingMode or 'front'
    local rotationZ = tonumber(transform.rotationZ) or 0
    local position = {
        x=tonumber(transform.x) or 0,
        y=tonumber(transform.y) or 0,
        z=tonumber(transform.z) or 0,
    }
    if tRigSimulation then
        local currentPosition = tMesh:getPos() or {}
        position.x = tonumber(currentPosition.x) or position.x
        position.y = tonumber(currentPosition.y) or position.y
        position.z = tonumber(currentPosition.z) or position.z
        facingMode = tRigSimulation.facingMode or facingMode
        rotationZ = tonumber(tRigSimulation.rotationZ) or rotationZ
    end
    local clipName = clipNames[tRigSimulationOptions.clipIndex]
    if animationKind ~= 'none' and not clipName then return nil end
    local eulerX,eulerY,eulerZ = 0,0,isSprite and rotationZ or 0
    if not isSprite then
        eulerX,eulerY,eulerZ = rigSimulationMeshEuler(facingMode,rotationZ)
    end
    local addKind = getRigSimulationSelectedKind()
    local addOptions = tRigSimulationOptions[addKind] or {}
    return {
        meshPath=sLastEditorFileName,
        assetType=isSprite and 'sprite' or 'mesh',
        animationKind=animationKind,
        clipName=clipName or '',
        position=position,
        facing=rigSimulationFacingSign(facingMode),
        facingAngleY=rigSimulationFacingVisualY(facingMode),
        rotationZ=rotationZ,
        eulerX=eulerX,
        eulerY=eulerY,
        eulerZ=eulerZ,
        addKind=addKind,
        addWidth=math.max(tonumber(addOptions.width) or 100,1),
        addHeight=math.max(tonumber(addOptions.height) or 100,1),
        addDepth=math.max(tonumber(addOptions.depth) or 100,1),
    }
end

function rigPhysicsPreviewSource(config)
    local meshPath = string.format('%q',config.meshPath)
    local clipName = string.format('%q',config.clipName)
    local animationKind = string.format('%q',config.animationKind or 'none')
    local position = config.position
    return string.format([[
require 'box2d'

local meshPath = %s
local clipName = %s
local animationKind = %s
local assetType = %q
local addKind = %q
local addWidth = %0.9g
local addHeight = %0.9g
local addDepth = %0.9g
local meshObject
local world
local ground
local startTime
local camera
local cameraPosition
local cameraFocus
local cameraSpeed = 0
local cameraKeys = {a=false, d=false, w=false, s=false}
local objects = {}
local pointer = {rightDown=false, rightMoved=false, x=0, y=0}
local mouseJoint
local draggedObject
local jointTarget = {x=0,y=0}
local jointDefinition = {
    name='mouse',
    target=jointTarget,
    maxForce=0,
    frequencyHz=30.0,
    dampingRatio=0.7,
    collideConnected=false,
}

local function loadFolder(path)
    local folder = path:match('^(.*)[/\\][^/\\]+$')
    if folder then mbm.addPath(folder) end
end

local function hitPlane(screenX,screenY)
    if assetType == 'sprite' then
        return mbm.to2dw(screenX,screenY)
    end
    local ox,oy,oz,dx,dy,dz = mbm.getPickRay(screenX,screenY)
    if not ox or math.abs(dz) < 0.000001 then return nil end
    local distance = ((ground and ground.z) or 0) - oz
    distance = distance / dz
    if distance < 0 then return nil end
    return ox + dx * distance, oy + dy * distance
end

local function setJointTarget(screenX,screenY)
    local worldX,worldY = hitPlane(screenX,screenY)
    if not worldX then return false end
    jointTarget.x = worldX / world:getScale()
    jointTarget.y = worldY / world:getScale()
    if mouseJoint then mouseJoint:setTarget(jointTarget.x,jointTarget.y) end
    return true
end

local function addPreviewObject(worldX,worldY)
    local object = shape:new(assetType == 'sprite' and '2dw' or '3d',
        worldX,worldY,(ground and ground.z) or 0)
    if addKind == 'circle' then
        object:create('circle',addWidth,addHeight)
        object:setColor(1,1,0,0.4)
    elseif addKind == 'triangle' then
        object:create('triangle',addWidth,addHeight)
        object:setColor(0,1,1,0.4)
    else
        object:create('rectangle',addWidth,addHeight)
        object:setColor(1,1,1,0.4)
    end
    object.alwaysOnTop = true
    if not world:addDynamicBody(object) then
        object:destroy()
        return false
    end
    world:setTransform(object,worldX,worldY,0)
    objects[#objects + 1] = object
    return true
end

local function beginObjectDrag(screenX,screenY)
    local worldX,worldY = hitPlane(screenX,screenY)
    if not worldX then return false end
    for index=#objects,1,-1 do
        local object = objects[index]
        if world:testPoint(object,worldX,worldY) then
            jointDefinition.maxForce = 1000 * world:getMass(object)
            jointTarget.x = worldX / world:getScale()
            jointTarget.y = worldY / world:getScale()
            if world:joint(object,object,jointDefinition) > 0 then
                mouseJoint = world:getJoint(object)
                draggedObject = object
                return true
            end
        end
    end
    return false
end

function onInitScene()
    loadFolder(meshPath)
    meshObject = assetType == 'sprite' and sprite:new('2dw') or mesh:new('3d')
    assert(meshObject:load(meshPath), 'Could not load rig physics preview mesh: ' .. meshPath)
    meshObject:setPos(%0.9g,%0.9g,%0.9g)
    meshObject:setAngle(%0.9g,%0.9g,%0.9g)
    meshObject.alwaysRender = true
    if animationKind == 'skeletal' then
        assert(meshObject:playSkeletalAnimation(clipName), 'Could not play preview clip: ' .. clipName)
    elseif animationKind == 'articulated' then
        assert(meshObject:playArticulatedAnimation(clipName), 'Could not play preview clip: ' .. clipName)
    end

    world = box2d:new(0,-90.8,10,10,3,1)
    assert(world, 'Could not create Box2D preview world')
    local width,height,depth = meshObject:getSize()
    local centerX,centerY,centerZ = meshObject:getAABBCenter(true)
    centerX,centerY,centerZ = centerX or 0,centerY or 0,centerZ or 0
    local groundHeight = assetType == 'sprite' and math.max((height or 300) * 0.12,30) or
        math.max((height or 300) * 0.08,20)
    local groundWidth = assetType == 'sprite' and math.max((width or 300) * 3,1500) or
        math.max((width or 300) * 2,1000)
    local groundY = centerY - (height or 300) * 0.5 - groundHeight * 0.5
    ground = shape:new(assetType == 'sprite' and '2dw' or '3d',centerX,groundY,centerZ)
    ground:create('rectangle',groundWidth,groundHeight)
    ground:setColor(0.35,0.35,0.35,0.45)
    ground.alwaysOnTop = true
    assert(world:addStaticBody(ground), 'Could not add Box2D preview ground')

    local attached = world:attachRigPhysics(meshObject, {
        density=1.0,
        friction=0.3,
        restitution=0.0,
        facing=%d,
        facingAngleY=%0.9g,
        rotationZ=%0.9g,
        replaceExisting=true,
    })
    assert(attached and attached.colliderCount > 0, 'Could not attach native PHYSICS_RIG')

    if assetType == 'sprite' then
        camera = mbm.getCamera('2d')
        camera:setPos(centerX,centerY)
    else
        camera = mbm.getCamera('3d')
        local distance = math.max(width or 300,height or 300,depth or 300) * 3.0
        cameraPosition = {x=centerX,y=centerY + (height or 300) * 0.1,z=centerZ + distance}
        cameraFocus = {x=centerX,y=centerY,z=centerZ}
        cameraSpeed = math.max(distance * 0.8,100)
        camera:setPos(cameraPosition.x,cameraPosition.y,cameraPosition.z)
        camera:setFocus(cameraFocus.x,cameraFocus.y,cameraFocus.z)
    end
    startTime = mbm.getTimeRun()
end

function onLoop(delta)
    local moveX = (cameraKeys.d and 1 or 0) - (cameraKeys.a and 1 or 0)
    local moveZ = (cameraKeys.w and 1 or 0) - (cameraKeys.s and 1 or 0)
    if assetType ~= 'sprite' and camera and (moveX ~= 0 or moveZ ~= 0) then
        local distance = cameraSpeed * math.max(delta or 0,0)
        cameraPosition.x = cameraPosition.x + moveX * distance
        cameraPosition.z = cameraPosition.z + moveZ * distance
        cameraFocus.x = cameraFocus.x + moveX * distance
        cameraFocus.z = cameraFocus.z + moveZ * distance
        camera:setPos(cameraPosition.x,cameraPosition.y,cameraPosition.z)
        camera:setFocus(cameraFocus.x,cameraFocus.y,cameraFocus.z)
    end
    if startTime and mbm.getTimeRun() - startTime > 86400 then mbm.quit() end
end

function onTouchDown(key,x,y)
    if key == 0 then
        beginObjectDrag(x,y)
    elseif key == 1 then
        pointer.rightDown = true
        pointer.rightMoved = false
        pointer.x,pointer.y = x,y
    end
end

function onTouchMove(key,x,y)
    if mouseJoint and key == 0 then
        setJointTarget(x,y)
        return
    end
    if pointer.rightDown and key == 1 then
        if math.abs(x - pointer.x) > 2 or math.abs(y - pointer.y) > 2 then
            pointer.rightMoved = true
        end
    end
end

function onTouchUp(key,x,y)
    if key == 0 then
        if mouseJoint then
            world:destroyJoint(draggedObject)
            mouseJoint = nil
            draggedObject = nil
        end
    elseif key == 1 then
        if pointer.rightDown and not pointer.rightMoved then
            local worldX,worldY = hitPlane(x,y)
            if worldX then addPreviewObject(worldX,worldY) end
        end
        pointer.rightDown = false
    end
end

function onKeyDown(key)
    if key == mbm.getKeyCode('ESC') then
        mbm.quit()
    elseif key == mbm.getKeyCode('A') then
        cameraKeys.a = true
    elseif key == mbm.getKeyCode('D') then
        cameraKeys.d = true
    elseif key == mbm.getKeyCode('W') then
        cameraKeys.w = true
    elseif key == mbm.getKeyCode('S') then
        cameraKeys.s = true
    end
end

function onKeyUp(key)
    if key == mbm.getKeyCode('A') then
        cameraKeys.a = false
    elseif key == mbm.getKeyCode('D') then
        cameraKeys.d = false
    elseif key == mbm.getKeyCode('W') then
        cameraKeys.w = false
    elseif key == mbm.getKeyCode('S') then
        cameraKeys.s = false
    end
end
]], meshPath,clipName,animationKind,config.assetType,config.addKind,config.addWidth,config.addHeight,config.addDepth,
        position.x,position.y,position.z,config.eulerX,config.eulerY,config.eulerZ,
        config.facing,config.facingAngleY,config.rotationZ)
end

function writeRigPhysicsPreview(path)
    local config = rigPhysicsPreviewConfig()
    if not config then
        tUtil.showMessageWarn(tLang.L('rig_simulation_preview_requires_rig'))
        return false
    end
    local file, errorMessage = io.open(path,'w')
    if not file then
        tUtil.showMessageWarn(tostring(errorMessage))
        return false
    end
    local ok, writeError = file:write(rigPhysicsPreviewSource(config))
    file:close()
    if not ok then
        tUtil.showMessageWarn(tostring(writeError))
        return false
    end
    return true
end

local writeRigPhysicsPreviewWithLocale = writeRigPhysicsPreview
writeRigPhysicsPreview = function(path)
    return tUtil.withNumericLocale(writeRigPhysicsPreviewWithLocale, path)
end

function runRigPhysicsPreview()
    local path = tUtil.getTemporaryFilePath('_rig_physics_box2d_preview.lua')
    if not writeRigPhysicsPreview(path) then return false end
    local width,height = mbm.getSizeScreen()
    tUtil.newInstance(math.max(320,math.floor(width or 1280)),math.max(240,math.floor(height or 720)),
        math.max(320,math.floor(width or 1280)),math.max(240,math.floor(height or 720)),path)
    tUtil.showMessage(tLang.L('rig_simulation_preview_started'))
    return true
end

function saveRigPhysicsPreviewAs()
    local path = mbm.saveFile(rigPhysicsPreviewDefaultPath(),'lua')
    if not path then return false end
    if not writeRigPhysicsPreview(path) then return false end
    tUtil.showMessage(string.format(tLang.L('rig_simulation_preview_saved'),path))
    return true
end

function saveRigPhysicsDefinition()
    if not tRigPhysics or not sLastEditorFileName or sLastEditorFileName == '' then
        return false
    end
    local debugMesh = meshDebug:new()
    if not debugMesh:load(sLastEditorFileName) then
        tUtil.showMessageWarn(string.format(tLang.L('failed_to_load_edit_fmt'),sLastEditorFileName))
        return false
    end
    local ok, saved = dpCall(function()
        if #tRigPhysics.colliders == 0 then
            debugMesh:clearPhysicsRig()
        else
            if not debugMesh:setPhysicsRig(tRigPhysics) then return false end
        end
        return debugMesh:save(sLastEditorFileName)
    end)
    if not ok or not saved then
        tUtil.showMessageWarn(string.format(tLang.L('failed_to_save_mesh_fmt'),sLastEditorFileName))
        return false
    end
    tRigPhysicsAuthoring.dirty = false
    tUtil.showMessage(tLang.L('physics_rig_saved_ok'))
    return true
end



function onSaveMesh()
    local activeWorktree = ensurePhysicsEditorState().activeWorktree
    if activeWorktree == 'rig_physics_skeletal_mesh' or
        activeWorktree == 'rig_physics_articulated_mesh' or
        activeWorktree == 'rig_physics_articulated_sprite' then
        saveRigPhysicsDefinition()
        return
    end
    if tRigPhysicsAuthoring and tRigPhysicsAuthoring.dirty then
        if not saveRigPhysicsDefinition() then return end
    end
    if ensurePhysicsEditorState().activeWorktree == 'render_bounds' then
        saveRenderBoundsMesh()
        return
    end
    if tInfoPhysics then
        if #tInfoPhysics > 0 then
            local tMeshDebug = meshDebug:new()
            if tMeshDebug:load(sLastEditorFileName) then
                tMeshDebug:setPhysicsColliders(tInfoPhysics)
                if tMeshDebug:save(sLastEditorFileName) then
                    tUtil.showMessage(tLang.L("physics_saved_ok"))
                else
                    tUtil.showMessageWarn(string.format(tLang.L("failed_to_save_mesh_fmt"), sLastEditorFileName))
                end
            else
                tUtil.showMessageWarn(string.format(tLang.L("failed_to_load_edit_fmt"), sLastEditorFileName))
            end
        else
            tUtil.showMessageWarn(tLang.L("no_physic_for_mesh"))
        end
    else
        tUtil.showMessageWarn(tLang.L("no_physics_load_first"))
    end
end

function updatePhysics(tPhysic)
    setupPhysics(tPhysic)
    tInfoPhysics:updateCircles()
end

function ensureCam3dState()
    if not camera3d then camera3d = mbm.getCamera('3d') end
    if type(tCam3d) ~= 'table' then
        tCam3d = {azimuth=0, elevation=0.4, distance=600, fx=0, fy=0, fz=0}
    else
        tCam3d.azimuth = tonumber(tCam3d.azimuth) or 0
        tCam3d.elevation = tonumber(tCam3d.elevation) or 0.4
        tCam3d.distance = tonumber(tCam3d.distance) or 600
        tCam3d.fx = tonumber(tCam3d.fx) or 0
        tCam3d.fy = tonumber(tCam3d.fy) or 0
        tCam3d.fz = tonumber(tCam3d.fz) or 0
    end
    return tCam3d
end

function cam3dGetPos(c)
    local x = c.fx + c.distance * math.cos(c.elevation) * math.sin(c.azimuth)
    local y = c.fy + c.distance * math.sin(c.elevation)
    local z = c.fz + c.distance * math.cos(c.elevation) * math.cos(c.azimuth)
    return x,y,z
end

function applyCam3d(c)
    if not camera3d then camera3d = mbm.getCamera('3d') end
    if not camera3d then return false end
    local x,y,z = cam3dGetPos(c)
    camera3d:setPos(x,y,z)
    camera3d:setFocus(c.fx,c.fy,c.fz)
end

-- Frames tCam3d around the currently loaded 3D mesh.
function initCam3dFraming()
    ensureCam3dState()
    if tBox2dSimulation and tBox2dSimulation.is3d and tBox2dSimulation.cameraFocus then
        local focus = tBox2dSimulation.cameraFocus
        tCam3d.fx,tCam3d.fy,tCam3d.fz = focus.x,focus.y,focus.z
        tCam3d.distance = tBox2dSimulation.cameraDistance
        tCam3d.azimuth,tCam3d.elevation = 0,0
        applyCam3d(tCam3d)
        return
    end
    local w,h,d = tMesh:getSize()
    if not w or w == 0 then w = 300 end
    if not h or h == 0 then h = 300 end
    if not d or d == 0 then d = 0 end
    tCam3d.fx, tCam3d.fy, tCam3d.fz = 0,0,0
    tCam3d.distance = math.max(w,h,d) * 2.5
    tCam3d.azimuth, tCam3d.elevation = 0, 0.4
    applyCam3d(tCam3d)

    -- Proportional to the mesh's own size, same convention as setupPhysics3d's handle-size fix --
    -- direct user feedback: after that fix, "the pivot (center of object)" (tAABBCenterMarker,
    -- plus tHighLightPoint's hover highlight right next to it) was still a fixed absolute size,
    -- so it kept dwarfing a genuinely small mesh. A fresh unique nickname each call (os.time() +
    -- math.random(), matching setupPhysics3d's own sUniqueName) is required -- shape:create()'s
    -- nickname is a shared MESH_MANAGER cache key, and os.time() alone is only 1-second
    -- resolution.
    local maxExtent = math.max(w,h,d)
    local hlSize    = math.max(maxExtent * 0.08, 0.01)
    local aabbSize  = math.max(maxExtent * 0.05, 0.01)
    local function freshName(prefix)
        return string.format('%s_%d_%d', prefix, os.time(), math.random(1,1000000))
    end
    -- SHAPE_MESH::loadCircle is a no-op once an instance already has geometry loaded
    -- (`if (this->mesh) return true;`), so calling :create() again on the same shape instance
    -- would silently do nothing -- resizing requires destroy/recreate.
    local function resizeMarker3d(size, segments, r,g,b, visible, namePrefix)
        local m = shape:new('3d')
        m:create('circle', size, size, segments, false, freshName(namePrefix))
        m:setColor(r,g,b)
        m.visible = visible
        -- These are hover/pivot handles drawn coincident with the edited mesh's own physics
        -- shapes/surface -- without this, depth test can bury them behind the mesh regardless
        -- of draw order (see RENDERIZABLE::isAlwaysOnTop's doc comment in renderizable.h).
        m.alwaysOnTop = true
        return m
    end

    -- A real '.msh' load already has 3D marker instances; resize/recreate them after the mesh
    -- dimensions are known.
    tHighLightPoint:destroy()
    tHighLightPoint = resizeMarker3d(hlSize, 18, 0,1,0, false, 'tHighLightPoint3d')
    tAABBCenterMarker:destroy()
    tAABBCenterMarker = resizeMarker3d(aabbSize, 12, 1,1,0, true, 'tAABBCenterMarker3d')
end

function initRigCameraProjection(projection)
    if not tMesh then return end
    ensureCam3dState()
    local center = rigSimulationMeshWorldCenter()
    local width,height,depth = tMesh:getSize()
    local distance = math.max(math.abs(width or 300),math.abs(height or 300),math.abs(depth or 300),100) * 2.5
    tCam3d.fx,tCam3d.fy,tCam3d.fz = center.x,center.y,center.z
    tCam3d.distance = distance
    tCam3d.azimuth,tCam3d.elevation = 0,0
    applyCam3d(tCam3d)
end

function cam3dGetPosition(c)
    return c.fx + c.distance * math.cos(c.elevation) * math.sin(c.azimuth),
           c.fy + c.distance * math.sin(c.elevation),
           c.fz + c.distance * math.cos(c.elevation) * math.cos(c.azimuth)
end

function updateCam3dKeyboard(delta)
    if cameraMove.forward == 0 and cameraMove.right == 0 and cameraMove.vertical == 0 then return end
    if tImGui.GetWantCaptureKeyboard() then return end
    if not camera3d then return end
    local speed = tCam3d.distance * 0.8 * math.max(delta or 0, 0)
    local dx, dz = 0, 0
    if cameraMove.forward ~= 0 or cameraMove.right ~= 0 then
        local fw, rg = camera3d:getNormal('F'), camera3d:getNormal('R')
        local fwLen = math.sqrt(fw.x * fw.x + fw.z * fw.z)
        local rgLen = math.sqrt(rg.x * rg.x + rg.z * rg.z)
        if fwLen > 1e-6 and rgLen > 1e-6 then
            dx = (fw.x / fwLen * cameraMove.forward + rg.x / rgLen * cameraMove.right) * speed
            dz = (fw.z / fwLen * cameraMove.forward + rg.z / rgLen * cameraMove.right) * speed
        end
    end
    tCam3d.fx = tCam3d.fx + dx
    tCam3d.fy = tCam3d.fy + cameraMove.vertical * speed
    tCam3d.fz = tCam3d.fz + dz
    applyCam3d(tCam3d)
end

function showCamera3dWindow()
    if not bIs3d or not tMesh then return end
    if not camera3d then camera3d = mbm.getCamera('3d') end
    if not camera3d then return end
    local screenW = mbm.getRealSizeScreen()
    tImGui.SetNextWindowPos({x=math.max(0,screenW-315),y=25}, tImGui.Flags('ImGuiCond_Once'))
    tImGui.SetNextWindowSize({x=310,y=410}, tImGui.Flags('ImGuiCond_Once'))
    tImGui.SetNextWindowSizeConstraints({x=270,y=260}, {x=600,y=800})
    local opened = tImGui.Begin(tLang.L('camera_panel') .. ' 3D##physicsCamera', false,
        tImGui.Flags('ImGuiWindowFlags_NoCollapse'))
    if opened then
        if tUtil.drawOrbitGizmo(tCam3d, {size=120}) then applyCam3d(tCam3d) end
        tImGui.Separator()
        local px, py, pz = cam3dGetPosition(tCam3d)
        tImGui.PushItemWidth(105)
        tImGui.Text(tLang.L('cam_position'))
        local xChanged, nx = tImGui.InputFloat('X##physicsCamPX', px, 0, 0, '%.3f', 0)
        tImGui.SameLine()
        local yChanged, ny = tImGui.InputFloat('Y##physicsCamPY', py, 0, 0, '%.3f', 0)
        local zChanged, nz = tImGui.InputFloat('Z##physicsCamPZ', pz, 0, 0, '%.3f', 0)
        if xChanged or yChanged or zChanged then
            nx, ny, nz = xChanged and nx or px, yChanged and ny or py, zChanged and nz or pz
            local dx, dy, dz = nx - tCam3d.fx, ny - tCam3d.fy, nz - tCam3d.fz
            local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
            if distance > 1e-6 then
                tCam3d.distance = distance
                tCam3d.elevation = math.asin(math.max(-1, math.min(1, dy / distance)))
                tCam3d.azimuth = math.atan(dx, dz)
                applyCam3d(tCam3d)
            end
        end
        tImGui.Text(tLang.L('cam_focus'))
        local step = math.max(tCam3d.distance * 0.0025, 0.0001)
        local fxChanged, nfx = tImGui.DragFloat('X##physicsCamFX', tCam3d.fx, step, 0, 0, '%.3f')
        tImGui.SameLine()
        local fyChanged, nfy = tImGui.DragFloat('Y##physicsCamFY', tCam3d.fy, step, 0, 0, '%.3f')
        local fzChanged, nfz = tImGui.DragFloat('Z##physicsCamFZ', tCam3d.fz, step, 0, 0, '%.3f')
        tImGui.PopItemWidth()
        if fxChanged then tCam3d.fx = nfx end
        if fyChanged then tCam3d.fy = nfy end
        if fzChanged then tCam3d.fz = nfz end
        if fxChanged or fyChanged or fzChanged then applyCam3d(tCam3d) end
        if tImGui.Button(tLang.L('reset_camera') .. '##physicsCamReset') then
            initCam3dFraming()
        end
        tImGui.TextDisabled(tLang.L('cam_hint_3d'))
        tImGui.TextDisabled(tLang.L('cam_hint_keyboard'))
        tImGui.TextDisabled('Scroll: zoom')
    end
    tImGui.End()
end

function onRender(tShape, vertex, uv, index_read_only)
    if tShape.vertex == nil then
        tShape.vertex = vertex
    end
    if tShape.pendingVertices then
        local pending = tShape.pendingVertices
        local total = math.min(#tShape.vertex, math.floor(#pending / 2))
        for i=1,total do
            local index = (i - 1) * 2 + 1
            tShape.vertex[i].x = pending[index]
            tShape.vertex[i].y = pending[index + 1]
        end
        tShape.pendingVertices = nil
    end
    vertex = tShape.vertex
    return vertex,uv
end

function computeRenderBoundsFromGeometry(meshD)
    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    local total = 0
    local totalFrames = tonumber(meshD:getTotalFrame()) or 0
    for frame=1,totalFrames do
        local totalSubsets = tonumber(meshD:getTotalSubset(frame)) or 0
        for subset=1,totalSubsets do
            local totalVertices = tonumber(meshD:getTotalVertex(frame,subset)) or 0
            for vertex=1,totalVertices do
                local point = meshD:getVertex(frame,subset,vertex)
                if point then
                    local z = point.z or 0
                    minX, minY, minZ = math.min(minX,point.x), math.min(minY,point.y), math.min(minZ,z)
                    maxX, maxY, maxZ = math.max(maxX,point.x), math.max(maxY,point.y), math.max(maxZ,z)
                    total = total + 1
                end
            end
        end
    end
    if total == 0 then return nil end
    return {minX=minX,minY=minY,minZ=minZ,maxX=maxX,maxY=maxY,maxZ=maxZ}
end

function destroyRenderBoundsVisual()
    if tRenderBoundsVisual then
        tRenderBoundsVisual:destroy()
        tRenderBoundsVisual = nil
    end
    for _,handle in ipairs(tRenderBoundsHandles or {}) do
        handle:destroy()
    end
    tRenderBoundsHandles = {}
    tRenderBoundsDragging = nil
end

function renderBoundsPoints(bounds)
    if bIs3d then
        local p = {
            {bounds.minX,bounds.minY,bounds.minZ}, {bounds.maxX,bounds.minY,bounds.minZ},
            {bounds.maxX,bounds.maxY,bounds.minZ}, {bounds.minX,bounds.maxY,bounds.minZ},
            {bounds.minX,bounds.minY,bounds.maxZ}, {bounds.maxX,bounds.minY,bounds.maxZ},
            {bounds.maxX,bounds.maxY,bounds.maxZ}, {bounds.minX,bounds.maxY,bounds.maxZ},
        }
        local edges = {1,2,2,3,3,4,4,1,5,6,6,7,7,8,8,5,1,5,2,6,3,7,4,8}
        local points = {}
        for _,index in ipairs(edges) do
            points[#points+1] = p[index][1]
            points[#points+1] = p[index][2]
            points[#points+1] = p[index][3]
        end
        return points
    end
    return {bounds.minX,bounds.minY,bounds.maxX,bounds.minY,
            bounds.maxX,bounds.maxY,bounds.minX,bounds.maxY,bounds.minX,bounds.minY}
end

function updateRenderBoundsVisual()
    if not tRenderBounds then
        destroyRenderBoundsVisual()
        return
    end
    local mode = bIs3d and '3d' or '2dw'
    if tRenderBoundsVisual and tRenderBoundsVisualMode ~= mode then
        destroyRenderBoundsVisual()
    end
    if not tRenderBoundsVisual then
        tRenderBoundsVisual = line:new(mode,0,0,0)
        tRenderBoundsVisual:add(renderBoundsPoints(tRenderBounds))
        tRenderBoundsVisual:setColor(1,0.75,0.1,0.9)
        tRenderBoundsVisual.alwaysOnTop = true
        tRenderBoundsVisualMode = mode
    else
        tRenderBoundsVisual:set(renderBoundsPoints(tRenderBounds),1)
    end
    if not bIs3d then
        local visualScale = tMesh and tMesh.sx or 1
        tRenderBoundsVisual:setScale(visualScale,visualScale,visualScale)
    end
    tRenderBoundsVisual.visible = ensurePhysicsEditorState().activeWorktree == 'render_bounds'
    if bIs3d then
        for _,handle in ipairs(tRenderBoundsHandles) do handle.visible = false end
        return
    end
    if #tRenderBoundsHandles == 0 then
        for i=1,4 do
            local handle = shape:new('2dw')
            handle:create('circle',18,18,12,false,
                string.format('renderBoundsHandle_%d_%d',os.time(),i))
            handle:setColor(1,0,1,0.9)
            handle.alwaysOnTop = true
            tRenderBoundsHandles[i] = handle
        end
    end
    local visualScale = tMesh and tMesh.sx or 1
    local positions = {
        {tRenderBounds.minX,tRenderBounds.minY},
        {tRenderBounds.minX,tRenderBounds.maxY},
        {tRenderBounds.maxX,tRenderBounds.maxY},
        {tRenderBounds.maxX,tRenderBounds.minY},
    }
    local handlesVisible = ensurePhysicsEditorState().activeWorktree == 'render_bounds'
    for i,position in ipairs(positions) do
        tRenderBoundsHandles[i]:setPos(position[1] * visualScale,position[2] * visualScale)
        tRenderBoundsHandles[i].visible = handlesVisible
    end
end

function renderBoundsHandleAt(x,y)
    if bIs3d or ensurePhysicsEditorState().activeWorktree ~= 'render_bounds' then return 0 end
    for i,handle in ipairs(tRenderBoundsHandles or {}) do
        if handle.visible and handle:isOver(x,y) then return i end
    end
    return 0
end

function moveRenderBoundsHandle(index,x,y)
    if not tRenderBounds or index == nil or index == 0 then return end
    local worldX,worldY = mbm.to2dw(x,y)
    local visualScale = math.max(tMesh and tMesh.sx or 1,0.0001)
    local localX,localY = worldX / visualScale, worldY / visualScale
    local epsilon = 0.001
    if index == 1 then
        tRenderBounds.minX = math.min(localX,tRenderBounds.maxX - epsilon)
        tRenderBounds.minY = math.min(localY,tRenderBounds.maxY - epsilon)
    elseif index == 2 then
        tRenderBounds.minX = math.min(localX,tRenderBounds.maxX - epsilon)
        tRenderBounds.maxY = math.max(localY,tRenderBounds.minY + epsilon)
    elseif index == 3 then
        tRenderBounds.maxX = math.max(localX,tRenderBounds.minX + epsilon)
        tRenderBounds.maxY = math.max(localY,tRenderBounds.minY + epsilon)
    elseif index == 4 then
        tRenderBounds.maxX = math.max(localX,tRenderBounds.minX + epsilon)
        tRenderBounds.minY = math.min(localY,tRenderBounds.maxY - epsilon)
    end
    tRenderBoundsDirty = true
    tRenderBoundsSource = 'explicit'
    updateRenderBoundsVisual()
end

function loadRenderBoundsEditor()
    if not tMesh or not sLastEditorFileName or sLastEditorFileName == '' then return false end
    if tRenderBoundsDebug and tRenderBoundsPath == sLastEditorFileName then
        if tRenderBounds and not tRenderBoundsVisual then updateRenderBoundsVisual() end
        if tRenderBoundsVisual then
            tRenderBoundsVisual.visible = ensurePhysicsEditorState().activeWorktree == 'render_bounds'
        end
        return true
    end
    destroyRenderBoundsVisual()
    tRenderBounds = nil
    tRenderBoundsPath = nil
    tRenderBoundsSource = nil
    tRenderBoundsDebug = meshDebug:new()
    if not tRenderBoundsDebug:load(sLastEditorFileName) then
        tRenderBoundsDebug = nil
        tUtil.showMessageWarn(tLang.L('physics_render_bounds_load_failed'))
        return false
    end
    local persisted = tRenderBoundsDebug:getRenderBounds()
    if persisted then
        tRenderBounds = {
            minX=persisted.min.x,minY=persisted.min.y,minZ=persisted.min.z,
            maxX=persisted.max.x,maxY=persisted.max.y,maxZ=persisted.max.z,
        }
        tRenderBoundsSource = 'explicit'
    else
        tRenderBoundsSource = 'missing'
    end
    tRenderBoundsPath = sLastEditorFileName
    tRenderBoundsDirty = false
    updateRenderBoundsVisual()
    return true
end

function saveRenderBoundsMesh()
    if not tRenderBoundsDebug or not tRenderBounds then
        tUtil.showMessageWarn(tLang.L(tRenderBoundsDebug and
            'physics_render_bounds_save_requires_bounds' or 'physics_render_bounds_load_first'))
        return
    end
    local minZ = bIs3d and tRenderBounds.minZ or 0
    local maxZ = bIs3d and tRenderBounds.maxZ or 0
    if not tRenderBoundsDebug:setRenderBounds(
            {x=tRenderBounds.minX,y=tRenderBounds.minY,z=minZ},
            {x=tRenderBounds.maxX,y=tRenderBounds.maxY,z=maxZ}) then
        tUtil.showMessageWarn(tLang.L('physics_render_bounds_invalid'))
        return
    end
    if tRenderBoundsDebug:save(sLastEditorFileName,false,false,false,false,false,true) then
        tRenderBoundsDirty = false
        tRenderBoundsSource = 'explicit'
        tUtil.showMessage(tLang.L('physics_render_bounds_saved'))
    else
        tUtil.showMessageWarn(tLang.L('physics_render_bounds_save_failed'))
    end
end

function resetRenderBoundsToGeometry()
    if not tRenderBoundsDebug then return false end
    local geometryBounds = computeRenderBoundsFromGeometry(tRenderBoundsDebug)
    if not geometryBounds then return false end
    if not bIs3d then
        geometryBounds.minZ = 0
        geometryBounds.maxZ = 0
    end
    tRenderBounds = {
        minX=geometryBounds.minX,
        minY=geometryBounds.minY,
        minZ=geometryBounds.minZ,
        maxX=geometryBounds.maxX,
        maxY=geometryBounds.maxY,
        maxZ=geometryBounds.maxZ,
    }
    tRenderBoundsDirty = true
    tRenderBoundsSource = 'geometry'
    updateRenderBoundsVisual()
    return true
end

function showRenderBoundsWorktree()
    if not loadRenderBoundsEditor() then return end
    tImGui.Text(tLang.L('physics_render_bounds_envelope'))
    if not tRenderBounds then
        tImGui.TextDisabled(string.format(tLang.L('physics_render_bounds_source_fmt'),
            tostring(tRenderBoundsSource or 'missing')))
        tImGui.TextWrapped(tLang.L('physics_render_bounds_missing'))
        if tImGui.Button(tLang.L('physics_render_bounds_calculate_geometry') .. '##renderBoundsCalculate') then
            if resetRenderBoundsToGeometry() then
                tUtil.showMessage(tLang.L('physics_render_bounds_derived'))
            else
                tUtil.showMessageWarn(tLang.L('physics_render_bounds_calculate_failed'))
            end
        end
        tImGui.SameLine()
        tImGui.BeginDisabled(true)
        tImGui.Button(tLang.L('save_mesh') .. '##renderBoundsSave')
        tImGui.EndDisabled()
        tImGui.SameLine()
        if tImGui.Button(tLang.L('physics_render_bounds_reload') .. '##renderBoundsReload') then
            tRenderBoundsPath = nil
            loadRenderBoundsEditor()
        end
        tImGui.TextDisabled(tLang.L('physics_render_bounds_changes'))
        return
    end
    local bounds = tRenderBounds
    local extentX = math.max(bounds.maxX - bounds.minX,0.001)
    local extentY = math.max(bounds.maxY - bounds.minY,0.001)
    local extentZ = math.max(bounds.maxZ - bounds.minZ,0.001)
    local step = math.max(math.max(extentX,math.max(extentY,extentZ)) * 0.01,0.001)
    tImGui.TextDisabled(string.format(tLang.L('physics_render_bounds_source_fmt'),
        tostring(tRenderBoundsSource or 'unknown')))
    tImGui.TextDisabled(tLang.L('physics_render_bounds_validity'))
    local changed = false
    local minChanged,newMinX = tImGui.DragFloat('Min X##renderBoundsMinX',bounds.minX,step,0,0,'%.3f')
    local maxChanged,newMaxX = tImGui.DragFloat('Max X##renderBoundsMaxX',bounds.maxX,step,0,0,'%.3f')
    if minChanged then bounds.minX = math.min(newMinX,bounds.maxX); changed = true end
    if maxChanged then bounds.maxX = math.max(newMaxX,bounds.minX); changed = true end
    local minYChanged,newMinY = tImGui.DragFloat('Min Y##renderBoundsMinY',bounds.minY,step,0,0,'%.3f')
    local maxYChanged,newMaxY = tImGui.DragFloat('Max Y##renderBoundsMaxY',bounds.maxY,step,0,0,'%.3f')
    if minYChanged then bounds.minY = math.min(newMinY,bounds.maxY); changed = true end
    if maxYChanged then bounds.maxY = math.max(newMaxY,bounds.minY); changed = true end
    if bIs3d then
        local minZChanged,newMinZ = tImGui.DragFloat('Min Z##renderBoundsMinZ',bounds.minZ,step,0,0,'%.3f')
        local maxZChanged,newMaxZ = tImGui.DragFloat('Max Z##renderBoundsMaxZ',bounds.maxZ,step,0,0,'%.3f')
        if minZChanged then bounds.minZ = math.min(newMinZ,bounds.maxZ); changed = true end
        if maxZChanged then bounds.maxZ = math.max(newMaxZ,bounds.minZ); changed = true end
    else
        bounds.minZ, bounds.maxZ = 0, 0
    end
    if changed then
        tRenderBoundsDirty = true
        tRenderBoundsSource = 'explicit'
        updateRenderBoundsVisual()
    end
    local cx = (bounds.minX + bounds.maxX) * 0.5
    local cy = (bounds.minY + bounds.maxY) * 0.5
    local cz = (bounds.minZ + bounds.maxZ) * 0.5
    if bIs3d then
        tImGui.Text(string.format(tLang.L('physics_render_bounds_center_fmt'),cx,cy,cz))
        tImGui.Text(string.format(tLang.L('physics_render_bounds_size_fmt'),
            bounds.maxX-bounds.minX,bounds.maxY-bounds.minY,bounds.maxZ-bounds.minZ))
    else
        tImGui.Text(string.format(tLang.L('physics_render_bounds_center_2d_fmt'),cx,cy))
        tImGui.Text(string.format(tLang.L('physics_render_bounds_size_2d_fmt'),
            bounds.maxX-bounds.minX,bounds.maxY-bounds.minY))
    end
    if tImGui.Button(tLang.L('physics_render_bounds_reset_geometry') .. '##renderBoundsReset') then
        if resetRenderBoundsToGeometry() then
            bounds = tRenderBounds
            tUtil.showMessage(tLang.L('physics_render_bounds_derived'))
        else
            tUtil.showMessageWarn(tLang.L('physics_render_bounds_calculate_failed'))
        end
    end
    if tImGui.Button(tLang.L('save_mesh') .. '##renderBoundsSave') then saveRenderBoundsMesh() end
    tImGui.SameLine()
    if tImGui.Button(tLang.L('physics_render_bounds_reload') .. '##renderBoundsReload') then
        tRenderBoundsPath = nil
        loadRenderBoundsEditor()
    end
    tImGui.TextDisabled(tLang.L('physics_render_bounds_changes'))
end

function isPhysicsEditorVisible(tInfoPhysic)
    return tInfoPhysic.bEditorVisible ~= false
end

function syncPhysicsEditorVisibility(tInfoPhysic)
    local bVisible = isPhysicsEditorVisible(tInfoPhysic)
    if tInfoPhysic.tLine then
        tInfoPhysic.tLine.visible = bVisible
    end
    if tInfoPhysic.tShape then
        tInfoPhysic.tShape.visible = bVisible and tInfoPhysic.bSelected == true
    end
    local tHandles = tInfoPhysic.tHandles
    if tHandles then
        local bShowHandles = bVisible and tInfoPhysic.bSelected == true
        if tHandles.move then tHandles.move.visible = bShowHandles end
        if tHandles.resize then tHandles.resize.visible = bShowHandles end
        if tHandles.corners then
            for pointKey,handle in pairs(tHandles.corners) do
                handle.visible = bShowHandles
                if tInfoPhysic.selectedPoint == pointKey then
                    handle:setColor(1,0,1,1)
                else
                    handle:setColor(0,1,1,1)
                end
            end
        end
        if tHandles.resizeAxes then
            for _,handle in pairs(tHandles.resizeAxes) do handle.visible = bShowHandles end
        end
        if tHandles.pointAxes then
            for pointKey,axes in pairs(tHandles.pointAxes) do
                local bShowPointAxes = bShowHandles
                    and (tInfoPhysic.selectedPoint == nil or tInfoPhysic.selectedPoint == pointKey)
                for _,axisHandle in pairs(axes) do
                    if axisHandle.line then axisHandle.line.visible = bShowPointAxes end
                end
            end
        end
    end
end

function physicsInputFloat(label,value,bHighlight,step,stepFast,format,flags)
    if bHighlight then
        tImGui.PushStyleColor('ImGuiCol_Text',{r=1,g=1,b=0,a=1})
    end
    local result,newValue = tImGui.InputFloat(label,value,step,stepFast,format,flags)
    if bHighlight then
        tImGui.PopStyleColor(1)
    end
    return result,newValue
end

function physicsEditorMouseCaptured()
    return tImGui.GetWantCaptureMouse() or tImGui.IsAnyWindowHovered()
        or (tImGui.IsAnyItemActive and tImGui.IsAnyItemActive())
end

function pickSkeletalRigPhysicsBone(x,y)
    local targets=tRigPhysicsTargetCatalog
    local bones=targets and targets.bones or {}
    if #bones==0 or not tMesh then return nil end
    local ok,ox,oy,oz,dx,dy,dz=pcall(mbm.getPickRay,x,y)
    if not ok then return nil end
    local position=tMesh:getPos() or {}
    local angle=tMesh:getAngle() or {}
    local scaleValue=tMesh:getScale() or {}
    local extent=rigPhysicsSkeletonExtent(targets)
    local maximumScale=math.max(math.abs(scaleValue.x or 1),math.abs(scaleValue.y or 1),
        math.abs(scaleValue.z or 1))
    local pickRadius=math.max(extent*0.012,0.002)*maximumScale
    return tRigPhysicsTargets.pickBone(bones,{x=ox,y=oy,z=oz},{x=dx,y=dy,z=dz},{
        position=position,angle=angle,scale=scaleValue,radius=pickRadius,
        jointRadius=function(bone)
            return tSkeletalVisual.getJointDisplayRadius(bone.radius,extent)*maximumScale
        end,
    })
end


function setupPhysics2d(tInfoPhysic)
    local tShape = nil
    local tLine = nil
    if tInfoPhysic.tLine == nil then
        tLine             = line:new('2dw')
        tInfoPhysic.tLine = tLine
        tInfoPhysic.tLineIs3d = false
        tLine:add({0,0,0,0})
    else
        tLine = tInfoPhysic.tLine
    end

    if tInfoPhysic.destroy == nil then
        tInfoPhysic.destroy = function(self)
            self.tShape:destroy()
            self.tLine:destroy()

        end
    end

    if tInfoPhysic.type == 'cube' then
        tInfoPhysic.type_info = 'rectangle'
        local x,y,w,h = tInfoPhysic.x,tInfoPhysic.y,tInfoPhysic.width * 0.5, tInfoPhysic.height * 0.5
        local tPoints = {   (x - w) * scale, (y - h) * scale,
                            (x - w) * scale, (y + h) * scale,
                            (x + w) * scale, (y + h) * scale,
                            (x + w) * scale, (y - h) * scale,
                            (x - w) * scale, (y - h) * scale}

        tInfoPhysic.tPoints   = tPoints
                            
        
        if tInfoPhysic.tShape == nil then
            tShape               = shape:new('2dw')
            local sUniqueName    = tostring(os.time()) .. tostring(os.clock()) .. tostring(math.random())
            local dynamic_mode   = true
            local total_triangle = 2
            tInfoPhysic.tShape   = tShape
            tShape:create('RECTANGLE', tInfoPhysic.width, tInfoPhysic.height , total_triangle, dynamic_mode, sUniqueName)
            tShape:onRender(onRender)
            tShape:setColor(0,1,0,0.1)

            tInfoPhysic.isOver = function (self,x,y)
                local x,y = mbm.to2dw(x,y)
                if x < self.tPoints[1] then return false end
                if x > self.tPoints[5] then return false end
                if y < self.tPoints[2] then return false end
                if y > self.tPoints[4] then return false end
                return true
            end

            tInfoPhysic.moveFrame = function(self,x_diff,y_diff,x,y)
                local tPoints = self.tPoints
                local vertex  = self.tShape.vertex
                for i=1, #vertex do
                    vertex[i].x = vertex[i].x + x_diff
                    vertex[i].y = vertex[i].y - y_diff
                end
                tPoints[1] = vertex[1].x
                tPoints[2] = vertex[1].y
                tPoints[3] = vertex[2].x
                tPoints[4] = vertex[2].y
                tPoints[7] = vertex[3].x
                tPoints[8] = vertex[3].y
                tPoints[5] = vertex[4].x
                tPoints[6] = vertex[4].y
                tPoints[9] = tPoints[1]
                tPoints[10] = tPoints[2]

                tLine:set(tPoints,1)
                local width  = (vertex[3].x - vertex[1].x)
                local height = (vertex[2].y - vertex[1].y)
                self.width  = width  / scale
                self.height = height / scale
                self.x = self.x + x_diff / scale
                self.y = self.y - y_diff / scale
            end
    
            tInfoPhysic.editByCirclePosition = function(self,x,y,index_circle,tCircles)
                local x,y = mbm.to2dw(x,y)
                local vertex  = self.tShape.vertex
                local tPoints = self.tPoints
--[[
            2 vertex         4 vertex
    2 point +---------------+ 3 point
            |\              |
            |  \      2T    | 
            |    \          | 
            |      \        | 
            |        \      | 
            |   1T     \    | 
            |            \  | 
            |              \| 
   1 point +---------------+ 4 point
            1  vertex        3 vertex

            index = {1,2,3, 3,2,4} (apply to vertex only)
]]--
                local diff_x = 0
                local diff_y = 0
                if index_circle == 1 or index_circle == 2 then
                    diff_x = x - vertex[1].x
                else
                    diff_x = vertex[3].x - x
                end
                local x_left  = vertex[1].x + diff_x
                local x_right = vertex[3].x - diff_x
                if x_left < x_right then
                    vertex[1].x = vertex[1].x + diff_x
                    vertex[2].x = vertex[2].x + diff_x
                    
                    vertex[3].x = vertex[3].x - diff_x
                    vertex[4].x = vertex[4].x - diff_x

                    self.width = (vertex[3].x - vertex[1].x) / scale
                end
                if index_circle == 1 or index_circle == 4 then
                    diff_y  = y - vertex[1].y
                else
                    diff_y  = vertex[2].y - y
                end

                local y_down  = vertex[1].y + diff_y
                local y_up    = vertex[2].y - diff_y
                if y_down < y_up then
                    vertex[1].y = vertex[1].y + diff_y
                    vertex[3].y = vertex[3].y + diff_y
                    
                    vertex[2].y = vertex[2].y - diff_y
                    vertex[4].y = vertex[4].y - diff_y
                    
                    self.height = (vertex[2].y - vertex[1].y) / scale
                end

                tCircles[1]:setPos(vertex[1].x,vertex[1].y)
                tCircles[2]:setPos(vertex[2].x,vertex[2].y)
                tCircles[3]:setPos(vertex[4].x,vertex[4].y)
                tCircles[4]:setPos(vertex[3].x,vertex[3].y)

                tPoints[1] = vertex[1].x
                tPoints[2] = vertex[1].y
                tPoints[3] = vertex[2].x
                tPoints[4] = vertex[2].y
                tPoints[7] = vertex[3].x
                tPoints[8] = vertex[3].y
                tPoints[5] = vertex[4].x
                tPoints[6] = vertex[4].y
                tPoints[9] = tPoints[1]
                tPoints[10] = tPoints[2]

                tLine:set(tPoints,1)
            end
        else
            tShape              = tInfoPhysic.tShape
            local vertex        = tShape.vertex
            if vertex then
                vertex[1].x = tPoints[1]
                vertex[1].y = tPoints[2]
                vertex[2].x = tPoints[3]
                vertex[2].y = tPoints[4]
                vertex[3].x = tPoints[7]
                vertex[3].y = tPoints[8]
                vertex[4].x = tPoints[5]
                vertex[4].y = tPoints[6]
            else
                tShape.pendingVertices = {
                    tPoints[1],tPoints[2], tPoints[3],tPoints[4],
                    tPoints[7],tPoints[8], tPoints[5],tPoints[6]
                }
            end
        end

        tLine:set(tPoints,1)
        
    elseif tInfoPhysic.type == 'sphere' then
        tInfoPhysic.type_info = 'circle'

        local tPoints = {}
        for i=1, 361, 90 do
            local x = ((math.sin(math.rad(i)) * tInfoPhysic.ray) * scale) + (tInfoPhysic.x * scale) ;
            local y = ((math.cos(math.rad(i)) * tInfoPhysic.ray) * scale) + (tInfoPhysic.y * scale) ;
            table.insert(tPoints,x)
            table.insert(tPoints,y)
        end

        tInfoPhysic.tPoints   = tPoints

        if tInfoPhysic.tShape == nil then

            tInfoPhysic.getCircleLine = function(self)
                local tPointsLine = {}
                for i=1, 361 do
                    
                    local x = ((math.sin(math.rad(i)) * self.ray) * scale) + (self.x * scale) ;
                    local y = ((math.cos(math.rad(i)) * self.ray) * scale) + (self.y * scale) ;

                    table.insert(tPointsLine,x)
                    table.insert(tPointsLine,y)
                end
                return tPointsLine
            end

            tShape               = shape:new('2dw')
            local sUniqueName    = tostring(os.time()) .. tostring(os.clock()) .. tostring(math.random())
            local dynamic_mode   = true
            local total_triangle = 360
            tInfoPhysic.tShape   = tShape
            tShape:create('CIRCLE', tInfoPhysic.ray * 2.0, tInfoPhysic.ray * 2.0 , total_triangle, dynamic_mode, sUniqueName)
            tShape:onRender(onRender)
            tShape:setColor(0,1,0,0.1)

            tInfoPhysic.isOver = function (self,x,y)
                local x,y = mbm.to2dw(x,y)
                return (x - self.x * scale)^2 + (y - self.y * scale)^2 < (self.ray * scale) ^2
            end

            tInfoPhysic.moveFrame = function(self,x_diff,y_diff,x,y)
                local tPoints = self.tPoints
                local vertex  = self.tShape.vertex
                local index_line = 3
                tPoints[1] = tPoints[1] + x_diff
                tPoints[2] = tPoints[2] + y_diff
                for i=1, #vertex do
                    vertex[i].x = vertex[i].x + x_diff
                    vertex[i].y = vertex[i].y - y_diff
                    tPoints[index_line] = vertex[i].x
                    tPoints[index_line+1] = vertex[i].y
                    index_line = index_line + 2
                end
                self.x = self.x + x_diff / scale
                self.y = self.y - y_diff / scale
            end

            tInfoPhysic.editByCirclePosition = function(self,x,y,index_circle,tCircles)
                local x,y = mbm.to2dw(x,y)
                vector_aux:set(x / scale,y / scale)
                vector_aux:sub(self.x,self.y)
                self.ray = vector_aux.len
                local tPointsLine = self:getCircleLine()
                self.tLine:set(tPointsLine,1)

                local j = 1
                local tPoints = {}
                for i=1, 360, 90 do
                    local x = ((math.sin(math.rad(i)) * self.ray) * scale) + (self.x * scale) ;
                    local y = ((math.cos(math.rad(i)) * self.ray) * scale) + (self.y * scale) ;

                    tCircles[j]:setPos(x,y)
                    j = j +1
                end
            end                    
        else
            local vertex        = tInfoPhysic.tShape.vertex
            if not vertex then
                tInfoPhysic.tShape.pendingVertices = tInfoPhysic:getCircleLine()
            else
                vertex[1].x = tInfoPhysic.x
                vertex[1].y = tInfoPhysic.y
            end
            local tPointsLine   = tInfoPhysic:getCircleLine()

            if vertex then
                local j = 1
                for i=1, #vertex do
                    local x = tPointsLine[j]
                    local y = tPointsLine[j+1]
                    vertex[i].x = x
                    vertex[i].y = y
                    j = j + 2
                end
            end
        end

        local tPointsLine = tInfoPhysic:getCircleLine()
        tLine:set(tPointsLine,1)
        
    elseif tInfoPhysic.type == 'triangle' then

        tInfoPhysic.type_info = 'triangle'
        local tPoints = {   tInfoPhysic.a.x * scale, tInfoPhysic.a.y * scale,
                            tInfoPhysic.b.x * scale, tInfoPhysic.b.y * scale,
                            tInfoPhysic.c.x * scale, tInfoPhysic.c.y * scale,
                            tInfoPhysic.a.x * scale, tInfoPhysic.a.y * scale}

        tInfoPhysic.tPoints   = tPoints
                            
        
        if tInfoPhysic.tShape == nil then
            tShape               = shape:new('2dw')
            local sUniqueName    = tostring(os.time()) .. tostring(os.clock()) .. tostring(math.random())
            local dynamic_mode   = true
            tInfoPhysic.tShape   = tShape
            local tmpVertex = {tInfoPhysic.a.x,tInfoPhysic.a.y,tInfoPhysic.b.x,tInfoPhysic.b.y,tInfoPhysic.c.x,tInfoPhysic.c.y}
            tShape:create('TRIANGLE', tmpVertex , dynamic_mode, sUniqueName)
            tShape:onRender(onRender)
            tShape:setColor(0,1,0,0.1)
            tInfoPhysic.isOver = function (self,x,y)
                local px,py = mbm.to2dw(x,y)

                local function calTriangleArea(v1, v2, v3)
                    local det = ((v1.x - v3.x) * (v2.y - v3.y)) - ((v2.x - v3.x) * (v1.y - v3.y));
                    return (det * 0.5);
                end

                local  p1 = {x = self.tPoints[1],y = self.tPoints[2]}
                local  p2 = {x = self.tPoints[3],y = self.tPoints[4]}
                local  p3 = {x = self.tPoints[5],y = self.tPoints[6]}
                local area = calTriangleArea(p1,p2,p3)

                local s = 1/(2*area)*(p1.y*p3.x - p1.x*p3.y + (p3.y - p1.y)*px + (p1.x - p3.x)*py);
                local t = 1/(2*area)*(p1.x*p2.y - p1.y*p2.x + (p1.y - p2.y)*px + (p2.x - p1.x)*py);
                
                local a = (s > 0.0 and t > 0.0)
                local b = (1.0 - s - t) > 0.0
                return a and b

            end

            tInfoPhysic.moveFrame = function(self,x_diff,y_diff,x,y)
                local tPoints = self.tPoints
                local vertex  = self.tShape.vertex
                for i=1, #vertex do
                    vertex[i].x = vertex[i].x + x_diff
                    vertex[i].y = vertex[i].y - y_diff
                end
                tPoints[1] = vertex[1].x
                tPoints[2] = vertex[1].y
                tPoints[3] = vertex[2].x
                tPoints[4] = vertex[2].y
                tPoints[5] = vertex[3].x
                tPoints[6] = vertex[3].y
                tPoints[7] = vertex[1].x
                tPoints[8] = vertex[1].y

                tLine:set(tPoints,1)

                self.a.x = vertex[1].x / scale
                self.a.y = vertex[1].y / scale
                self.b.x = vertex[2].x / scale
                self.b.y = vertex[2].y / scale
                self.c.x = vertex[3].x / scale
                self.c.y = vertex[3].y / scale
            end
    
            tInfoPhysic.editByCirclePosition = function(self,x,y,index_circle,tCircles)
                local x,y = mbm.to2dw(x,y)
                
                local vertex  = self.tShape.vertex
                local tPoints = self.tPoints
                vertex[index_circle].x = x
                vertex[index_circle].y = y
                
                tPoints[1] = vertex[1].x
                tPoints[2] = vertex[1].y
                tPoints[3] = vertex[2].x
                tPoints[4] = vertex[2].y
                tPoints[5] = vertex[3].x
                tPoints[6] = vertex[3].y
                tPoints[7] = vertex[1].x
                tPoints[8] = vertex[1].y

                tLine:set(tPoints,1)

                tCircles[index_circle]:setPos(x,y)

                self.a.x = vertex[1].x / scale
                self.a.y = vertex[1].y / scale
                self.b.x = vertex[2].x / scale
                self.b.y = vertex[2].y / scale
                self.c.x = vertex[3].x / scale
                self.c.y = vertex[3].y / scale
        
            end                    
        else
            local vertex        = tInfoPhysic.tShape.vertex
            if vertex then
                vertex[1].x = tPoints[1]
                vertex[1].y = tPoints[2]
                vertex[2].x = tPoints[3]
                vertex[2].y = tPoints[4]
                vertex[3].x = tPoints[5]
                vertex[3].y = tPoints[6]
            else
                tInfoPhysic.tShape.pendingVertices = {
                    tPoints[1],tPoints[2], tPoints[3],tPoints[4],
                    tPoints[5],tPoints[6]
                }
            end
        end

        tLine:set(tPoints,1)
    elseif tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' then
        tInfoPhysic.type_info = 'convex_polyhedron_8'
        -- box2d (2D) only ever reads the front quad a,b,c,d; keep e..h mirrored to it
        -- so the data stays well-formed if this same physic is later used on a 3D mesh.
        local tPoints = {   tInfoPhysic.a.x * scale, tInfoPhysic.a.y * scale,
                            tInfoPhysic.b.x * scale, tInfoPhysic.b.y * scale,
                            tInfoPhysic.c.x * scale, tInfoPhysic.c.y * scale,
                            tInfoPhysic.d.x * scale, tInfoPhysic.d.y * scale,
                            tInfoPhysic.a.x * scale, tInfoPhysic.a.y * scale}

        tInfoPhysic.tPoints = tPoints

        if tInfoPhysic.tShape == nil then
            tShape               = shape:new('2dw')
            local sUniqueName    = tostring(os.time()) .. tostring(os.clock()) .. tostring(math.random())
            tInfoPhysic.tShape   = tShape
            local vertsXY = {  tInfoPhysic.a.x,tInfoPhysic.a.y, tInfoPhysic.b.x,tInfoPhysic.b.y,
                                tInfoPhysic.c.x,tInfoPhysic.c.y, tInfoPhysic.d.x,tInfoPhysic.d.y}
            local idx     = {1,2,3, 1,3,4}
            tShape:createDynamicIndexed(vertsXY, idx, nil, sUniqueName)
            tShape:onRender(onRender)
            tShape:setColor(0,1,0,0.1)

            tInfoPhysic.isOver = function(self,x,y)
                local x,y = mbm.to2dw(x,y)
                local minX = math.min(self.a.x,self.b.x,self.c.x,self.d.x) * scale
                local maxX = math.max(self.a.x,self.b.x,self.c.x,self.d.x) * scale
                local minY = math.min(self.a.y,self.b.y,self.c.y,self.d.y) * scale
                local maxY = math.max(self.a.y,self.b.y,self.c.y,self.d.y) * scale
                return x >= minX and x <= maxX and y >= minY and y <= maxY
            end

            tInfoPhysic.moveFrame = function(self,x_diff,y_diff,x,y)
                local vertex = self.tShape.vertex
                for i=1,4 do
                    vertex[i].x = vertex[i].x + x_diff
                    vertex[i].y = vertex[i].y - y_diff
                end
                self.a.x, self.a.y = vertex[1].x / scale, vertex[1].y / scale
                self.b.x, self.b.y = vertex[2].x / scale, vertex[2].y / scale
                self.c.x, self.c.y = vertex[3].x / scale, vertex[3].y / scale
                self.d.x, self.d.y = vertex[4].x / scale, vertex[4].y / scale
                self.e.x, self.e.y = self.a.x, self.a.y
                self.f.x, self.f.y = self.b.x, self.b.y
                self.g.x, self.g.y = self.c.x, self.c.y
                self.h.x, self.h.y = self.d.x, self.d.y

                local tPoints = {  vertex[1].x,vertex[1].y, vertex[2].x,vertex[2].y,
                                    vertex[3].x,vertex[3].y, vertex[4].x,vertex[4].y,
                                    vertex[1].x,vertex[1].y}
                self.tPoints = tPoints
                tLine:set(tPoints,1)
            end

            tInfoPhysic.editByCirclePosition = function(self,x,y,index_circle,tCircles)
                local x,y = mbm.to2dw(x,y)
                local vertex = self.tShape.vertex
                vertex[index_circle].x = x
                vertex[index_circle].y = y

                local tPoints = {  vertex[1].x,vertex[1].y, vertex[2].x,vertex[2].y,
                                    vertex[3].x,vertex[3].y, vertex[4].x,vertex[4].y,
                                    vertex[1].x,vertex[1].y}
                self.tPoints = tPoints
                tLine:set(tPoints,1)
                tCircles[index_circle]:setPos(x,y)

                self.a.x, self.a.y = vertex[1].x / scale, vertex[1].y / scale
                self.b.x, self.b.y = vertex[2].x / scale, vertex[2].y / scale
                self.c.x, self.c.y = vertex[3].x / scale, vertex[3].y / scale
                self.d.x, self.d.y = vertex[4].x / scale, vertex[4].y / scale
                self.e.x, self.e.y = self.a.x, self.a.y
                self.f.x, self.f.y = self.b.x, self.b.y
                self.g.x, self.g.y = self.c.x, self.c.y
                self.h.x, self.h.y = self.d.x, self.d.y
            end
        else
            local vertex = tInfoPhysic.tShape.vertex
            if vertex then
                vertex[1].x, vertex[1].y = tInfoPhysic.a.x * scale, tInfoPhysic.a.y * scale
                vertex[2].x, vertex[2].y = tInfoPhysic.b.x * scale, tInfoPhysic.b.y * scale
                vertex[3].x, vertex[3].y = tInfoPhysic.c.x * scale, tInfoPhysic.c.y * scale
                vertex[4].x, vertex[4].y = tInfoPhysic.d.x * scale, tInfoPhysic.d.y * scale
            else
                tInfoPhysic.tShape.pendingVertices = {
                    tInfoPhysic.a.x * scale,tInfoPhysic.a.y * scale,
                    tInfoPhysic.b.x * scale,tInfoPhysic.b.y * scale,
                    tInfoPhysic.c.x * scale,tInfoPhysic.c.y * scale,
                    tInfoPhysic.d.x * scale,tInfoPhysic.d.y * scale
                }
            end
        end

        tLine:set(tPoints,1)
    end

    if tInfoPhysic.finishMoveFrame == nil then
        tInfoPhysic.finishMoveFrame = function(self,x,y) end
    end
    syncPhysicsEditorVisibility(tInfoPhysic)
end

local BOX_LETTERS = {'a','b','c','d','e','f','g','h'}

-- 8 points using the engine's CONVEX_POLYHEDRON_8 convention
-- (front face a,b,c,d @ +halfDepth, back face e,f,g,h @ -halfDepth), see include/core_mbm/shapes.h
function boxCorners(hw,hh,hd)
    return {
        {x=-hw,y=-hh,z= hd}, {x=-hw,y= hh,z= hd}, {x= hw,y= hh,z= hd}, {x= hw,y=-hh,z= hd},
        {x=-hw,y=-hh,z=-hd}, {x=-hw,y= hh,z=-hd}, {x= hw,y= hh,z=-hd}, {x= hw,y=-hh,z=-hd},
    }
end

-- 12 triangles (2 per face) covering a box defined by its 8 corners (a..h order)
function boxTriangleFaces(corners)
    local a,b,c,d,e,f,g,h = corners[1],corners[2],corners[3],corners[4],corners[5],corners[6],corners[7],corners[8]
    return {
        {a,b,c},{a,c,d}, -- front
        {h,g,f},{h,f,e}, -- back
        {e,f,b},{e,b,a}, -- left
        {d,c,g},{d,g,h}, -- right
        {b,f,g},{b,g,c}, -- top
        {e,a,d},{e,d,h}, -- bottom
    }
end

-- Returns the twelve edges of the a..h convention as independent line segments.
-- The points are the actual stored points, not an AABB generated from them.
function convexPolyhedronEdgePoints(points)
    local edges = {
        {1,2},{2,3},{3,4},{4,1}, -- front
        {5,6},{6,7},{7,8},{8,5}, -- back
        {1,5},{2,6},{3,7},{4,8}, -- depth
    }
    local result = {}
    for _,edge in ipairs(edges) do
        local p1, p2 = points[edge[1]], points[edge[2]]
        table.insert(result,p1.x); table.insert(result,p1.y); table.insert(result,p1.z)
        table.insert(result,p2.x); table.insert(result,p2.y); table.insert(result,p2.z)
    end
    return result
end

function convexPolyhedronVariableEdgePoints(points)
    return tConvexPreview.edgePoints(points)
end

-- Builds an invisible 3D box shape (used only as the translucent highlight fill /
-- source geometry for the wireframe; mouse hit-testing is a real ray-cast, see below,
-- since RENDERIZABLE:collide(x,y) approximates ray distance from an object's own Z,
-- which only holds up for cameras looking straight down +Z -- not an arbitrary orbit).
function makeBoxShape3d(cx,cy,cz,w,h,d,name)
    local hw = math.max(w,0.01) * 0.5
    local hh = math.max(h,0.01) * 0.5
    local hd = math.max(d,0.01) * 0.5
    local corners = boxCorners(hw,hh,hd)
    local faces   = boxTriangleFaces(corners)
    local verts   = {}
    for _,tri in ipairs(faces) do
        for _,p in ipairs(tri) do
            table.insert(verts,p.x); table.insert(verts,p.y); table.insert(verts,p.z)
        end
    end
    local tShape = shape:new('3d',cx,cy,cz)
    tShape:create(verts, nil, name, nil, 'FRONT_AND_BACK')
    tShape:setBlend('inv_src_alpha')
    return tShape, hw,hh,hd
end

-- Builds the preview from the stored eight points. The a..h face convention is preserved,
-- while the vertices themselves are allowed to describe a skewed or otherwise deformed
-- convex hexahedron. Bullet still computes its collision hull from the same raw points.
function makeConvexPolyhedronShape3d(points,cx,cy,cz,name)
    local faces = boxTriangleFaces(points)
    local verts = {}
    for _,tri in ipairs(faces) do
        for _,p in ipairs(tri) do
            table.insert(verts,p.x - cx)
            table.insert(verts,p.y - cy)
            table.insert(verts,p.z - cz)
        end
    end
    local tShape = shape:new('3d',cx,cy,cz)
    tShape:create(verts, nil, name, nil, 'FRONT_AND_BACK')
    tShape:setBlend('inv_src_alpha')
    return tShape
end

-- Builds the translucent preview from the actual variable-point convex hull. The old preview
-- used the point cloud's AABB as a fill, which made a skewed polyhedron look like a dark cube.
function makeVariableConvexPolyhedronShape3d(points,cx,cy,cz,name,hull)
    hull = hull or tConvexPreview.hull(points)
    if #hull.faces == 0 then
        local minX,maxX,minY,maxY,minZ,maxZ = math.huge,-math.huge,math.huge,-math.huge,math.huge,-math.huge
        for _, p in ipairs(points) do
            minX = math.min(minX,p.x or 0); maxX = math.max(maxX,p.x or 0)
            minY = math.min(minY,p.y or 0); maxY = math.max(maxY,p.y or 0)
            minZ = math.min(minZ,p.z or 0); maxZ = math.max(maxZ,p.z or 0)
        end
        return makeBoxShape3d(cx,cy,cz,maxX-minX,maxY-minY,maxZ-minZ)
    end
    local verts = {}
    for _, face in ipairs(hull.faces) do
        for _, pointIndex in ipairs(face) do
            local p = points[pointIndex]
            table.insert(verts,p.x - cx)
            table.insert(verts,p.y - cy)
            table.insert(verts,(p.z or 0) - cz)
        end
    end
    local tShape = shape:new('3d',cx,cy,cz)
    tShape:create(verts, nil, name, nil, 'FRONT_AND_BACK')
    tShape:setBlend('inv_src_alpha')
    return tShape
end

local handleMarkerCount = 0
-- Small colored cube marker used for 3D physics shape move/resize drag handles (req #10) --
-- same "default cube" pattern as makeBoxShape3d/boxCorners/boxTriangleFaces above, just sized
-- for a handle instead of a shape's own AABB fill. Reused for either purpose since it's cheap to
-- rebuild and readable from any camera angle (unlike a flat 'circle' shape).
function makeHandleMarker(cx,cy,cz,size,r,g,b,a)
    handleMarkerCount = handleMarkerCount + 1
    local hw = math.max(size,0.01) * 0.5
    local corners = boxCorners(hw,hw,hw)
    local faces   = boxTriangleFaces(corners)
    local verts   = {}
    for _,tri in ipairs(faces) do
        for _,p in ipairs(tri) do
            table.insert(verts,p.x); table.insert(verts,p.y); table.insert(verts,p.z)
        end
    end
    local tShape = shape:new('3d',cx,cy,cz)
    tShape:create(verts, nil, 'physic_editor_handle_' .. handleMarkerCount)
    tShape:setColor(r or 1, g or 1, b or 1, a or 1)
    return tShape
end

-- Ray (origin o, unit direction d) vs axis-aligned box (min/max) slab test.
function rayHitsAABB(ox,oy,oz, dx,dy,dz, minX,minY,minZ,maxX,maxY,maxZ)
    local tmin, tmax = -math.huge, math.huge
    local function slab(o,d,mn,mx)
        if math.abs(d) < 1e-9 then
            return o >= mn and o <= mx
        end
        local t1 = (mn - o) / d
        local t2 = (mx - o) / d
        if t1 > t2 then t1,t2 = t2,t1 end
        if t1 > tmin then tmin = t1 end
        if t2 < tmax then tmax = t2 end
        return tmin <= tmax
    end
    if not slab(ox,dx,minX,maxX) then return false end
    if not slab(oy,dy,minY,maxY) then return false end
    if not slab(oz,dz,minZ,maxZ) then return false end
    return tmax >= 0
end

-- Standard analytic ray-sphere intersection (dir must be normalized, as mbm.getPickRay's is).
-- Returns true + hit distance along the ray, or false. Ported from the removed mesh_debug.lua
-- bone-gizmo drag code (git show 78958a2 -- editor/mesh_debug.lua) -- same technique, now used to
-- hit-test physics shape move/resize handles instead of bone spheres.
function raySphereHit(ox, oy, oz, dx, dy, dz, cx, cy, cz, radius)
    local lx, ly, lz = cx - ox, cy - oy, cz - oz
    local tca = lx * dx + ly * dy + lz * dz
    if tca < 0 then return false end
    local d2 = lx * lx + ly * ly + lz * lz - tca * tca
    local r2 = radius * radius
    if d2 > r2 then return false end
    local thc = math.sqrt(r2 - d2)
    return true, tca - thc
end

-- Returns the closest signed parameter on an axis for the pick ray. This is used by the
-- per-point XYZ gizmos so dragging follows only the selected world axis, even when the camera
-- is orbiting around the object.
function rayAxisParameter(sx,sy,origin,axis)
    local ok,ox,oy,oz,dx,dy,dz = dpCall(mbm.getPickRay,sx,sy)
    if not ok then return nil end
    local wx,wy,wz = ox-origin.x,oy-origin.y,oz-origin.z
    local rayAxisDot = dx*axis.x + dy*axis.y + dz*axis.z
    local denominator = 1 - rayAxisDot*rayAxisDot
    if math.abs(denominator) < 0.05 then return nil end
    return ((axis.x*wx + axis.y*wy + axis.z*wz) - rayAxisDot*(dx*wx + dy*wy + dz*wz)) / denominator
end

function raySegmentDistance(ox,oy,oz,dx,dy,dz,a,b,radius)
    local sx,sy,sz = b.x-a.x,b.y-a.y,b.z-a.z
    local lengthSquared = sx*sx + sy*sy + sz*sz
    if lengthSquared < 1e-12 then return nil end
    local wx,wy,wz = ox-a.x,oy-a.y,oz-a.z
    local raySegmentDot = dx*sx + dy*sy + dz*sz
    local rayStartDot = dx*wx + dy*wy + dz*wz
    local segmentStartDot = sx*wx + sy*wy + sz*wz
    local denominator = lengthSquared - raySegmentDot*raySegmentDot
    local segmentParameter = math.abs(denominator) < 1e-12 and -segmentStartDot/lengthSquared
        or (segmentStartDot-raySegmentDot*rayStartDot)/denominator
    segmentParameter = math.max(0,math.min(1,segmentParameter))
    local px,py,pz = a.x+sx*segmentParameter,a.y+sy*segmentParameter,a.z+sz*segmentParameter
    local rayParameter = (px-ox)*dx + (py-oy)*dy + (pz-oz)*dz
    if rayParameter < 0 then return nil end
    local qx,qy,qz = ox+dx*rayParameter,oy+dy*rayParameter,oz+dz*rayParameter
    local ex,ey,ez = px-qx,py-qy,pz-qz
    if ex*ex + ey*ey + ez*ez > radius*radius then return nil end
    return rayParameter
end

-- Intersects the pick ray through (sx,sy) with a fixed plane (billboard-drag technique: the plane
-- is computed once at drag-start, facing the camera, so the dragged point tracks the cursor
-- regardless of camera orbit during the drag). planePt/planeNormal are {x,y,z} tables. Same
-- technique as the removed mesh_debug.lua bone-gizmo drag.
function rayPlaneHit(sx, sy, planePt, planeNormal)
    local okRay, ox, oy, oz, dx, dy, dz = dpCall(mbm.getPickRay, sx, sy)
    if not okRay then return nil end
    local denom = planeNormal.x * dx + planeNormal.y * dy + planeNormal.z * dz
    if math.abs(denom) < 1e-6 then return nil end
    local t = ((planePt.x - ox) * planeNormal.x + (planePt.y - oy) * planeNormal.y + (planePt.z - oz) * planeNormal.z) / denom
    if t < 0 then return nil end
    return ox + dx * t, oy + dy * t, oz + dz * t
end

-- Hit-tests a single 3D physics shape's move/resize/point-axis handles (req #10) against the
-- pick ray through screen point (sx,sy); returns the nearest hit's kind, its identifier, and
-- the handle's own world position, or nil on a miss.
-- Same nearest-hit-wins technique as the removed mesh_debug.lua bone gizmo's hitTestBone.
function hitTestPhysicsHandles3d(tInfoPhysic, sx, sy)
    local tHandles = tInfoPhysic and tInfoPhysic.tHandles
    if not tHandles then return nil end
    local okRay, ox, oy, oz, dx, dy, dz = dpCall(mbm.getPickRay, sx, sy)
    if not okRay then return nil end
    local radius = tInfoPhysic.handleRadius or 5

    local bestKind, bestLetter, bestDist, bestX, bestY, bestZ = nil, nil, math.huge, nil, nil, nil
    local function test(kind, letter, handle)
        if not handle or not handle.visible then return end
        local p = handle:getPos()
        local hit, dist = raySphereHit(ox,oy,oz, dx,dy,dz, p.x,p.y,p.z, radius)
        if hit and dist < bestDist then
            bestKind, bestLetter, bestDist, bestX, bestY, bestZ = kind, letter, dist, p.x, p.y, p.z
        end
    end

    test('move', nil, tHandles.move)
    test('resize', nil, tHandles.resize)
    if tHandles.corners then
        for l, h in pairs(tHandles.corners) do
            test('corner', l, h)
        end
    end
    if tHandles.resizeAxes then
        for axis, h in pairs(tHandles.resizeAxes) do
            test('resizeAxis', axis, h)
        end
    end
    if tHandles.pointAxes then
        for pointKey,axes in pairs(tHandles.pointAxes) do
            if tInfoPhysic.selectedPoint == nil or tInfoPhysic.selectedPoint == pointKey then
                for axisName,axisHandle in pairs(axes) do
                    if axisHandle.line and axisHandle.line.visible and axisHandle.origin and axisHandle.target then
                        local dist = raySegmentDistance(ox,oy,oz,dx,dy,dz,
                            axisHandle.origin,axisHandle.target,radius * 0.75)
                        if dist and dist < bestDist then
                            bestKind = 'pointAxis'
                            bestLetter = {point=pointKey,axis=axisName}
                            bestDist = dist
                            bestX,bestY,bestZ = axisHandle.target.x,axisHandle.target.y,axisHandle.target.z
                        end
                    end
                end
            end
        end
    end

    if bestKind then
        return bestKind, bestLetter, bestX, bestY, bestZ
    end
    return nil
end

function togglePhysicsPointSelection(tInfoPhysic, pointKey)
    if tInfoPhysic.selectedPoint == pointKey then
        tInfoPhysic.selectedPoint = nil
    else
        tInfoPhysic.selectedPoint = pointKey
    end
    syncPhysicsEditorVisibility(tInfoPhysic)
end

-- Flat XYZ point list for one great circle of a sphere, lying in the given plane ('xy'/'xz'/'yz').
function greatCirclePoints(cx,cy,cz,radius,segments,plane)
    local pts = {}
    for i=0,segments do
        local t = (i/segments) * math.pi * 2
        local ca, cb = math.cos(t)*radius, math.sin(t)*radius
        if plane == 'xy' then
            table.insert(pts, cx+ca); table.insert(pts, cy+cb); table.insert(pts, cz)
        elseif plane == 'xz' then
            table.insert(pts, cx+ca); table.insert(pts, cy); table.insert(pts, cz+cb)
        else -- 'yz'
            table.insert(pts, cx); table.insert(pts, cy+ca); table.insert(pts, cz+cb)
        end
    end
    return pts
end

function setupPhysics3d(tInfoPhysic)
    local sUniqueName = tostring(os.time()) .. tostring(os.clock()) .. tostring(math.random())

    if tInfoPhysic.destroy == nil then
        tInfoPhysic.destroy = function(self)
            if self.tShape then self.tShape:destroy() end
            if self.tLine then self.tLine:destroy() end
            if self.tHandles then
                if self.tHandles.move then self.tHandles.move:destroy() end
                if self.tHandles.resize then self.tHandles.resize:destroy() end
                if self.tHandles.corners then
                    for _,h in pairs(self.tHandles.corners) do h:destroy() end
                end
                if self.tHandles.resizeAxes then
                    for _,h in pairs(self.tHandles.resizeAxes) do h:destroy() end
                end
                if self.tHandles.pointAxes then
                    for _,axes in pairs(self.tHandles.pointAxes) do
                        for _,axisHandle in pairs(axes) do
                            if axisHandle.line then axisHandle.line:destroy() end
                        end
                    end
                end
            end
        end
    end

    tInfoPhysic.isOver = function(self,x,y)
        if not self.aabbMin then return false end
        local ox,oy,oz = mbm.to3d(x,y,0)
        local ex,ey,ez = mbm.to3d(x,y,1)
        return rayHitsAABB(ox,oy,oz, ex-ox,ey-oy,ez-oz,
            self.aabbMin.x,self.aabbMin.y,self.aabbMin.z,
            self.aabbMax.x,self.aabbMax.y,self.aabbMax.z)
    end

    if tInfoPhysic.tShape then
        tInfoPhysic.tShape:destroy()
        tInfoPhysic.tShape = nil
    end

    local cx,cy,cz,w,h,d
    local tPolyhedronPoints = nil

    if tInfoPhysic.type == 'cube' then
        tInfoPhysic.type_info = 'cube'
        cx,cy,cz = tInfoPhysic.x,tInfoPhysic.y,tInfoPhysic.z
        w,h,d = tInfoPhysic.width,tInfoPhysic.height,tInfoPhysic.depth or tInfoPhysic.width
    elseif tInfoPhysic.type == 'sphere' then
        tInfoPhysic.type_info = 'sphere'
        cx,cy,cz = tInfoPhysic.x,tInfoPhysic.y,tInfoPhysic.z
        local diameter = tInfoPhysic.ray * 2.0
        w,h,d = diameter,diameter,diameter
    elseif tInfoPhysic.type == 'triangle' then
        tInfoPhysic.type_info = 'triangle'
        local a,b,c = tInfoPhysic.a, tInfoPhysic.b, tInfoPhysic.c
        local minX = math.min(a.x,b.x,c.x); local maxX = math.max(a.x,b.x,c.x)
        local minY = math.min(a.y,b.y,c.y); local maxY = math.max(a.y,b.y,c.y)
        local minZ = math.min(a.z or 0,b.z or 0,c.z or 0); local maxZ = math.max(a.z or 0,b.z or 0,c.z or 0)
        cx,cy,cz = (minX+maxX)*0.5, (minY+maxY)*0.5, (minZ+maxZ)*0.5
        w,h,d = maxX-minX, maxY-minY, maxZ-minZ
    elseif tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' then
        tInfoPhysic.type_info = 'convex_polyhedron_8'
        tPolyhedronPoints = {}
        local minX,maxX,minY,maxY,minZ,maxZ =  math.huge,-math.huge,math.huge,-math.huge,math.huge,-math.huge
        for pointIndex,l in ipairs(BOX_LETTERS) do
            local p = tInfoPhysic[l]
            tPolyhedronPoints[pointIndex] = {x=p.x,y=p.y,z=p.z}
            minX = math.min(minX,p.x); maxX = math.max(maxX,p.x)
            minY = math.min(minY,p.y); maxY = math.max(maxY,p.y)
            minZ = math.min(minZ,p.z); maxZ = math.max(maxZ,p.z)
        end
        cx,cy,cz = (minX+maxX)*0.5, (minY+maxY)*0.5, (minZ+maxZ)*0.5
        w,h,d = maxX-minX, maxY-minY, maxZ-minZ
    elseif tInfoPhysic.type == 'convex_polyhedron' then
        tInfoPhysic.type_info = 'convex_polyhedron'
        tPolyhedronPoints = {}
        local minX,maxX,minY,maxY,minZ,maxZ = math.huge,-math.huge,math.huge,-math.huge,math.huge,-math.huge
        for pointIndex,p in ipairs(tInfoPhysic.points or {}) do
            local point = {x=p.x or 0,y=p.y or 0,z=p.z or 0}
            tPolyhedronPoints[pointIndex] = point
            minX = math.min(minX,point.x); maxX = math.max(maxX,point.x)
            minY = math.min(minY,point.y); maxY = math.max(maxY,point.y)
            minZ = math.min(minZ,point.z); maxZ = math.max(maxZ,point.z)
        end
        if #tPolyhedronPoints >= 4 then
            cx,cy,cz = (minX+maxX)*0.5, (minY+maxY)*0.5, (minZ+maxZ)*0.5
            w,h,d = maxX-minX, maxY-minY, maxZ-minZ
        end
    end

    if cx then
        local hw = math.max(w,0.01) * 0.5
        local hh = math.max(h,0.01) * 0.5
        local hd = math.max(d,0.01) * 0.5
        local variableHull = tInfoPhysic.type == 'convex_polyhedron'
            and tConvexPreview.hull(tPolyhedronPoints) or nil
        if tInfoPhysic.type == 'convex_polyhedron' then
            tInfoPhysic.tShape = makeVariableConvexPolyhedronShape3d(tPolyhedronPoints,cx,cy,cz,sUniqueName,variableHull)
        elseif tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' then
            tInfoPhysic.tShape = makeConvexPolyhedronShape3d(tPolyhedronPoints,cx,cy,cz,sUniqueName)
        else
            tInfoPhysic.tShape = makeBoxShape3d(cx,cy,cz,w,h,d,sUniqueName)
        end
        tInfoPhysic.aabbMin = {x=cx-hw, y=cy-hh, z=cz-hd}
        tInfoPhysic.aabbMax = {x=cx+hw, y=cy+hh, z=cz+hd}

        local shapeAlpha = tInfoPhysic.type == 'convex_polyhedron' and 0.05 or 0.15
        tInfoPhysic.tShape:setColor(0,1,0,shapeAlpha)
        tInfoPhysic.tShape.visible = false

        if tInfoPhysic.tLine == nil or not tInfoPhysic.tLineIs3d then
            -- A promoted sprite's entry may already have a '2dw' tLine from a prior
            -- setupPhysics2d build (before bIs3d flipped) -- reusing it here would try to draw a
            -- 3D wireframe through a 2D-world line object. Destroy and rebuild fresh instead of
            -- only conditionally creating; lineCircleIdx (sphere's great-circle indices) are tied
            -- to the old object's own internal line list, so they're invalidated too.
            if tInfoPhysic.tLine then
                tInfoPhysic.tLine:destroy()
            end
            tInfoPhysic.tLine = line:new('3d')
            tInfoPhysic.tLineIs3d = true
            tInfoPhysic.lineCircleIdx = nil
            tInfoPhysic.linePolyhedronIdx = nil
        end
        if tInfoPhysic.type == 'convex_polyhedron' then
            local points = tConvexPreview.edgePoints(tPolyhedronPoints,variableHull)
            if tInfoPhysic.linePolyhedronIdx == nil then
                tInfoPhysic.linePolyhedronIdx = tInfoPhysic.tLine:add(points)
            else
                tInfoPhysic.tLine:set(points,tInfoPhysic.linePolyhedronIdx)
            end
        elseif tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' then
            local points = convexPolyhedronEdgePoints(tPolyhedronPoints)
            if tInfoPhysic.linePolyhedronIdx == nil then
                tInfoPhysic.linePolyhedronIdx = tInfoPhysic.tLine:add(points)
            else
                tInfoPhysic.tLine:set(points,tInfoPhysic.linePolyhedronIdx)
            end
        elseif tInfoPhysic.type == 'sphere' then
            -- A box wireframe (drawBounding, used for every other type) reads as "this is a
            -- cube" for a shape whose actual physics is a sphere -- draw a 3-great-circle globe
            -- instead (direct user feedback: "it should have the wireframe as globe or sphere").
            local segs = 24
            local ptsXY = greatCirclePoints(cx,cy,cz,tInfoPhysic.ray,segs,'xy')
            local ptsXZ = greatCirclePoints(cx,cy,cz,tInfoPhysic.ray,segs,'xz')
            local ptsYZ = greatCirclePoints(cx,cy,cz,tInfoPhysic.ray,segs,'yz')
            if tInfoPhysic.lineCircleIdx == nil then
                tInfoPhysic.lineCircleIdx = {
                    tInfoPhysic.tLine:add(ptsXY),
                    tInfoPhysic.tLine:add(ptsXZ),
                    tInfoPhysic.tLine:add(ptsYZ),
                }
            else
                tInfoPhysic.tLine:set(ptsXY, tInfoPhysic.lineCircleIdx[1])
                tInfoPhysic.tLine:set(ptsXZ, tInfoPhysic.lineCircleIdx[2])
                tInfoPhysic.tLine:set(ptsYZ, tInfoPhysic.lineCircleIdx[3])
            end
        elseif not tPolyhedronPoints then
            tInfoPhysic.tLine:drawBounding(tInfoPhysic.tShape,false)
        end
        tInfoPhysic.tLine:setColor(0,1,0)

        -- Move/resize drag handles (req #10) -- only for the three Bullet3D-eligible 3D primitives
        -- (Cube/Complex/Sphere, see the primitive-type restriction above). Created once,
        -- repositioned (not recreated) on every rebuild -- including the live rebuild every
        -- drag-move frame, see onTouchMove -- so a drag doesn't churn through new shape objects
        -- each frame. Visible only while this shape is selected; tInfoPhysics.setSelected keeps
        -- this in sync on plain selection changes that don't call setupPhysics3d themselves.
        -- Cube gets a move handle plus 3 single-sided axis-resize handles (+X/+Y/+Z from center,
        -- one per dimension, per direct user request) instead of Complex's 8 free corners -- it
        -- must stay a rigid, axis-aligned box, so dragging one handle resizes only that dimension
        -- (width/height/depth independently), symmetric about the unmoved center -- same
        -- distance-from-center convention as Sphere's own resize handle, just one axis at a time.
        if tInfoPhysic.type == 'convex_polyhedron' or tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' or tInfoPhysic.type == 'sphere' or tInfoPhysic.type == 'cube' then
            -- No fixed-world-unit floor here -- a hard minimum (previously 5) made handles look
            -- larger than the object itself once maxExtent dropped below ~62 units (direct user
            -- feedback: "for a small object... the pivots... is bigger than the object itself").
            -- Only a tiny epsilon remains, to avoid a truly zero-size (degenerate) handle mesh.
            local maxExtent  = math.max(w,h,d)
            local handleSize = math.max(maxExtent * 0.08, 0.01)
            tInfoPhysic.handleRadius = handleSize -- hit-test radius, matches the visual size

            if tInfoPhysic.tHandles == nil then
                tInfoPhysic.tHandles = {}
            end
            local tHandles = tInfoPhysic.tHandles
            local bVisible = isPhysicsEditorVisible(tInfoPhysic) and tInfoPhysic.bSelected == true

            if tHandles.move == nil then
                tHandles.move = makeHandleMarker(cx,cy,cz, handleSize, 1,1,0,1) -- yellow: move
            else
                tHandles.move:setPos(cx,cy,cz)
            end
            tHandles.move.visible = bVisible

            if tInfoPhysic.type == 'convex_polyhedron' or tInfoPhysic.type == 'convex_polyhedron_8' or tInfoPhysic.type == 'complex' then
                if tHandles.corners == nil then
                    tHandles.corners = {}
                end
                local pointList = tInfoPhysic.type == 'convex_polyhedron' and tPolyhedronPoints or nil
                local pointCount = pointList and #pointList or #BOX_LETTERS
                for pointIndex = 1, pointCount do
                    local key = pointList and pointIndex or BOX_LETTERS[pointIndex]
                    local p = pointList and pointList[pointIndex] or tInfoPhysic[key]
                    if tHandles.corners[key] == nil then
                        tHandles.corners[key] = makeHandleMarker(p.x,p.y,p.z, handleSize, 0,1,1,1) -- cyan: resize
                    else
                        tHandles.corners[key]:setPos(p.x,p.y,p.z)
                    end
                    tHandles.corners[key].visible = bVisible
                end

                -- Each point also gets three small axis handles. The colored shaft/arrow is
                -- intentionally separate from the cyan point marker: clicking X/Y/Z constrains
                -- only that point to the selected world axis.
                if tHandles.pointAxes == nil then
                    tHandles.pointAxes = {}
                end
                local axisDefinitions = {
                    x = {x=1,y=0,z=0,r=1,g=0,b=0},
                    y = {x=0,y=1,z=0,r=0,g=1,b=0},
                    z = {x=0,y=0,z=1,r=0,g=0,b=1},
                }
                local axisLength = math.max(handleSize * 2.5, 0.02)
                for pointIndex = 1, pointCount do
                    local key = pointList and pointIndex or BOX_LETTERS[pointIndex]
                    local p = pointList and pointList[pointIndex] or tInfoPhysic[key]
                    local pointAxes = tHandles.pointAxes[key]
                    if pointAxes == nil then
                        pointAxes = {}
                        tHandles.pointAxes[key] = pointAxes
                    end
                    for axisName,axis in pairs(axisDefinitions) do
                        local target = {
                            x = p.x + axis.x * axisLength,
                            y = p.y + axis.y * axisLength,
                            z = (p.z or 0) + axis.z * axisLength,
                        }
                        local arrowBase = {
                            x = target.x - axis.x * axisLength * 0.12,
                            y = target.y - axis.y * axisLength * 0.12,
                            z = target.z - axis.z * axisLength * 0.12,
                        }
                        local linePoints = {
                            p.x,p.y,p.z or 0,target.x,target.y,target.z,
                            target.x,target.y,target.z,arrowBase.x,arrowBase.y,arrowBase.z,
                        }
                        local axisHandle = pointAxes[axisName]
                        if axisHandle == nil then
                            local axisLine = line:new('3d')
                            axisLine:add(linePoints)
                            axisLine:setColor(axis.r,axis.g,axis.b)
                            axisLine.alwaysOnTop = true
                            axisHandle = {
                                line = axisLine,
                            }
                            pointAxes[axisName] = axisHandle
                        else
                            axisHandle.line:set(linePoints,1)
                        end
                        axisHandle.origin = {x=p.x,y=p.y,z=p.z or 0}
                        axisHandle.target = target
                        axisHandle.line.visible = bVisible
                    end
                end
            elseif tInfoPhysic.type == 'sphere' then
                local rx = tInfoPhysic.x + tInfoPhysic.ray
                if tHandles.resize == nil then
                    tHandles.resize = makeHandleMarker(rx,cy,cz, handleSize, 0,1,1,1) -- cyan: resize
                else
                    tHandles.resize:setPos(rx,cy,cz)
                end
                tHandles.resize.visible = bVisible
            elseif tInfoPhysic.type == 'cube' then
                if tHandles.resizeAxes == nil then
                    tHandles.resizeAxes = {}
                end
                local axisPos = {
                    x = {cx + tInfoPhysic.width * 0.5,  cy, cz},
                    y = {cx, cy + tInfoPhysic.height * 0.5, cz},
                    z = {cx, cy, cz + (tInfoPhysic.depth or tInfoPhysic.width) * 0.5},
                }
                for _,axis in ipairs({'x','y','z'}) do
                    local p = axisPos[axis]
                    if tHandles.resizeAxes[axis] == nil then
                        tHandles.resizeAxes[axis] = makeHandleMarker(p[1],p[2],p[3], handleSize, 0,1,1,1) -- cyan: resize
                    else
                        tHandles.resizeAxes[axis]:setPos(p[1],p[2],p[3])
                    end
                    tHandles.resizeAxes[axis].visible = bVisible
                end
            end
        end
    end

    if tInfoPhysic.finishMoveFrame == nil then
        tInfoPhysic.finishMoveFrame = function(self,x,y) end
    end
    syncPhysicsEditorVisibility(tInfoPhysic)
end

-- Dispatches the legacy physics preview using the presentation context selected by the asset type:
-- sprites stay in 2dw and meshes stay in 3d.
function setupPhysics(tInfoPhysic)
    if bIs3d then
        setupPhysics3d(tInfoPhysic)
    else
        setupPhysics2d(tInfoPhysic)
    end
end

function discardUnsupportedSpritePhysics()
    if bIs3d or not tInfoPhysics then return 0 end
    local removed = 0
    for i=#tInfoPhysics,1,-1 do
        local physics = tInfoPhysics[i]
        if physics.type == 'convex_polyhedron_8' or physics.type == 'complex'
                or physics.type == 'convex_polyhedron' then
            if physics.destroy then physics:destroy() end
            table.remove(tInfoPhysics,i)
            removed = removed + 1
        end
    end
    return removed
end

function onLoadMesh()
    local file_name = mbm.openFile(sLastEditorFileName,'*.spt','*.msh')
    if file_name then
        tBox2dSimulationOptions.animationClipCache = nil
        destroyArticulatedMeshPartHighlight()
        destroyRigPhysicsSkeletonVisuals()
        tRigPhysicsSkeletonVisualsDirty = true
        tRigPhysicsSkeletonVisualsTransform = nil
        stopPhysicsSimulation()
        if tRigPhysicsAuthoring then
            tRigPhysicsEditor.destroyVisuals(tRigPhysicsAuthoring)
        end
        tRigPhysicsTargetHighlightSignature = nil
        tRigPhysics = nil
        tRigPhysicsLoadError = nil
        tRigPhysicsBoneMetadata = {}
        tRigPhysicsTargetMeshDebug = nil
        tRigPhysicsTargetCatalog = nil
        if tMesh then
            tMesh:destroy()
            tMesh = nil
        end
        destroyRenderBoundsVisual()
        tRenderBoundsDebug = nil
        tRenderBounds = nil
        tRenderBoundsPath = nil
        tRenderBoundsSource = nil
        tRenderBoundsDirty = false
        if tInfoPhysics then
            -- Previously just dropped the reference (tInfoPhysics = nil) without destroying each
            -- entry's own tShape/tLine -- those visual objects were never removed from the scene,
            -- so switching to a different mesh left the old one's physics shapes/lines still
            -- visible on screen indefinitely (reported by direct user testing).
            for i = 1, #tInfoPhysics do
                if tInfoPhysics[i].destroy then
                    tInfoPhysics[i]:destroy()
                end
            end
            tInfoPhysics = nil
        end
        if tHighLightPoint then
            tHighLightPoint:destroy()
            tHighLightPoint = nil
        end
        if tAABBCenterMarker then
            tAABBCenterMarker:destroy()
            tAABBCenterMarker = nil
        end
        if file_name:lower():match('%.spt$') then
            tMesh = sprite:new('2dw')
            tHighLightPoint = shape:new('2dw')
            tHighLightPoint:create('circle',25,25,18,false,string.format('tHighLightPoint_%d',os.time()))
            tHighLightPoint.z = -100
            tAABBCenterMarker = shape:new('2dw')
            tAABBCenterMarker:create('circle',15,15,12,false,string.format('tAABBCenterMarker_%d',os.time()))
            tAABBCenterMarker.z = -100
            bIs3d = false
            bSpriteBackedObject = true
        elseif file_name:lower():match('%.msh$') then
            tMesh = mesh:new('3d')
            tHighLightPoint = shape:new('3d')
            tHighLightPoint:create('circle',25,25,18,false,string.format('tHighLightPoint_%d',os.time()))
            tAABBCenterMarker = shape:new('3d')
            tAABBCenterMarker:create('circle',15,15,12,false,string.format('tAABBCenterMarker_%d',os.time()))
            bIs3d = true
            bSpriteBackedObject = false
        end
        tHighLightPoint:setColor(0,1,0)
        tHighLightPoint.visible = false
        -- Both markers sit coincident with the edited mesh/sprite's own surface -- guarantee
        -- they win depth test regardless of draw order (see RENDERIZABLE::isAlwaysOnTop's doc
        -- comment in renderizable.h); resizeMarker3d above applies the same flag once the '.msh'
        -- 3D branch replaces these with proportioned markers.
        tHighLightPoint.alwaysOnTop = true
        -- Distinct from tHighLightPoint (hover highlight, green) -- marks the mesh's true AABB
        -- center (obj:getAABBCenter(), MBM_VERSION 6.9.0), not just its pivot/local origin. Lets
        -- the user see where new physics shapes will default to when adding one (see
        -- add_physic_btn below) instead of guessing for an off-center-pivot mesh (e.g. a building
        -- anchored at its floor).
        tAABBCenterMarker:setColor(1,1,0)
        tAABBCenterMarker.visible = ensurePhysicsEditorState().activeWorktree == 'legacy_physics'
        tAABBCenterMarker.alwaysOnTop = true

        if tMesh:load(file_name) then
            bShowEditPhysics = true
            sLastEditorFileName = file_name
            stopPhysicsEditorAssetAnimations(tMesh)
            syncRigSimulationTransformOptionsFromMesh()
            tInfoPhysics = tMesh:getPhysicsColliders()
            local discardedSpritePhysics = discardUnsupportedSpritePhysics()
            if discardedSpritePhysics > 0 then
                tUtil.showMessageWarn('Unsupported 3D physics entries were skipped for this 2D sprite.')
            end
            loadRigPhysicsDefinition(file_name)
            if tRigPhysics then
                tRigPhysicsEditor.reset(tRigPhysicsAuthoring,tRigPhysics,file_name)
                tRigPhysicsAuthoring.visualsDirty = true
                loadRigPhysicsTargetCatalog(file_name)
            end
            tRigSimulationOptions.selectedColliderIndex = 1
            if tRigPhysics and tRigPhysics.colliders and tRigPhysics.colliders[1] then
                syncRigSimulationCubeFromCollider(tRigPhysics.colliders[1])
            end
            loadRigPhysicsBoneMetadata(file_name)
            camera2d:setPos(-150,0)

            if bIs3d then
                -- tMesh:getSize() only returns real dimensions once the mesh has actually loaded
                -- geometry -- computing this before load() left distance at 0 (a degenerate,
                -- same-position camera/focus).
                initCam3dFraming()
            end

            for i=1, #tInfoPhysics do
                tInfoPhysics[i].selectable = true
            end

            do

                tInfoPhysics.highLightPoint = function(self,index,value)
                    if index == nil then --disable high light
                        tHighLightPoint.visible = false
                    else
                        local tInfoPhysic = self[index]
                        if not tInfoPhysic or not isPhysicsEditorVisible(tInfoPhysic) then
                            tHighLightPoint.visible = false
                            return
                        end
                        tHighLightPoint.visible = true
                        if bIs3d then
                            if tInfoPhysic.type_info == 'cube' or tInfoPhysic.type_info == 'sphere' then
                                tHighLightPoint:setPos(tInfoPhysic.x,tInfoPhysic.y,tInfoPhysic.z)
                            elseif tInfoPhysic.type_info == 'triangle' then
                                if value == 0 then
                                    tHighLightPoint:setPos(tInfoPhysic.x,tInfoPhysic.y,tInfoPhysic.z or 0)
                                elseif value == 1 then
                                    tHighLightPoint:setPos(tInfoPhysic.a.x,tInfoPhysic.a.y,tInfoPhysic.a.z or 0)
                                elseif value == 2 then
                                    tHighLightPoint:setPos(tInfoPhysic.b.x,tInfoPhysic.b.y,tInfoPhysic.b.z or 0)
                                elseif value == 3 then
                                    tHighLightPoint:setPos(tInfoPhysic.c.x,tInfoPhysic.c.y,tInfoPhysic.c.z or 0)
                                end
                            elseif tInfoPhysic.type_info == 'convex_polyhedron_8' then
                                local l = BOX_LETTERS[value or 0]
                                if l then
                                    local p = tInfoPhysic[l]
                                    tHighLightPoint:setPos(p.x,p.y,p.z)
                                end
                            elseif tInfoPhysic.type_info == 'convex_polyhedron' then
                                local p = tInfoPhysic.points[value or 0]
                                if p then
                                    tHighLightPoint:setPos(p.x,p.y,p.z or 0)
                                end
                            end
                        else
                            if tInfoPhysic.type_info == 'rectangle' then
                                tHighLightPoint:setPos(tInfoPhysic.x * scale,tInfoPhysic.y * scale)
                            elseif tInfoPhysic.type_info == 'circle' then
                                tHighLightPoint:setPos(tInfoPhysic.x * scale,tInfoPhysic.y * scale)
                            elseif tInfoPhysic.type_info == 'triangle' then
                                if value == 0 then
                                    tHighLightPoint:setPos(tInfoPhysic.x * scale,tInfoPhysic.y * scale)
                                elseif value == 1 then
                                    tHighLightPoint:setPos(tInfoPhysic.a.x * scale,tInfoPhysic.a.y * scale)
                                elseif value == 2 then
                                    tHighLightPoint:setPos(tInfoPhysic.b.x * scale,tInfoPhysic.b.y * scale)
                                elseif value == 3 then
                                    tHighLightPoint:setPos(tInfoPhysic.c.x * scale,tInfoPhysic.c.y * scale)
                                end
                            elseif tInfoPhysic.type_info == 'convex_polyhedron_8' then
                                local l = BOX_LETTERS[value or 0]
                                if l then
                                    local p = tInfoPhysic[l]
                                    tHighLightPoint:setPos(p.x * scale,p.y * scale)
                                end
                            elseif tInfoPhysic.type_info == 'convex_polyhedron' then
                                local p = tInfoPhysic.points[value or 0]
                                if p then
                                    tHighLightPoint:setPos(p.x * scale,p.y * scale)
                                end
                            end
                        end
                    end
                end

                tInfoPhysics.indexIsOver = function(self,x,y) -- 0 to none
                    for i=1, #self do
                        local tInfoPhysic = self[i]
                        if tInfoPhysic.selectable and isPhysicsEditorVisible(tInfoPhysic) and tInfoPhysic:isOver(x,y) then
                            return i
                        end
                    end
                    return 0
                end

                tInfoPhysics.setTouchDown = function(self,x,y)
                    self.x_touch = x
                    self.y_touch = y
                end


                tInfoPhysics.setHighLight = function(self,index) -- 0 to none
                    
                    for j=1, #self do
                        local tPhysic = self[j]
                        local tShape = tPhysic.tShape
                        tShape.visible = isPhysicsEditorVisible(tPhysic) and j == index
                        local shapeAlpha = tPhysic.type == 'convex_polyhedron' and 0.035 or 0.1
                        tShape:setColor(1,0,1,shapeAlpha)
                    end

                    if self.iIndexSelected ~= 0 then
                        local tPhysic = self[self.iIndexSelected]
                        local tShape = tPhysic.tShape
                        tShape.visible = isPhysicsEditorVisible(tPhysic)
                        local shapeAlpha = tPhysic.type == 'convex_polyhedron' and 0.05 or 0.1
                        tShape:setColor(0,1,0,shapeAlpha)
                    end
                end

                tInfoPhysics.updateCircles = function(self)
                    for i=1, #self.tCircles do
                        self.tCircles[i].visible = false
                    end
                    if bIs3d then
                        return -- no corner-drag handles in 3D; shapes are edited via numeric fields
                    end
                    if self.iIndexSelected ~= 0 then
                        local tSelectedPoints = self[self.iIndexSelected].tPoints
                        for j=1, #self do
                            if self[j].bSelected and isPhysicsEditorVisible(self[j]) then
                                local tPoints      = self[j].tPoints
                                local iTotalPoints = (#tPoints / 2) - 1 --the last one is to close the geometry
                                for i=1, iTotalPoints do
                                    local iindex  = (i -1) * 2 + 1
                                    local tCircle = self.tCircles[i]
                                    if tCircle == nil then
                                        tCircle          = shape:new('2dw')
                                        self.tCircles[i] = tCircle
                                        tCircle:create('circle',20,20,18,false,string.format('circle_%d%d',i,os.time()))
                                        tCircle:setColor(1,0,0)
                                    end
                                    local x,y = tSelectedPoints[iindex], tSelectedPoints[iindex+1]
                                    tCircle:setPos(x ,y )
                                    tCircle.visible = true
                                end
                                break
                            end
                        end
                    end
                end
                
                tInfoPhysics.setSelected = function(self,index) -- 0 to none
                    if self.iIndexSelected ~= index then
                        for j=1, #self do
                            self[j].selectedPoint = nil
                        end
                    end
                    for j=1, #self do
                        local tShape = self[j].tShape
                        tShape.visible    = isPhysicsEditorVisible(self[j]) and j == index
                        self[j].bSelected = j == index
                        local tHandles = self[j].tHandles
                        if tHandles then
                            local bShowHandles = isPhysicsEditorVisible(self[j]) and j == index
                            if tHandles.move then tHandles.move.visible = bShowHandles end
                            if tHandles.resize then tHandles.resize.visible = bShowHandles end
                            if tHandles.corners then
                                for _,h in pairs(tHandles.corners) do h.visible = bShowHandles end
                            end
                            if tHandles.resizeAxes then
                                for _,h in pairs(tHandles.resizeAxes) do h.visible = bShowHandles end
                            end
                            if tHandles.pointAxes then
                                for pointKey,axes in pairs(tHandles.pointAxes) do
                                    local bShowPointAxes = bShowHandles
                                        and (self[j].selectedPoint == nil or self[j].selectedPoint == pointKey)
                                    for _,axisHandle in pairs(axes) do
                                        if axisHandle.line then axisHandle.line.visible = bShowPointAxes end
                                    end
                                end
                            end
                        end
                        syncPhysicsEditorVisibility(self[j])
                    end

                    self.iIndexSelected = 0
                    if index ~= 0 and index <= #self then
                        self.iIndexSelected  = index
                    end

                    self:updateCircles()
                end

                tInfoPhysics.getIndexSelectedFrame = function(self) -- 0 to none selected
                    for j=1, #self do
                        if self[j].bSelected then
                            return j
                        end
                    end
                    return 0
                end

                tInfoPhysics.setScale = function(self,x,y,z)
                    for j=1, #self do
                        setupPhysics(self[j])
                    end
                    local index = self:getIndexSelectedFrame()
                    if index ~= 0 then
                        self:setSelected(index)
                    end
                    self:updateCircles()
                end

                tInfoPhysics.isOverCircle = function (self,x,y)
                    for j=1, #self.tCircles do
                        local tCircle = self.tCircles[j]
                        if tCircle.visible and tCircle:isOver(x,y) then
                            return j
                        end
                    end
                    return 0
                end

                tInfoPhysics.setSelectedCircle = function(self,i_circle)
                    for i=1, #self.tCircles do
                        local tCircle = self.tCircles[i]
                        tCircle.iSelected = false
                        tCircle:setColor(1,0,0)
                    end
                    if i_circle > 0 and i_circle <= #self.tCircles then
                        local tCircle = self.tCircles[i_circle]
                        tCircle.iSelected = true
                        tCircle:setColor(1,1,0)
                    end
                end

                tInfoPhysics.getSelectedCircle = function(self)
                    for i=1, #self.tCircles do
                        if self.tCircles[i].iSelected then
                            return i
                        end
                    end
                    return 0
                end

                tInfoPhysics.unSelectCircles = function(self)
                    for i=1, #self.tCircles do
                        local tCircle = self.tCircles[i]
                        tCircle.iSelected = false
                        tCircle:setColor(1,0,0)
                    end
                end

                tInfoPhysics.unSelectFrame = function(self)
                    self:setSelected(0)
                    self:unSelectCircles()
                end

                tInfoPhysics.editByCircleSelected = function(self,x,y)
                    if self.iIndexSelected > 0 and self.iIndexSelected <= #self then
                        for i=1, #self.tCircles do
                            local tCircle = self.tCircles[i]
                            if tCircle.iSelected then
                                self[self.iIndexSelected]:editByCirclePosition(x,y,i,self.tCircles)
                                break
                            end
                        end
                    end
                end

                tInfoPhysics.moveFrameSelected = function(self,x,y)
                    local x_diff = x - self.x_touch
                    local y_diff = y - self.y_touch
                    if self.iIndexSelected ~= 0 then
                        self[self.iIndexSelected]:moveFrame(x_diff,y_diff,x,y)
                        self.x_touch = x
                        self.y_touch = y
                    end
                end

                tInfoPhysics.finishMovingFrame = function(self,x,y)
                    if self.iIndexSelected ~= 0 then
                        self[self.iIndexSelected]:finishMoveFrame(x,y)
                    end
                end

                tInfoPhysics.tCircles = {}
                tInfoPhysics.iIndexSelected = 0
                tInfoPhysics.x_touch = 0
                tInfoPhysics.y_touch = 0

                for i=1, #tInfoPhysics do
                    setupPhysics(tInfoPhysics[i])
                end
            end
            physicsEditorRefreshCapabilities()
            setPhysicsEditorWorktree('legacy_physics')
            setPhysicsEditorVisualVisibility(true)
            tUtil.showMessage(tLang.L("mesh_loaded_ok"))
        else
            bShowEditPhysics = false
            tUtil.showMessageWarn(string.format(tLang.L("failed_to_load_file_fmt"), file_name))
        end
    end
end

function mutateArticulatedRigPhysics(descriptionKey, operation)
    local authoring = tRigPhysicsAuthoring
    if not authoring or not authoring.data then return false end
    local before = tRigPhysicsModel.copy(authoring.data)
    local ok, result = dpCall(operation)
    if not ok then return false, result end
    authoring.undo[#authoring.undo + 1] = {data=before,descriptionKey=descriptionKey}
    authoring.redo = {}
    authoring.dirty = true
    authoring.visualsDirty = true
    physicsEditorRefreshCapabilities()
    return true, result
end

function commitArticulatedRigPhysicsLiveEdit(liveEdit)
    local authoring = tRigPhysicsAuthoring
    if not authoring or not liveEdit then return end
    authoring.undo[#authoring.undo + 1] = {
        data=liveEdit.before,descriptionKey=liveEdit.descriptionKey}
    authoring.redo = {}
end

function restoreArticulatedRigPhysicsSnapshot(snapshot)
    if not snapshot or not snapshot.data then return false end
    tRigPhysicsAuthoring.data = tRigPhysicsModel.copy(snapshot.data)
    tRigPhysics = tRigPhysicsAuthoring.data
    if snapshot.hasSelectedId then tRigPhysicsAuthoring.selectedId = snapshot.selectedId end
    tRigPhysicsAuthoring.draftSignature = nil
    tRigPhysicsAuthoring.dirty = true
    tRigPhysicsAuthoring.visualsDirty = true
    return true
end

function undoArticulatedRigPhysics()
    local authoring = tRigPhysicsAuthoring
    local entry = authoring and table.remove(authoring.undo) or nil
    if not entry then return false end
    authoring.redo[#authoring.redo + 1] = {
        data=tRigPhysicsModel.copy(authoring.data),descriptionKey=entry.descriptionKey,
        hasSelectedId=true,selectedId=authoring.selectedId}
    restoreArticulatedRigPhysicsSnapshot(entry)
    return true
end

function redoArticulatedRigPhysics()
    local authoring = tRigPhysicsAuthoring
    local entry = authoring and table.remove(authoring.redo) or nil
    if not entry then return false end
    authoring.undo[#authoring.undo + 1] = {
        data=tRigPhysicsModel.copy(authoring.data),descriptionKey=entry.descriptionKey,
        hasSelectedId=true,selectedId=authoring.selectedId}
    restoreArticulatedRigPhysicsSnapshot(entry)
    return true
end

function physicsEditorSkeletalRigTargetKinds(targets)
    local kinds = {}
    if targets and #(targets.bones or {}) > 0 then kinds[#kinds + 1] = 'bone' end
    if targets and #(targets.sockets or {}) > 0 then kinds[#kinds + 1] = 'socket' end
    return kinds
end

function showSkeletalRigPhysicsWorktree()
    if not tRigPhysics then
        tImGui.TextDisabled(tLang.L('physics_rig_skeletal_requires_target'))
        return
    end
    local targets = tRigPhysicsTargetCatalog or {bones={},parts={},sockets={}}
    if tRigPhysicsSkeletonVisualsDirty then
        rebuildRigPhysicsSkeletonVisuals(targets)
    end
    syncRigPhysicsSkeletonVisualTransform()
    setRigPhysicsSkeletonVisualVisibility(true)
    local targetKinds = physicsEditorSkeletalRigTargetKinds(targets)
    if tRigSimulation and tRigSimulation.animationKind=='skeletal' and
        not tRigSimulation.animationPaused and
        tRigPhysicsTargets.updateSocketTransforms(targets,tMesh) then
        tRigPhysicsAuthoring.visualsDirty=true
    end
    if tRigPhysicsAuthoring.visualsDirty then
        tRigPhysicsTargets.updatePartTransforms(targets,tMesh)
        tRigPhysicsEditor.rebuildVisuals(tRigPhysicsAuthoring,targets,
            {coordinateSystem='3d',targetKinds=targetKinds})
        tRigPhysicsAuthoring.visualsDirty = false
    end
    tRigPhysicsEditor.draw(tRigPhysicsAuthoring,targets,tImGui,tLang,{
        targetKinds=targetKinds,
        showAuthoringPose=false,
        helpKey='physics_rig_skeletal_help',
        viewportHintKey='physics_rig_skeletal_hint',
        storageKey='swl_rig_physics_storage',
        requiresTargetKey='physics_rig_skeletal_requires_target',
        targetLabelKeys={bone='swl_rig_physics_target',socket='physics_rig_target_start'},
        targetEndLabelKeys={bone='swl_rig_physics_target_end',socket='physics_rig_target_end'},
        mutate=mutateArticulatedRigPhysics,
        commitLive=commitArticulatedRigPhysicsLiveEdit,
        changed=physicsEditorRefreshCapabilities,
        undo=undoArticulatedRigPhysics,
        redo=redoArticulatedRigPhysics,
        canUndo=#tRigPhysicsAuthoring.undo > 0,
        canRedo=#tRigPhysicsAuthoring.redo > 0,
    })
    local draft=tRigPhysicsAuthoring.draft
    local selectedBoneIndex=tRigPhysicsAuthoring.highlightTarget~=false and draft and
        draft.targetKind=='bone' and
        (tRigPhysicsAuthoring.viewportEndpoint=='end' and draft.useEnd and
            draft.targetEndIndex or draft.targetIndex) or nil
    if not selectedBoneIndex or selectedBoneIndex<1 then selectedBoneIndex=nil end
    setRigPhysicsSkeletonVisualSelection(selectedBoneIndex)
    tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,true)
    local visualTransform
    if tMesh and tRigPhysicsEditor.setVisualTransform then
        visualTransform={position=tMesh:getPos() or {},angle=tMesh:getAngle() or {},
            scale=tMesh:getScale() or {}}
        tRigPhysicsEditor.setVisualTransform(tRigPhysicsAuthoring,visualTransform.position,
            visualTransform.angle,visualTransform.scale)
    end
    tRigPhysicsEditor.updateOffsetGizmo(tRigPhysicsAuthoring,targets,true,visualTransform)
    updateArticulatedMeshPartHighlight(targets)
    updateSkeletalRigPhysicsTargetHighlight(targets)
    tImGui.Separator()
    if tImGui.Button(tLang.L('physics_rig_save') .. '##skeletalRigPhysicsSave') then
        saveRigPhysicsDefinition()
    end
end

function showArticulatedMeshRigPhysicsWorktree(isSprite)
    if not tRigPhysics then
        if tRigPhysicsLoadError then
            tImGui.TextDisabled(string.format(tLang.L('rig_simulation_rig_failed_fmt'),
                tostring(tRigPhysicsLoadError)))
        else
            tImGui.TextDisabled(tLang.L('physics_rig_articulated_requires_part'))
        end
        return
    end
    local targets = tRigPhysicsTargetCatalog or {bones={},parts={},sockets={}}
    if tRigPhysicsAuthoring.visualsDirty then
        tRigPhysicsTargets.updatePartTransforms(targets,tMesh)
        tRigPhysicsEditor.rebuildVisuals(tRigPhysicsAuthoring,targets,
            {coordinateSystem=isSprite and '2dw' or '3d',targetKinds={'part'}})
        tRigPhysicsAuthoring.visualsDirty = false
    end
    tRigPhysicsEditor.draw(tRigPhysicsAuthoring,targets,tImGui,tLang,{
        targetKinds={'part'},
        showAuthoringPose=false,
        helpKey='physics_rig_articulated_help',
        viewportHintKey='physics_rig_articulated_hint',
        storageKey='physics_rig_articulated_storage',
        requiresTargetKey='physics_rig_articulated_requires_part',
        targetLabelKey='physics_rig_articulated_subset',
        targetEndLabelKey='physics_rig_articulated_subset_end',
        sprite2d=isSprite,
        mutate=mutateArticulatedRigPhysics,
        commitLive=commitArticulatedRigPhysicsLiveEdit,
        changed=physicsEditorRefreshCapabilities,
        undo=undoArticulatedRigPhysics,
        redo=redoArticulatedRigPhysics,
        canUndo=#tRigPhysicsAuthoring.undo > 0,
        canRedo=#tRigPhysicsAuthoring.redo > 0,
    })
    tRigPhysicsEditor.setVisualVisibility(tRigPhysicsAuthoring,true)
    local visualTransform
    if tMesh and tRigPhysicsEditor.setVisualTransform then
        visualTransform={position=tMesh:getPos() or {},angle=tMesh:getAngle() or {},
            scale=tMesh:getScale() or {}}
        tRigPhysicsEditor.setVisualTransform(tRigPhysicsAuthoring,visualTransform.position,
            visualTransform.angle,visualTransform.scale)
    end
    tRigPhysicsEditor.updateOffsetGizmo(tRigPhysicsAuthoring,targets,true,visualTransform)
    updateRigPhysicsViewportHandles()
    updateArticulatedMeshPartHighlight(targets)
    tImGui.Separator()
    if tImGui.Button(tLang.L('physics_rig_save') .. '##articulatedRigPhysicsSave') then
        saveRigPhysicsDefinition()
    end
end

function showBox2dRig2d5Worktree()
    if not tRigPhysics then
        if tRigPhysicsLoadError then
            tImGui.TextDisabled(string.format(tLang.L('rig_simulation_rig_failed_fmt'),
                tostring(tRigPhysicsLoadError)))
        else
            tImGui.TextDisabled(tLang.L('rig_simulation_requires_rig'))
        end
        return
    end

    local animationKind = rigSimulationAnimationKind()
    local clipNames = rigSimulationClipNames()
    if animationKind ~= 'none' and #clipNames == 0 then
        tImGui.TextDisabled(tLang.L('rig_simulation_requires_clip'))
        return
    end
    if tRigSimulationOptions.clipIndex > #clipNames then tRigSimulationOptions.clipIndex = 1 end

    local configuredCount = 0
    for _,definition in ipairs(tRigPhysics.colliders or {}) do
        if definition.enabled ~= false then
            configuredCount = configuredCount + 1
        end
    end
    tImGui.TextDisabled(string.format(tLang.L('rig_simulation_configured_xy_fmt'),configuredCount))
    for _,issue in ipairs(tRigSimulationValidationIssues or {}) do
        tImGui.TextDisabled(rigSimulationProjectionIssueText(issue))
    end
    for index,definition in ipairs(tRigPhysics.colliders or {}) do
        if definition.enabled ~= false then
            local target = definition.target or {}
            local targetEnd = definition.targetEnd
            local targetText = tostring(target.kind or '?') .. ':' .. tostring(target.id or '?')
            if targetEnd then
                targetText = targetText .. ' -> ' .. tostring(targetEnd.kind or '?') .. ':' .. tostring(targetEnd.id or '?')
            end
            local label = tostring(definition.id) .. ' | ' .. targetText
            if tImGui.Selectable(label .. '##rigSimulationCollider' .. tostring(index),
                tRigSimulationOptions.selectedColliderIndex == index) then
                tRigSimulationOptions.selectedColliderIndex = index
                syncRigSimulationCubeFromCollider(definition)
                tRigSimulationOptions.addKindIndex = bSpriteBackedObject and 1 or 4
            end
        end
    end
    showRigSimulationTransformControls()
    tImGui.Separator()
    tImGui.Text(tLang.L('rig_simulation_add_type'))
    local addKindIndex = tRigSimulationOptions.addKindIndex
    addKindIndex = tImGui.RadioButton(tLang.L('rectangle') .. '##rigSimulationRectangle',addKindIndex,1)
    addKindIndex = tImGui.RadioButton(tLang.L('circle') .. '##rigSimulationCircle',addKindIndex,2)
    addKindIndex = tImGui.RadioButton(tLang.L('triangle') .. '##rigSimulationTriangle',addKindIndex,3)
    if not bSpriteBackedObject then
        addKindIndex = tImGui.RadioButton(tLang.L('cube') .. '##rigSimulationCube',addKindIndex,4)
    elseif addKindIndex > 3 then
        addKindIndex = 1
    end
    tRigSimulationOptions.addKindIndex = addKindIndex
    local selectedKind = getRigSimulationSelectedKind()
    local selectedOptions = tRigSimulationOptions[selectedKind]
    local widthChanged,newWidth = tImGui.DragFloat(tLang.L('width') .. '##rigSimulationWidth',
        selectedOptions.width,1,1,10000,'%.1f')
    if widthChanged then selectedOptions.width = math.max(newWidth,1) end
    local heightChanged,newHeight = tImGui.DragFloat(tLang.L('height') .. '##rigSimulationHeight',
        selectedOptions.height,1,1,10000,'%.1f')
    if heightChanged then selectedOptions.height = math.max(newHeight,1) end
    if selectedKind == 'cube' then
        local depthChanged,newDepth = tImGui.DragFloat(tLang.L('depth') .. '##rigSimulationDepth',
            selectedOptions.depth,1,1,10000,'%.1f')
        if depthChanged then selectedOptions.depth = math.max(newDepth,1) end
    end
    if tImGui.Button(tLang.L('rig_simulation_add_selected') .. '##rigSimulationAdd') then
        addRigSimulationPrimitive(selectedKind)
    end
    tImGui.TextDisabled(tLang.L('rig_simulation_right_click_hint'))
    tImGui.TextDisabled(tLang.L('rig_simulation_drag_mesh_hint'))
    tImGui.TextDisabled(tLang.L('rig_simulation_drag_object_hint'))

    if not tRigSimulation then
        if tImGui.Button(tLang.L('rig_simulation_start') .. '##box2dRigStart') then
            startRigPhysicsSimulation()
        end
    else
        tImGui.Text(tLang.L('rig_simulation_running'))
        if tImGui.Button(tLang.L('stop_simulation') .. '##box2dRigStop') then
            stopPhysicsSimulation()
            return
        end
        if tImGui.Button(tLang.L('box2d_simulation_reset') .. '##box2dRigReset') then
            startRigPhysicsSimulation()
            return
        end
    end
    showRigSimulationAnimationControls()
    tImGui.Separator()
    if tImGui.Button(tLang.L('rig_simulation_run_preview') .. '##rigSimulationRunPreview') then
        runRigPhysicsPreview()
    end
    if tImGui.Button(tLang.L('rig_simulation_save_preview_as') .. '##rigSimulationSavePreview') then
        saveRigPhysicsPreviewAs()
    end
end

function main_menu_physic_editor()
    if (tImGui.BeginMainMenuBar()) then
        if tImGui.BeginMenu(tLang.L("menu_file")) then
            
            local pressed,checked = tImGui.MenuItem(tLang.L("load_mesh"), "Ctrl+O", false)
            if pressed then
                onLoadMesh()
            end
            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("save_mesh"), "Ctrl+S", false)
            if pressed then
                onSaveMesh()
            end

            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("menu_quit"), "Alt+F4", false)
            if pressed then
                mbm.quit()
            end
            tImGui.EndMenu();
        end
        
        if tImGui.BeginMenu(tLang.L("menu_physics")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("show_physics_options"), 'Ctrl+P', false)
            if pressed then
                bShowEditPhysics = true
            end

            local bSimulateOpen = tImGui.BeginMenu(tLang.L("simulate"), true)
            if bSimulateOpen then
                local state = ensurePhysicsEditorState()
    if bIs3d then
                    if state.capabilities.box2d_rig_2_5d then
                        local pressed = tImGui.MenuItem(tLang.L('rig_simulation_open_worktree'),nil,false)
                        if pressed then
                            bShowEditPhysics = true
                            setPhysicsEditorWorktree('box2d_rig_2_5d')
                        end
                    elseif not tRigPhysics then
                        tImGui.TextDisabled(tLang.L('rig_simulation_requires_rig'))
                    else
                        tImGui.TextDisabled(tLang.L('rig_simulation_requires_target'))
                    end
                elseif state.capabilities.box2d_rig_sprite then
                    local pressed = tImGui.MenuItem(tLang.L('rig_simulation_open_worktree'),nil,false)
                    if pressed then
                        bShowEditPhysics = true
                        setPhysicsEditorWorktree('box2d_rig_sprite')
                    end
                else
                    if tInfoPhysics and #tInfoPhysics > 0 then
                        local pressed = tImGui.MenuItem(tLang.L('box2d_simulation_open'),nil,false)
                        if pressed then
                            bShowEditPhysics = true
                            setPhysicsEditorWorktree('box2d_simulation')
                        end
                    else
                        tImGui.MenuItem(tLang.L("no_physics_available"),nil,false)
                    end
                end
                tImGui.EndMenu()
            end
            tImGui.EndMenu()
        end

        if tImGui.BeginMenu(tLang.L("menu_run")) then
            local canPreview = physicsEditorRigSimulationActive()
                and tRigPhysics ~= nil
            if canPreview then
                if tImGui.MenuItem(tLang.L('rig_simulation_run_preview'), 'F5', false) then
                    runRigPhysicsPreview()
                end
                if tImGui.MenuItem(tLang.L('rig_simulation_save_preview_as'), nil, false) then
                    saveRigPhysicsPreviewAs()
                end
            else
                tImGui.TextDisabled(tLang.L('rig_simulation_preview_requires_rig'))
            end
            tImGui.EndMenu()
        end

        tLang.renderLanguageSubmenu()

        if tImGui.BeginMenu(tLang.L("menu_options")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("show_alpha_pattern"), true, alphaPatternVisible())
            if pressed then
                setAlphaPatternVisible(checked)
                bUseSolidColorBackGround = not checked
            end

            bShowOrigin = tImGui.Checkbox(tLang.L("show_origin"), bShowOrigin)
            tLineCenterX.visible = bShowOrigin
            tLineCenterY.visible = bShowOrigin
            bUseSolidColorBackGround = tImGui.Checkbox(tLang.L("background_solid_color"), bUseSolidColorBackGround)

            if bUseSolidColorBackGround then
                setAlphaPatternVisible(false)
                local label    = 'Background'
                local flags    = 0
                local clicked, tRgb = tImGui.ColorEdit3(label, tUtil.tColorBackground, flags)
                if clicked then
                    tUtil.tColorBackground = tRgb
                    mbm.setColor(tUtil.tColorBackground.r,tUtil.tColorBackground.g,tUtil.tColorBackground.b)
                end
            else
                setAlphaPatternVisible(true)
            end

            tImGui.EndMenu()
        end

        if tImGui.BeginMenu(tLang.L("menu_about")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("physic_editor"), nil, false)
            if pressed then
                tLang.openDocumentation("editors.html#physic-editor")
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("mbm_engine"), nil, false)
            if pressed then
                tLang.openDocumentation()
            end

            if tImGui.BeginMenu(tLang.L("menu_version")) then
                tImGui.TextDisabled(string.format('%s\nIMGUI: %s\nBox2d:%s', mbm.get('version'),tImGui.GetVersion(),box2d:getVersion()))
                tImGui.EndMenu()
            end
            
            tImGui.EndMenu()
        end

        
        tImGui.EndMainMenuBar()
    end
end

function showEditPhysics()
    if tMesh == nil then
        tUtil.showMessageWarn(tLang.L("no_mesh_to_edit_physics"))
        bShowEditPhysics = false
        return
    end

    -- 3D objects only ever creatable-shape into Cube(1), Complex(6), Variable polyhedron(7), or Sphere(3) -- the four
    -- shapes completeBody's else-if chain actually builds a body for (Bullet3D has no usable
    -- 'triangle' shape, and box2d-only decomposed variants don't apply to a 3D body) -- if a
    -- previous 2D-only selection (rectangle_triangle/circle_triangle/triangle/etc.) is still
    -- stored when switching to a 3D mesh, none of the visible radio buttons would show as
    -- selected. Default to Cube.
    if bIs3d and tPhysicsOptions.iIndexPrimitiveType ~= 1
             and tPhysicsOptions.iIndexPrimitiveType ~= 3
             and tPhysicsOptions.iIndexPrimitiveType ~= 6
             and tPhysicsOptions.iIndexPrimitiveType ~= 7 then
        tPhysicsOptions.iIndexPrimitiveType = 1
    end
    if not bIs3d and tPhysicsOptions.iIndexPrimitiveType ~= 1
             and tPhysicsOptions.iIndexPrimitiveType ~= 2
             and tPhysicsOptions.iIndexPrimitiveType ~= 3
             and tPhysicsOptions.iIndexPrimitiveType ~= 4
             and tPhysicsOptions.iIndexPrimitiveType ~= 5 then
        tPhysicsOptions.iIndexPrimitiveType = 1
    end

    local width = 320
    local x_pos, y_pos = 0, 0
    local fixedWorktreeItemWidth = 160
    local tSizeBtn   = {x=width - 20,y=0} -- size button
    tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_edit_physics,x_pos,y_pos,width)
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_edit_physics), true, 0)
    
    if is_opened then
        -- The panel may be resized, but its controls retain the compact authoring width.
        tImGui.PushItemWidth(fixedWorktreeItemWidth)
        showPhysicsEditorWorktreeShell(function()

        tImGui.Text(tLang.L("primitive_type"))
        local indexPrimitive = tPhysicsOptions.iIndexPrimitiveType
        -- The asset type fixes the edit target. The viewport never promotes a sprite into 3D.
        if not bIs3d then
            indexPrimitive       = tImGui.RadioButton(tLang.L("rectangle"), indexPrimitive, 1)
            indexPrimitive       = tImGui.RadioButton(tLang.L("rectangle_triangle"), indexPrimitive, 2)
            if indexPrimitive == 2 then
                tImGui.SameLine()
                tImGui.PushItemWidth(70)
                local step,step_fast,flags = 2,2,0
                local result, iValue = tImGui.InputInt('##PrimitivesRect',tPhysicsOptions.iPrimitivesRectangle,step,step_fast,flags)
                if result  and iValue > 1 and iValue < 1000 and iValue % 2 == 0 then
                    tPhysicsOptions.iPrimitivesRectangle = iValue
                end
                tImGui.PopItemWidth()
            end

            -- Same underlying type='sphere' data as 3D's "Sphere" (index 3) -- kept as the quick,
            -- 2D-flavored "Circle" entry point here among the native 2D options.
            indexPrimitive       = tImGui.RadioButton(tLang.L("circle"), indexPrimitive, 3)
            indexPrimitive       = tImGui.RadioButton(tLang.L("circle_triangle"), indexPrimitive, 4)
            if indexPrimitive == 4 then
                tImGui.SameLine()
                tImGui.PushItemWidth(70)
                local step,step_fast,flags = 1,1,0
                local result, iValue = tImGui.InputInt('##PrimitivesCircle',tPhysicsOptions.iPrimitivesCircle,step,step_fast,flags)
                if result  and iValue > 3 and iValue < 1000 then
                    tPhysicsOptions.iPrimitivesCircle = iValue
                end
                tImGui.PopItemWidth()
            end
            indexPrimitive       = tImGui.RadioButton(tLang.L("triangle"), indexPrimitive, 5)
        else
            -- 3D legacy physics supports cube, sphere and convex polyhedron.
            indexPrimitive       = tImGui.RadioButton(tLang.L("cube"), indexPrimitive, 1)
            indexPrimitive       = tImGui.RadioButton(tLang.L("complex_cube"), indexPrimitive, 6)
            indexPrimitive       = tImGui.RadioButton(tLang.L("convex_polyhedron"), indexPrimitive, 7)
            if indexPrimitive == 7 then
                tImGui.SameLine()
                tImGui.PushItemWidth(70)
                local result, iValue = tImGui.InputInt('##ConvexPolyhedronPoints', tPhysicsOptions.iConvexPolyhedronPoints, 1, 4, 0)
                if result and iValue >= 4 and iValue <= 100 then
                    tPhysicsOptions.iConvexPolyhedronPoints = iValue
                end
                tImGui.PopItemWidth()
            end
            indexPrimitive       = tImGui.RadioButton(tLang.L("sphere"), indexPrimitive, 3)
        end
        local tSizeBtn       = {x=width - 20,y=0} -- size button

        local color             = {r=1,g=1,b=0.4,a=1}
        local thickness         =  5.0
        local winPos            = tImGui.GetCursorScreenPos()
        if indexPrimitive == 1 and not bIs3d then
            local p_min             = {x = winPos.x + 75,  y = winPos.y + 15}
            local p_max             = {x = winPos.x + 125, y = winPos.y + 65}
            local rounding          =  2.0
            local rounding_corners  =  tImGui.Flags('ImDrawFlags_RoundCornersAll')
            tImGui.AddRect(p_min, p_max, color, rounding, rounding_corners, thickness)
        elseif indexPrimitive == 2 then
            local p_min             = {x = winPos.x + 75,  y = winPos.y + 15}
            local p_max             = {x = winPos.x + 125, y = winPos.y + 65}
            local rounding          =  2.0
            local rounding_corners  =  tImGui.Flags('ImDrawFlags_RoundCornersAll')
            tImGui.AddRect(p_min, p_max, color, rounding, rounding_corners, thickness)
            tImGui.AddLine(p_min,p_max,color,thickness)
            if tPhysicsOptions.iPrimitivesRectangle > 2 then
                local width = p_max.x - p_min.y
                local p_min             = {x = winPos.x + 75  - width - 10,  y = winPos.y + 15}
                local p_max             = {x = winPos.x + 125 - width - 10, y = winPos.y + 65}
                tImGui.AddRect(p_min, p_max, color, rounding, rounding_corners, thickness)
                tImGui.AddLine(p_min,p_max,color,thickness)
            end
        elseif indexPrimitive == 3 then
            local center        = {x=winPos.x + 100,y=winPos.y + 25 + 7.5}
            local radius        = 25
            tImGui.AddCircle(center, radius, color, 18, thickness)
        elseif indexPrimitive == 4 then
            local center        = {x=winPos.x + 100,y=winPos.y + 25 + 7.5}
            local radius        = 25
            local num_segments  = tPhysicsOptions.iPrimitivesCircle
            tImGui.AddNgon(center, radius, color, num_segments, thickness)
        elseif indexPrimitive == 5 then
            local p1     = {x=0 +  winPos.x + 75,y=50 + winPos.y + 15}
            local p2     = {x=25 + winPos.x + 75,y=0  + winPos.y + 15}
            local p3     = {x=50 + winPos.x + 75,y=50 + winPos.y + 15}
            tImGui.AddTriangle(p1, p2, p3, color, thickness + 5)
        elseif indexPrimitive == 6 or indexPrimitive == 7 or (indexPrimitive == 1 and bIs3d) then
            -- simple isometric-cube icon: two offset squares joined by 4 diagonals -- shared by
            -- Complex(Cube), variable polyhedron and 3D's "Cube" alike, they're all 3D volumes
            local off  = 18
            local p_min = {x = winPos.x + 75,       y = winPos.y + 15 + off}
            local p_max = {x = winPos.x + 125,      y = winPos.y + 65 + off}
            local q_min = {x = winPos.x + 75 + off, y = winPos.y + 15}
            local q_max = {x = winPos.x + 125 + off,y = winPos.y + 65}
            tImGui.AddRect(p_min, p_max, color, 0, 0, thickness)
            tImGui.AddRect(q_min, q_max, color, 0, 0, thickness)
            tImGui.AddLine({x=p_min.x,y=p_min.y}, {x=q_min.x,y=q_min.y}, color, thickness)
            tImGui.AddLine({x=p_max.x,y=p_min.y}, {x=q_max.x,y=q_min.y}, color, thickness)
            tImGui.AddLine({x=p_min.x,y=p_max.y}, {x=q_min.x,y=q_max.y}, color, thickness)
            tImGui.AddLine({x=p_max.x,y=p_max.y}, {x=q_max.x,y=q_max.y}, color, thickness)
        end

        tPhysicsOptions.iIndexPrimitiveType = indexPrimitive

        local step       =  1
        local step_fast  =  10
        
        winPos.y = winPos.y + 100
        tImGui.SetCursorScreenPos(winPos)
        
        if tImGui.Button(tLang.L("add_physic_btn"), tSizeBtn) then
            createPhysicsPrimitive(indexPrimitive)
        end

        tImGui.Separator()

        if tImGui.Button(tLang.L("enable_select_all"), tSizeBtn) then
            for i=1, #tInfoPhysics do
                local tPhysic       = tInfoPhysics[i]
                tPhysic.selectable = isPhysicsEditorVisible(tPhysic)
            end
        end

        if tImGui.Button(tLang.L("disable_select_all"), tSizeBtn) then
            for i=1, #tInfoPhysics do
                local tPhysic       = tInfoPhysics[i]
                tPhysic.selectable = false
            end
        end

        tImGui.Separator()

        local height_in_items  =  -1
        local items            = {}
        for i=1, tMesh:getTotalAnim() do
            local str = select(1,tMesh:getAnim(i))
            table.insert(items,str)
        end
        
        local current_item     = select(2,tMesh:getAnim())
        local ret, current_item, item_as_string = tImGui.Combo('Animation', current_item, items, height_in_items)
        if ret then
            tMesh:setAnim(current_item)
        end

        tImGui.Separator()
        
        local step       =  1.0
        local step_fast  =  10.0
        local format     = "%.3f"
        local flags      =  0
        tImGui.PushItemWidth(150)
        if tImGui.TreeNode('##physics_tree', tLang.L("physics")) then
            tInfoPhysics:highLightPoint(nil) --disable high light before each loop
            for i=1, #tInfoPhysics do
                local tPhysic       = tInfoPhysics[i]
                local id_node       = '##physics_' .. tostring(i) .. '_' .. tPhysic.type
                local flag_node     = 0
                
                local typeLabel = tPhysic.type_info
                if typeLabel == 'convex_polyhedron_8' then
                    typeLabel = tLang.L('complex_cube')
                elseif typeLabel == 'convex_polyhedron' then
                    typeLabel = tLang.L('convex_polyhedron')
                end
                if tImGui.TreeNodeEx(typeLabel .. string.format('[%d]',i),flag_node,id_node) then
                    if tImGui.Button(tLang.L('center_physics') .. '##center_physics_' .. tostring(i), {x=0,y=0}) then
                        if centerPhysicsOnMesh(tPhysic) then
                            updatePhysics(tPhysic)
                        else
                            tUtil.showMessageWarn(tLang.L('physics_bounds_unavailable'))
                        end
                    end
                    local bPreviousVisible = isPhysicsEditorVisible(tPhysic)
                    local bEditorVisible = tImGui.Checkbox(tLang.L("visible") .. '##EVisible' .. tostring(i), bPreviousVisible)
                    tPhysic.bEditorVisible = bEditorVisible
                    if not bEditorVisible then
                        tPhysic.selectable = false
                    end
                    tImGui.BeginDisabled(not bEditorVisible)
                    tPhysic.selectable = tImGui.Checkbox(tLang.L("selectable") .. '##ESelectable' .. tostring(i), tPhysic.selectable == true)
                    tImGui.EndDisabled()
                    if bEditorVisible ~= bPreviousVisible then
                        syncPhysicsEditorVisibility(tPhysic)
                        if not bEditorVisible and tInfoPhysics.iIndexSelected == i then
                            tHighLightPoint.visible = false
                        end
                    end

                    if tPhysic.type_info == 'rectangle' then
                        local label    = tLang.L("axis_x") .. string.format('##rectangle_%d_x', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                        if result then
                            tPhysic.x = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i)
                        end

                        local label    = tLang.L("axis_y") .. string.format('##rectangle_%d_y', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                        if result then
                            tPhysic.y = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i)
                        end

                        local label    = tLang.L("width") .. string.format('##rectangle_%d_width', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.width, step, step_fast, format, flags)
                        if result then
                            if fValue > 0 then
                                tPhysic.width = fValue
                                updatePhysics(tPhysic)
                            end
                        end
                        
                        local label    = tLang.L("height") .. string.format('##rectangle_%d_height', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.height, step, step_fast, format, flags)
                        if result then
                            if fValue > 0 then
                                tPhysic.height = fValue
                                updatePhysics(tPhysic)
                            end
                        end
                        
                    elseif tPhysic.type_info == 'cube' then
                            -- Only ever reached for 3D (setupPhysics3d sets type_info='cube';
                            -- setupPhysics2d's 'cube' branch sets type_info='rectangle' instead
                            -- and has its own GUI section above) -- so z/depth are always relevant
                            -- here, unlike the 2D 'rectangle' section which has neither.
                            local label    = tLang.L("axis_x") .. string.format('##cube_%d_x', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.x = fValue
                                updatePhysics(tPhysic)
                            end

                            local label    = tLang.L("axis_y") .. string.format('##cube_%d_y', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.y = fValue
                                updatePhysics(tPhysic)
                            end

                            local label    = tLang.L("axis_z") .. string.format('##cube_%d_z', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.z, step, step_fast, format, flags)
                            if result then
                                tPhysic.z = fValue
                                updatePhysics(tPhysic)
                            end

                            local label    = tLang.L("width") .. string.format('##cube_%d_width', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.width, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.width = fValue
                                    updatePhysics(tPhysic)
                                end
                            end

                            local label    = tLang.L("height") .. string.format('##cube_%d_height', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.height, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.height = fValue
                                    updatePhysics(tPhysic)
                                end
                            end

                            local label    = tLang.L("depth") .. string.format('##cube_%d_depth', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.depth or tPhysic.width, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.depth = fValue
                                    updatePhysics(tPhysic)
                                end
                            end
                            --if tImGui.IsItemHovered(0) then
                            --    tLinesPhysics:setColor(1,0,1)
                            --end
                    elseif tPhysic.type == 'sphere' then
                        local label    = tLang.L("axis_x") .. string.format('##sphere_%d_x', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                        if result then
                            tPhysic.x = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i)
                        end

                        local label    = tLang.L("axis_y") .. string.format('##sphere_%d_y', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                        if result then
                            tPhysic.y = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i)
                        end

                        local label    = tLang.L("ray") .. string.format('##sphere_%d_ray', i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.ray, step, step_fast, format, flags)
                        if result then
                            if fValue > 0 then
                                tPhysic.ray = fValue
                                updatePhysics(tPhysic)
                            end
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i)
                        end

                    elseif tPhysic.type == 'triangle' then
                        -- No separate pivot x/y field here: triangle geometry is fully defined by
                        -- points a/b/c below. A pivot field existed in the GUI here previously but
                        -- was dead (every triangle is created with a fixed x=0,y=0,z=0 placeholder
                        -- that setupPhysics2d's triangle rebuild never reads) -- removed rather than
                        -- wired up, matching how 'complex' also has no separate pivot field.
                        local label    = string.format('#%dX##triangle_%d_x',1,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.a.x, step, step_fast, format, flags)
                        if result then
                            tPhysic.a.x = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,1)
                        end

                        local label    = string.format('#%dY##triangle_%d_y',1,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.a.y, step, step_fast, format, flags)
                        if result then
                            tPhysic.a.y = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,1)
                        end

                        local label    = string.format('#%dX##triangle_%d_x',2,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.b.x, step, step_fast, format, flags)
                        if result then
                            tPhysic.b.x = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,2)
                        end

                        local label    = string.format('#%dY##triangle_%d_y',2,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.b.y, step, step_fast, format, flags)
                        if result then
                            tPhysic.b.y = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,2)
                        end

                        local label    = string.format('#%dX##triangle_%d_x',3,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.c.x, step, step_fast, format, flags)
                        if result then
                            tPhysic.c.x = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,3)
                        end

                        local label    = string.format('#%dY##triangle_%d_y',3,i)
                        local result, fValue = tImGui.InputFloat(label, tPhysic.c.y, step, step_fast, format, flags)
                        if result then
                            tPhysic.c.y = fValue
                            updatePhysics(tPhysic)
                        end
                        if tImGui.IsItemHovered(0) then
                            tInfoPhysics:highLightPoint(i,3)
                        end
                    elseif tPhysic.type == 'convex_polyhedron_8' or tPhysic.type == 'complex' then
                        for pi,l in ipairs(BOX_LETTERS) do
                            local p = tPhysic[l]
                            local label    = string.upper(l) .. tLang.L("axis_x") .. string.format('##complex_%d_%s_x', i, l)
                            local result, fValue = physicsInputFloat(label, p.x, tPhysic.selectedPoint == l, step, step_fast, format, flags)
                            if result then
                                p.x = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pi)
                            end

                            local label    = string.upper(l) .. tLang.L("axis_y") .. string.format('##complex_%d_%s_y', i, l)
                            local result, fValue = physicsInputFloat(label, p.y, tPhysic.selectedPoint == l, step, step_fast, format, flags)
                            if result then
                                p.y = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pi)
                            end

                            local label    = string.upper(l) .. tLang.L("axis_z") .. string.format('##complex_%d_%s_z', i, l)
                            local result, fValue = physicsInputFloat(label, p.z, tPhysic.selectedPoint == l, step, step_fast, format, flags)
                            if result then
                                p.z = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pi)
                            end
                        end
                    elseif tPhysic.type == 'convex_polyhedron' then
                        for pointIndex,p in ipairs(tPhysic.points or {}) do
                            local label    = string.format('#%dX##polyhedron_%d_%d_x', pointIndex, i, pointIndex)
                            local result, fValue = physicsInputFloat(label, p.x, tPhysic.selectedPoint == pointIndex, step, step_fast, format, flags)
                            if result then
                                p.x = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pointIndex)
                            end

                            local label    = string.format('#%dY##polyhedron_%d_%d_y', pointIndex, i, pointIndex)
                            local result, fValue = physicsInputFloat(label, p.y, tPhysic.selectedPoint == pointIndex, step, step_fast, format, flags)
                            if result then
                                p.y = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pointIndex)
                            end

                            local label    = string.format('#%dZ##polyhedron_%d_%d_z', pointIndex, i, pointIndex)
                            local result, fValue = physicsInputFloat(label, p.z or 0, tPhysic.selectedPoint == pointIndex, step, step_fast, format, flags)
                            if result then
                                p.z = fValue
                                updatePhysics(tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tInfoPhysics:highLightPoint(i,pointIndex)
                            end
                        end
                        local pointCount = #(tPhysic.points or {})
                        if pointCount < 100 then
                            if tImGui.Button(tLang.L("add_point") .. string.format('##polyhedron_add_%d', i), {x=0,y=0}) then
                                if addConvexPolyhedronPoint(tPhysic) then
                                    updatePhysics(tPhysic)
                                end
                            end
                        end
                        tImGui.SameLine()
                        tImGui.TextDisabled(string.format('%d/100', pointCount))
                    end
                    if tImGui.Button(tLang.L("delete_physic"), {x=0,y=0}) then
                        table.remove(tInfoPhysics,i)
                        tPhysic:destroy()
                        tInfoPhysics:unSelectFrame()
                        physicsEditorRefreshCapabilities()
                        tImGui.TreePop()
                        break
                    end
                    tImGui.TreePop()
                end
            end
            tImGui.TreePop()
        end
        tImGui.PopItemWidth()
        end)
        tImGui.PopItemWidth()
    end
    if closed_clicked then
        if ensurePhysicsEditorState().activeWorktree == 'box2d_simulation' or
            physicsEditorRigSimulationActive() then
            stopPhysicsSimulation()
        end
        bShowEditPhysics = false
    end
    tImGui.End()
end

function onKeyDown(key)
    if key == mbm.getKeyCode('control') then
        keyControlPressed = true
    elseif key == mbm.getKeyCode('shift') then
        keyShiftPressed = true
    elseif key == mbm.getKeyCode('F5') then
        if physicsEditorRigSimulationActive() then
            runRigPhysicsPreview()
        end
    elseif key == mbm.getKeyCode('esc') then
        if tInfoPhysics then
            tInfoPhysics:unSelectFrame()
        end
    elseif key == mbm.getKeyCode('delete') then
        if tInfoPhysics and tInfoPhysics.iIndexSelected <= #tInfoPhysics and tInfoPhysics.iIndexSelected > 0  then
            local tPhysic = tInfoPhysics[tInfoPhysics.iIndexSelected]
            table.remove(tInfoPhysics,tInfoPhysics.iIndexSelected)
            tPhysic:destroy()
            tInfoPhysics:unSelectFrame()
            physicsEditorRefreshCapabilities()
        end
    elseif keyControlPressed then
        if key == mbm.getKeyCode('S') then -- Ctrl+S
            onSaveMesh()
        elseif key == mbm.getKeyCode('O') then -- Ctrl+O
            onLoadMesh()
        elseif key == mbm.getKeyCode('P') then -- Ctrl+P
            bShowEditPhysics = true
        end
    elseif bIs3d and not keyControlPressed and key == mbm.getKeyCode('W') then
        cameraMove.forward = 1
    elseif bIs3d and not keyControlPressed and key == mbm.getKeyCode('S') then
        cameraMove.forward = -1
    elseif bIs3d and not keyControlPressed and key == mbm.getKeyCode('A') then
        cameraMove.right = -1
    elseif bIs3d and not keyControlPressed and key == mbm.getKeyCode('D') then
        cameraMove.right = 1
    elseif bIs3d and key == mbm.getKeyCode('pageup') then
        cameraMove.vertical = 1
    elseif bIs3d and key == mbm.getKeyCode('pagedown') then
        cameraMove.vertical = -1
    end
end

function onKeyUp(key)
    if key == mbm.getKeyCode('control') then
        keyControlPressed = false
    elseif key == mbm.getKeyCode('shift') then
        keyShiftPressed = false
    elseif key == mbm.getKeyCode('W') or key == mbm.getKeyCode('S') then
        cameraMove.forward = 0
    elseif key == mbm.getKeyCode('A') or key == mbm.getKeyCode('D') then
        cameraMove.right = 0
    elseif key == mbm.getKeyCode('pageup') or key == mbm.getKeyCode('pagedown') then
        cameraMove.vertical = 0
    end
end

function setTarget(x,y)
    x , y = x / tPhysicSimulate:getScale(),y / tPhysicSimulate:getScale() -- we have to consider the scale
    if tMouseJoint then
        tMouseJoint:setTarget(x,y)
    end
    tJoint.target.x,tJoint.target.y = x,y
end

function beginBox2dSimulationPointer(x,y)
    if not tPhysicSimulate or not tBox2dSimulation then return end
    bEnableMoveWorld = true
    local worldX,worldY = box2dSimulationScreenToWorld(x,y)
    if not worldX or not worldY then return end
    for i=2,#tSimulate do
        local object = tSimulate[i]
        if tPhysicSimulate:testPoint(object,worldX,worldY) and tMouseJoint == nil then
            tJoint.maxForce = 1000 * tPhysicSimulate:getMass(object)
            setTarget(worldX,worldY)
            if tPhysicSimulate:joint(object,object,tJoint) > 0 then
                tMouseJoint = tPhysicSimulate:getJoint(object)
                tMeshJoint = object
                bEnableMoveWorld = false
                break
            end
        end
    end
end

function beginRigSimulationPointer(x,y)
    if not tPhysicSimulate or not tRigSimulation then return false end
    local worldX,worldY = rigSimulationPlaneHit(x,y)
    if not worldX or not worldY then return false end
    for index=2,#tSimulate do
        local object = tSimulate[index]
        if tPhysicSimulate:testPoint(object,worldX,worldY) and tMouseJoint == nil then
            tJoint.maxForce = 1000 * tPhysicSimulate:getMass(object)
            setTarget(worldX,worldY)
            if tPhysicSimulate:joint(object,object,tJoint) > 0 then
                tMouseJoint = tPhysicSimulate:getJoint(object)
                tMeshJoint = object
                tRigSimulationPointer.dragging = true
                bEnableMoveWorld = false
                return true
            end
        end
    end
    return false
end

function beginRigSimulationMeshPointer(x,y)
    if not tMesh or not tRigSimulation or not tRigSimulationPointer then return false end
    if type(tMesh.collide) ~= 'function' then return false end
    local ok,hit = dpCall(function() return tMesh:collide(x,y,true) end)
    if not ok or not hit then return false end
    local worldX,worldY = rigSimulationPlaneHit(x,y)
    if not worldX or not worldY then return false end
    local position = tMesh:getPos() or {}
    tRigSimulationPointer.draggingMesh = true
    tRigSimulationPointer.moved = false
    tRigSimulationPointer.meshOffsetX = worldX - (position.x or 0)
    tRigSimulationPointer.meshOffsetY = worldY - (position.y or 0)
    bEnableMoveWorld = false
    return true
end

function moveRigSimulationMeshPointer(x,y)
    if not tRigSimulationPointer or not tRigSimulationPointer.draggingMesh then return false end
    local worldX,worldY = rigSimulationPlaneHit(x,y)
    if not worldX or not worldY then return true end
    local position = tMesh and tMesh:getPos() or {}
    local nextX = worldX - (tRigSimulationPointer.meshOffsetX or 0)
    local nextY = worldY - (tRigSimulationPointer.meshOffsetY or 0)
    tMesh:setPos(nextX,nextY,position.z or rigSimulationPlaneDepth())
    if math.abs(x - tRigSimulationPointer.x) > 2 or
        math.abs(y - tRigSimulationPointer.y) > 2 then
        tRigSimulationPointer.moved = true
    end
    return true
end


function onTouchDown(key,x,y)
    local IsAnyWindowHovered = tImGui.IsAnyWindowHovered()
    isClickedMouseLeft = key == 0
    if physicsEditorMouseCaptured() then
        isClickedMouseLeft = false
        return
    end
    if (bIs3d or physicsEditorRigSimulationActive()) and key == 1 and not IsAnyWindowHovered then
        if not cameraMousePan then return end
        cameraMousePan.active = true
        cameraMousePan.x, cameraMousePan.y = x, y
        tRigSimulationPointer.active =
            physicsEditorRigSimulationActive() and tRigSimulation ~= nil
        tRigSimulationPointer.moved = false
        tRigSimulationPointer.x, tRigSimulationPointer.y = x, y
        return
    end
    camera2d.mx = x
    camera2d.my = y
    lastMouse3d.x = x
    lastMouse3d.y = y

    local activeWorktree=ensurePhysicsEditorState().activeWorktree
    if key==0 and ((bIs3d and (activeWorktree=='rig_physics_skeletal_mesh' or
        activeWorktree=='rig_physics_articulated_mesh')) or
        activeWorktree=='rig_physics_articulated_sprite') then
        local targets=tRigPhysicsTargetCatalog or {bones={},parts={},sockets={}}
        local transform=tMesh and {position=tMesh:getPos() or {},angle=tMesh:getAngle() or {},
            scale=tMesh:getScale() or {}} or nil
        local axisName,geometry=tRigPhysicsEditor.hitTestOffsetGizmo(
            tRigPhysicsAuthoring,targets,x,y,transform)
        if axisName and geometry then
            local axes={x={x=1,y=0,z=0},y={x=0,y=1,z=0},z={x=0,y=0,z=1}}
            local axis=axes[axisName]
            local parameter
            if geometry.coordinateSystem=='2dw' then
                local worldX,worldY=mbm.to2dw(x,y)
                parameter=worldX*axis.x+worldY*axis.y
            else
                parameter=rayAxisParameter(x,y,geometry.worldCenter,axis)
            end
            local baseOffset=parameter and
                tRigPhysicsEditor.beginOffsetViewportEdit(tRigPhysicsAuthoring) or nil
            if baseOffset then
                tRigPhysicsOffsetDrag={axisName=axisName,axis=axis,
                    startParameter=parameter,geometry=geometry,baseOffset=baseOffset,
                    transform=transform,moved=false}
                isClickedMouseLeft=false
                bEnableMoveWorld=false
                return
            end
        end
        if activeWorktree=='rig_physics_skeletal_mesh' then
            local picked=pickSkeletalRigPhysicsBone(x,y)
            if picked then
                if tRigPhysicsAuthoring and tRigPhysicsAuthoring.selectedId == nil then
                    tRigPhysicsEditor.selectBone(tRigPhysicsAuthoring,
                        targets.bones,picked.index,keyShiftPressed and 'end' or 'start')
                end
                tRigPhysicsBonePickPressed=true
                isClickedMouseLeft=false
                bEnableMoveWorld=false
            end
            return
        end
    end

    if ensurePhysicsEditorState().activeWorktree == 'render_bounds' then
        if key == 0 and not bIs3d then
            local handleIndex = renderBoundsHandleAt(x,y)
            if handleIndex ~= 0 then
                tRenderBoundsDragging = handleIndex
                bEnableMoveWorld = false
            end
        end
        return
    end

    if ensurePhysicsEditorState().activeWorktree == 'rig_physics_articulated_sprite' and
        key == 0 and not IsAnyWindowHovered then
        if beginRigPhysicsViewportEdit(x,y) then return end
    end

    if ensurePhysicsEditorState().activeWorktree == 'box2d_simulation' then
        if key == 0 then
            beginBox2dSimulationPointer(x,y)
        elseif key == 1 then
            local worldX,worldY = mbm.to2dw(x,y)
            addBox2dSimulationPrimitive(getBox2dSimulationSelectedKind(),worldX,worldY)
        end
        return
    end

    if physicsEditorRigSimulationActive() and not bIs3d and key == 1 and not IsAnyWindowHovered then
        tRigSimulationPointer.active = true
        tRigSimulationPointer.moved = false
        tRigSimulationPointer.x,tRigSimulationPointer.y = x,y
        return
    end

    if physicsEditorRigSimulationActive() and key == 0 then
        if beginRigSimulationPointer(x,y) then return end
        if beginRigSimulationMeshPointer(x,y) then
            tRigSimulationPointer.x,tRigSimulationPointer.y = x,y
            return
        end
    end

    if not IsAnyWindowHovered and tInfoPhysics then
        -- 3D handle-drag hit-test takes priority over both orbit and the ordinary 2D-flavored
        -- selection logic below, but only when a shape is already selected -- otherwise every
        -- ordinary orbit-drag click would pay for a hit-test against handles that aren't even
        -- visible yet. Matches the removed mesh_debug.lua bone gizmo's own onTouchDown gating.
        if key == 0 and bIs3d and tInfoPhysics.iIndexSelected ~= 0 then
            local tSelected = tInfoPhysics[tInfoPhysics.iIndexSelected]
            local kind, letter, hx, hy, hz = hitTestPhysicsHandles3d(tSelected, x, y)
            if kind then
                if kind == 'corner' and keyControlPressed then
                    togglePhysicsPointSelection(tSelected,letter)
                    bEnableMoveWorld = false
                    return
                elseif kind == 'pointAxis' then
                    local axis = letter.axis == 'x' and {x=1,y=0,z=0}
                        or letter.axis == 'y' and {x=0,y=1,z=0}
                        or {x=0,y=0,z=1}
                    local point = tSelected.type == 'convex_polyhedron'
                        and tSelected.points[letter.point] or tSelected[letter.point]
                    local origin = {x=point.x,y=point.y,z=point.z or 0}
                    local startParameter = rayAxisParameter(x,y,origin,axis)
                    if startParameter then
                        tSelected.dragAxisOrigin = origin
                        tSelected.dragAxis = axis
                        tSelected.dragAxisStartParameter = startParameter
                    else
                        kind = nil
                    end
                end
                if kind then
                    local okRay, ox, oy, oz = dpCall(mbm.getPickRay, x, y)
                    local nx, ny, nz = hx, hy, hz
                    if okRay then
                        nx, ny, nz = hx - ox, hy - oy, hz - oz
                        local len = math.sqrt(nx*nx + ny*ny + nz*nz)
                        if len > 0.0001 then nx, ny, nz = nx/len, ny/len, nz/len end
                    end
                    tSelected.draggingHandle  = kind
                    tSelected.draggingCorner  = letter
                    tSelected.dragPlaneNormal = {x=nx, y=ny, z=nz}
                    tSelected.dragPlanePoint  = {x=hx, y=hy, z=hz}
                    bEnableMoveWorld = false
                    return -- don't also run the ordinary selection logic below for this click
                end
            end
        end

        tInfoPhysics:setTouchDown(x,y)
        local i_circle     =  tInfoPhysics:isOverCircle(x,y)
        local index_isOver =  tInfoPhysics:indexIsOver(x,y)
        if index_isOver == 0 and i_circle == 0 then
            tInfoPhysics:unSelectFrame()
        end
        if index_isOver ~= 0 then
            tInfoPhysics:setSelected(index_isOver)
        end
        local index_sel    =  tInfoPhysics:getIndexSelectedFrame()
        if index_sel == 0 then
            if index_isOver ~= 0 then
                bEnableMoveWorld = false
            else
                tInfoPhysics:unSelectFrame()
                bEnableMoveWorld = true
            end
        else
            local index_isOver =  tInfoPhysics:indexIsOver(x,y)
            if index_isOver ~= 0 or i_circle ~= 0 then
                bEnableMoveWorld = false
            else
                bEnableMoveWorld = true
            end
            if i_circle ~= 0 then
                tInfoPhysics:setSelectedCircle(i_circle)
            end
        end

    end
end

function onTouchMove(key,x,y)
    local IsAnyWindowHovered = tImGui.IsAnyWindowHovered()
    if physicsEditorMouseCaptured() then return end
    if tRigPhysicsBonePickPressed then
        lastMouse3d.x,lastMouse3d.y=x,y
        return
    end

    if tRigPhysicsOffsetDrag then
        local drag=tRigPhysicsOffsetDrag
        local parameter
        if drag.geometry.coordinateSystem=='2dw' then
            local worldX,worldY=mbm.to2dw(x,y)
            parameter=worldX*drag.axis.x+worldY*drag.axis.y
        else
            parameter=rayAxisParameter(x,y,drag.geometry.worldCenter,drag.axis)
        end
        if parameter then
            local distance=parameter-drag.startParameter
            if math.abs(distance)>1e-6 then
                local axis=drag.axis
                drag.moved=tRigPhysicsEditor.updateOffsetFromViewport(tRigPhysicsAuthoring,
                    tRigPhysicsTargetCatalog or {bones={},parts={},sockets={}},drag.baseOffset,
                    {x=axis.x*distance,y=axis.y*distance,z=axis.z*distance},drag.transform)
                    or drag.moved
            end
        end
        return
    end

    if bIs3d then
        ensureCam3dState()
        if cameraMousePan and cameraMousePan.active and not IsAnyWindowHovered then
            if tRigSimulationPointer.active and
                (math.abs(x - cameraMousePan.x) > 2 or math.abs(y - cameraMousePan.y) > 2) then
                tRigSimulationPointer.moved = true
            end
            local px, py, pz = cam3dGetPosition(tCam3d)
            local vx, vy, vz = tCam3d.fx - px, tCam3d.fy - py, tCam3d.fz - pz
            local viewLength = math.sqrt(vx * vx + vy * vy + vz * vz)
            if viewLength > 1e-6 then vx, vy, vz = vx / viewLength, vy / viewLength, vz / viewLength end
            local rx, rz = vz, -vx
            local rightLength = math.sqrt(rx * rx + rz * rz)
            if rightLength > 1e-6 then rx, rz = rx / rightLength, rz / rightLength end
            local panScale = tCam3d.distance * 0.001
            tCam3d.fx = tCam3d.fx + rx * (cameraMousePan.x - x) * panScale
            tCam3d.fy = tCam3d.fy + (y - cameraMousePan.y) * panScale
            tCam3d.fz = tCam3d.fz + rz * (cameraMousePan.x - x) * panScale
            cameraMousePan.x, cameraMousePan.y = x, y
            applyCam3d(tCam3d)
            return
        end
        if ensurePhysicsEditorState().activeWorktree == 'box2d_simulation' and
            tMouseJoint and isClickedMouseLeft then
            local worldX,worldY = box2dSimulationScreenToWorld(x,y)
            if worldX and worldY then setTarget(worldX,worldY) end
            lastMouse3d.x,lastMouse3d.y = x,y
            return
        end
        if physicsEditorRigSimulationActive() and
            tRigSimulationPointer.draggingMesh and isClickedMouseLeft then
            moveRigSimulationMeshPointer(x,y)
            lastMouse3d.x,lastMouse3d.y = x,y
            return
        end
        if physicsEditorRigSimulationActive() and
            tRigSimulationPointer.dragging and tMouseJoint and isClickedMouseLeft then
            local worldX,worldY = rigSimulationPlaneHit(x,y)
            if worldX and worldY then setTarget(worldX,worldY) end
            lastMouse3d.x,lastMouse3d.y = x,y
            return
        end
        if ensurePhysicsEditorState().activeWorktree == 'render_bounds' then
            if isClickedMouseLeft then
                local dx = x - lastMouse3d.x
                local dy = y - lastMouse3d.y
                tCam3d.azimuth = tCam3d.azimuth + dx * 0.005
                tCam3d.elevation = tCam3d.elevation + dy * 0.005
                local limit = math.pi * 0.49
                tCam3d.elevation = math.max(-limit,math.min(limit,tCam3d.elevation))
                applyCam3d(tCam3d)
            end
            lastMouse3d.x, lastMouse3d.y = x, y
            return
        end
        local tSelected = (tInfoPhysics and tInfoPhysics.iIndexSelected ~= 0)
            and tInfoPhysics[tInfoPhysics.iIndexSelected] or nil

        if tSelected and tSelected.draggingHandle and not IsAnyWindowHovered then
            if tSelected.draggingHandle == 'pointAxis' then
                local parameter = rayAxisParameter(x,y,tSelected.dragAxisOrigin,tSelected.dragAxis)
                if parameter then
                    local distance = parameter - tSelected.dragAxisStartParameter
                    local letter = tSelected.draggingCorner
                    local point = tSelected.type == 'convex_polyhedron'
                        and tSelected.points[letter.point] or tSelected[letter.point]
                    point.x = tSelected.dragAxisOrigin.x + tSelected.dragAxis.x * distance
                    point.y = tSelected.dragAxisOrigin.y + tSelected.dragAxis.y * distance
                    point.z = tSelected.dragAxisOrigin.z + tSelected.dragAxis.z * distance
                    setupPhysics3d(tSelected)
                end
                lastMouse3d.x = x
                lastMouse3d.y = y
                return
            end
            local wx, wy, wz = rayPlaneHit(x, y, tSelected.dragPlanePoint, tSelected.dragPlaneNormal)
            if wx then
                if tSelected.draggingHandle == 'move' then
                    local dxm = wx - tSelected.dragPlanePoint.x
                    local dym = wy - tSelected.dragPlanePoint.y
                    local dzm = wz - tSelected.dragPlanePoint.z
                    if tSelected.type == 'convex_polyhedron_8' or tSelected.type == 'complex' then
                        for _,l in ipairs(BOX_LETTERS) do
                            local p = tSelected[l]
                            p.x, p.y, p.z = p.x + dxm, p.y + dym, p.z + dzm
                        end
                    elseif tSelected.type == 'convex_polyhedron' then
                        for _,p in ipairs(tSelected.points or {}) do
                            p.x, p.y, p.z = p.x + dxm, p.y + dym, (p.z or 0) + dzm
                        end
                    elseif tSelected.type == 'sphere' or tSelected.type == 'cube' then
                        tSelected.x = tSelected.x + dxm
                        tSelected.y = tSelected.y + dym
                        tSelected.z = tSelected.z + dzm
                    end
                    -- The new hit point is guaranteed to lie on the same fixed drag plane (it was
                    -- computed as that plane's own intersection with the current ray), so reusing
                    -- it as next frame's delta origin does NOT move the plane itself -- only the
                    -- bookkeeping point used to measure the next incremental delta.
                    tSelected.dragPlanePoint = {x=wx, y=wy, z=wz}
                elseif tSelected.draggingHandle == 'corner' and tSelected.draggingCorner then
                    local p = tSelected[tSelected.draggingCorner]
                    if tSelected.type == 'convex_polyhedron' then
                        p = tSelected.points[tSelected.draggingCorner]
                    end
                    p.x, p.y, p.z = wx, wy, wz
                elseif tSelected.draggingHandle == 'resize' then
                    local dxr, dyr, dzr = wx - tSelected.x, wy - tSelected.y, wz - tSelected.z
                    tSelected.ray = math.sqrt(dxr*dxr + dyr*dyr + dzr*dzr)
                elseif tSelected.draggingHandle == 'resizeAxis' and tSelected.draggingCorner then
                    -- draggingCorner doubles as the axis letter here ('x'/'y'/'z') -- same field
                    -- 'corner' drag uses for a box-hull's corner letter, just reused generically.
                    -- Symmetric about center (confirmed convention): only the dragged axis' own
                    -- coordinate matters, same distance-from-center idea as Sphere's resize.
                    local axis = tSelected.draggingCorner
                    local newHalf
                    if axis == 'x' then newHalf = math.abs(wx - tSelected.x)
                    elseif axis == 'y' then newHalf = math.abs(wy - tSelected.y)
                    else newHalf = math.abs(wz - tSelected.z) end
                    newHalf = math.max(newHalf, 0.5)
                    if axis == 'x' then tSelected.width = newHalf * 2
                    elseif axis == 'y' then tSelected.height = newHalf * 2
                    else tSelected.depth = newHalf * 2 end
                end
                setupPhysics3d(tSelected)
            end
            lastMouse3d.x = x
            lastMouse3d.y = y
            return
        end

        if isClickedMouseLeft and not IsAnyWindowHovered then
            local dx = x - lastMouse3d.x
            local dy = y - lastMouse3d.y
            tCam3d.azimuth   = tCam3d.azimuth + dx * 0.005
            tCam3d.elevation = tCam3d.elevation + dy * 0.005
            local limit = math.pi * 0.49
            if tCam3d.elevation >  limit then tCam3d.elevation =  limit end
            if tCam3d.elevation < -limit then tCam3d.elevation = -limit end
            applyCam3d(tCam3d)
        elseif not IsAnyWindowHovered and tInfoPhysics then
            local index_isOver =  tInfoPhysics:indexIsOver(x,y)
            tInfoPhysics:setHighLight(index_isOver,x,y)
        end
        lastMouse3d.x = x
        lastMouse3d.y = y
        return
    end

    if tRigPhysicsViewportEdit and isClickedMouseLeft then
        applyRigPhysicsViewportEdit(x,y)
        return
    end

    if ensurePhysicsEditorState().activeWorktree == 'box2d_simulation' then
        if tMouseJoint and isClickedMouseLeft then
            local worldX,worldY = box2dSimulationScreenToWorld(x,y)
            if worldX and worldY then setTarget(worldX,worldY) end
        elseif bEnableMoveWorld and isClickedMouseLeft then
            local px = (camera2d.mx - x) * camera2d.sx
            local py = (camera2d.my - y) * camera2d.sy
            camera2d.mx = x
            camera2d.my = y
            camera2d:setPos(camera2d.x + px,camera2d.y - py)
        end
        return
    end

    if physicsEditorRigSimulationActive() and not bIs3d then
        if tRigSimulationPointer.active and key == 1 then
            if math.abs(x - tRigSimulationPointer.x) > 2 or
                math.abs(y - tRigSimulationPointer.y) > 2 then
                tRigSimulationPointer.moved = true
            end
            return
        end
        if tRigSimulationPointer.draggingMesh and isClickedMouseLeft then
            moveRigSimulationMeshPointer(x,y)
            return
        end
        if tRigSimulationPointer.dragging and tMouseJoint and isClickedMouseLeft then
            local worldX,worldY = rigSimulationPlaneHit(x,y)
            if worldX and worldY then setTarget(worldX,worldY) end
            return
        end
    end

    if bEnableMoveWorld and isClickedMouseLeft and not bMovingAnyPoint and not IsAnyWindowHovered then
        local px = (camera2d.mx - x) * camera2d.sx
        local py = (camera2d.my - y) * camera2d.sy
        camera2d.mx = x
        camera2d.my = y
        camera2d:setPos(camera2d.x + px,camera2d.y - py)
    end

    if ensurePhysicsEditorState().activeWorktree == 'render_bounds' then
        if tRenderBoundsDragging then moveRenderBoundsHandle(tRenderBoundsDragging,x,y) end
        return
    end

    if not IsAnyWindowHovered and tInfoPhysics then
        if isClickedMouseLeft then
            local index_sel    =  tInfoPhysics:getIndexSelectedFrame()
            if index_sel ~= 0 then
                local index_circle = tInfoPhysics:getSelectedCircle()
                if index_circle ~= 0 then
                    tInfoPhysics:editByCircleSelected(x,y)
                else
                    tInfoPhysics:moveFrameSelected(x,y)
                end
            end

            if tMouseJoint then
                x , y = mbm.to2dw(x,y)
                setTarget(x,y)-- update the target
            end
        else
            local index_isOver =  tInfoPhysics:indexIsOver(x,y)
            tInfoPhysics:setHighLight(index_isOver,x,y)
        end
    end
end

function onTouchUp(key,x,y)
    if key==0 and tRigPhysicsOffsetDrag then
        local drag=tRigPhysicsOffsetDrag
        tRigPhysicsEditor.finishOffsetViewportEdit(tRigPhysicsAuthoring,{
            commitLive=commitArticulatedRigPhysicsLiveEdit},drag.moved)
        tRigPhysicsOffsetDrag=nil
        isClickedMouseLeft=false
        bEnableMoveWorld=true
        return
    end
    if key == 0 and ensurePhysicsEditorState().activeWorktree ==
        'rig_physics_skeletal_mesh' then
        tRigPhysicsBonePickPressed=false
        isClickedMouseLeft=false
        bEnableMoveWorld=true
        return
    end
    if key == 1 and (bIs3d or physicsEditorRigSimulationActive()) then
        if not cameraMousePan then return end
        local addPrimitive = tRigSimulationPointer.active and
            not tRigSimulationPointer.moved and tRigSimulation ~= nil and
            physicsEditorRigSimulationActive() and
            not tImGui.IsAnyWindowHovered()
        cameraMousePan.active = false
        cameraMousePan.x, cameraMousePan.y = x, y
        tRigSimulationPointer.active = false
        if addPrimitive then
            local worldX,worldY = rigSimulationPlaneHit(x,y)
            if worldX and worldY then
                addRigSimulationPrimitive(getRigSimulationSelectedKind(),worldX,worldY)
            end
        end
        return
    end
    if key == 0 and tRigPhysicsViewportEdit then
        finishRigPhysicsViewportEdit()
        isClickedMouseLeft=false
        return
    end
    if ensurePhysicsEditorState().activeWorktree == 'box2d_simulation' then
        isClickedMouseLeft = false
        bEnableMoveWorld = true
        if tMouseJoint and tPhysicSimulate then
            tPhysicSimulate:destroyJoint(tMeshJoint)
            tMouseJoint = nil
            tMeshJoint = nil
        end
        camera2d.mx, camera2d.my = x, y
        return
    end
    if key == 0 and physicsEditorRigSimulationActive() and
        tRigSimulationPointer.draggingMesh then
        isClickedMouseLeft = false
        bEnableMoveWorld = true
        tRigSimulationPointer.draggingMesh = false
        return
    end
    if key == 0 and physicsEditorRigSimulationActive() and
        tRigSimulationPointer.dragging then
        isClickedMouseLeft = false
        bEnableMoveWorld = true
        if tMouseJoint and tPhysicSimulate then
            tPhysicSimulate:destroyJoint(tMeshJoint)
            tMouseJoint = nil
            tMeshJoint = nil
        end
        tRigSimulationPointer.dragging = false
        return
    end
    isClickedMouseLeft = false
    if key == 0 and tRenderBoundsDragging then
        tRenderBoundsDragging = nil
        bEnableMoveWorld = true
        camera2d.mx, camera2d.my = x, y
        return
    end
    bMovingAnyPoint = false
    bEnableMoveWorld = true
    if tInfoPhysics then
        if bIs3d and tInfoPhysics.iIndexSelected ~= 0 then
            -- Nothing to "commit" here -- onTouchMove's live setupPhysics3d rebuild already wrote
            -- every change (position/corner/radius) as it happened. Just clear the drag state.
            local tSelected = tInfoPhysics[tInfoPhysics.iIndexSelected]
            tSelected.draggingHandle  = nil
            tSelected.draggingCorner  = nil
            tSelected.dragPlaneNormal = nil
            tSelected.dragPlanePoint  = nil
            tSelected.dragAxisOrigin  = nil
            tSelected.dragAxis        = nil
            tSelected.dragAxisStartParameter = nil
        end
        tInfoPhysics:finishMovingFrame(x,y)
        tInfoPhysics:unSelectCircles()
        if not bIs3d then
            tInfoPhysics:setScale(scale,scale,scale)
        end
    end
    camera2d.mx = x
    camera2d.my = y

    if tMouseJoint then
        tPhysicSimulate:destroyJoint(tMeshJoint) --no long are holding the object, destroy it
        tMouseJoint = nil --mark as nil
    end
end


function onTouchZoom(zoom)
    if tMesh and not physicsEditorMouseCaptured() then
        if bIs3d then
            ensureCam3dState()
            tCam3d.distance = tCam3d.distance - (zoom * 20)
            tCam3d.distance = math.max(tCam3d.distance, 10)
            tCam3d.distance = math.min(tCam3d.distance, 20000)
            applyCam3d(tCam3d)
        else
            scale = tMesh.sx
            scale = scale + (zoom * 0.1)
            scale = math.max(scale,0.1)
            scale = math.min(scale,100)
            tMesh:setScale(scale,scale,scale)
            if tInfoPhysics then
                tInfoPhysics:setScale(scale,scale,scale)
            end
            if physicsEditorRigSimulationActive() and tRigSimulation then
                if tRigPhysicsRuntime and tRigPhysicsRuntime.invalidate then
                    tRigPhysicsRuntime:invalidate()
                end
                if not attachRigSimulationNative() then
                    tUtil.showMessageWarn(tLang.L('rig_simulation_world_failed'))
                end
            end
            if ensurePhysicsEditorState().activeWorktree == 'render_bounds' and tRenderBoundsVisual then
                tRenderBoundsVisual:setScale(scale,scale,scale)
                updateRenderBoundsVisual()
            end
        end
    end
end

function addPhysics(tInfoPhysicsInner)
    tInfoPhysicsInner.selectable = true
    table.insert(tInfoPhysics,tInfoPhysicsInner)
    updatePhysics(tInfoPhysicsInner)
    physicsEditorRefreshCapabilities()
end

function addConvexPolyhedronPoint(tPhysic)
    local points = tPhysic.points or {}
    tPhysic.points = points
    if #points >= 100 then
        return false
    end

    local minX,maxX,minY,maxY,minZ,maxZ = math.huge,-math.huge,math.huge,-math.huge,math.huge,-math.huge
    for _, p in ipairs(points) do
        local x, y, z = p.x or 0, p.y or 0, p.z or 0
        minX,maxX = math.min(minX,x), math.max(maxX,x)
        minY,maxY = math.min(minY,y), math.max(maxY,y)
        minZ,maxZ = math.min(minZ,z), math.max(maxZ,z)
    end
    if minX == math.huge then
        minX,maxX,minY,maxY,minZ,maxZ = -50,50,-50,50,-50,50
    end

    local centerX,centerY,centerZ = (minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5
    local radiusX = math.max((maxX - minX) * 0.5, 1)
    local radiusY = math.max((maxY - minY) * 0.5, 1)
    local radiusZ = math.max((maxZ - minZ) * 0.5, 1)
    local index = #points + 1
    local angle = index * 2.399963229728653
    local depthAngle = angle * 0.73
    points[index] = {
        x = centerX + math.cos(angle) * radiusX * 1.25,
        y = centerY + math.sin(angle) * radiusY * 1.25,
        z = centerZ + math.sin(depthAngle) * radiusZ * 1.25,
    }
    return true
end

-- Returns the mesh's tight vertex AABB in the same local coordinate space used by physics data.
-- Read the raw frame-1 vertices through meshDebug: the renderizable's getAABB() can be derived
-- from the physics already assigned to the mesh and would therefore circularly reproduce the
-- current collider instead of measuring the visual geometry.
function getPhysicsMeshBounds()
    if not tMesh or not sLastEditorFileName or sLastEditorFileName == '' then return nil end
    local meshD = meshDebug:new()
    if not meshD:load(sLastEditorFileName) then return nil end

    local minX, maxX, minY, maxY, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
    local totalVertices = 0
    local totalSubsets = meshD:getTotalSubset(1) or 0
    for subset = 1, totalSubsets do
        local totalSubsetVertices = meshD:getTotalVertex(1, subset) or 0
        for vertex = 1, totalSubsetVertices do
            local point = meshD:getVertex(1, subset, vertex)
            if point then
                local x, y, z = point.x or 0, point.y or 0, point.z or 0
                minX, maxX = math.min(minX, x), math.max(maxX, x)
                minY, maxY = math.min(minY, y), math.max(maxY, y)
                minZ, maxZ = math.min(minZ, z), math.max(maxZ, z)
                totalVertices = totalVertices + 1
            end
        end
    end
    if totalVertices == 0 then return nil end

    local width, height, depth = maxX - minX, maxY - minY, maxZ - minZ
    local centerX, centerY, centerZ = (minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5
    if not bIs3d then
        minZ, maxZ, centerZ, depth = 0, 0, 0, 0
    end
    return {
        minX = minX, maxX = maxX, minY = minY, maxY = maxY, minZ = minZ, maxZ = maxZ,
        centerX = centerX, centerY = centerY, centerZ = centerZ,
        width = width, height = height, depth = depth,
    }
end

function remapPhysicsPointsToBounds(points, bounds)
    if type(points) ~= 'table' or #points == 0 then return false end
    local minX, maxX, minY, maxY, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
    for _, point in ipairs(points) do
        local x, y, z = point.x or 0, point.y or 0, point.z or 0
        minX, maxX = math.min(minX, x), math.max(maxX, x)
        minY, maxY = math.min(minY, y), math.max(maxY, y)
        minZ, maxZ = math.min(minZ, z), math.max(maxZ, z)
    end
    if minX == math.huge then return false end

    local function remap(value, sourceMin, sourceMax, targetMin, targetMax)
        local sourceSize = sourceMax - sourceMin
        if math.abs(sourceSize) < 1e-6 then return (targetMin + targetMax) * 0.5 end
        return targetMin + (value - sourceMin) / sourceSize * (targetMax - targetMin)
    end

    for _, point in ipairs(points) do
        point.x = remap(point.x or 0, minX, maxX, bounds.minX, bounds.maxX)
        point.y = remap(point.y or 0, minY, maxY, bounds.minY, bounds.maxY)
        point.z = remap(point.z or 0, minZ, maxZ, bounds.minZ, bounds.maxZ)
    end
    return true
end

function centerPhysicsOnMesh(tPhysic)
    local bounds = getPhysicsMeshBounds()
    if not bounds or not tPhysic then return false end

    if tPhysic.type == 'cube' then
        tPhysic.x, tPhysic.y, tPhysic.z = bounds.centerX, bounds.centerY, bounds.centerZ
        tPhysic.width, tPhysic.height = bounds.width, bounds.height
        if bIs3d then tPhysic.depth = bounds.depth end
        return true
    end

    if tPhysic.type == 'sphere' then
        tPhysic.x, tPhysic.y, tPhysic.z = bounds.centerX, bounds.centerY, bounds.centerZ
        local halfWidth, halfHeight, halfDepth = bounds.width * 0.5, bounds.height * 0.5, bounds.depth * 0.5
        tPhysic.ray = math.sqrt(halfWidth * halfWidth + halfHeight * halfHeight + halfDepth * halfDepth)
        return true
    end

    if tPhysic.type == 'convex_polyhedron_8' or tPhysic.type == 'complex' then
        if bIs3d then
            local corners = boxCorners(bounds.width * 0.5, bounds.height * 0.5, bounds.depth * 0.5)
            for index, letter in ipairs(BOX_LETTERS) do
                local corner = corners[index]
                tPhysic[letter] = {
                    x = bounds.centerX + corner.x,
                    y = bounds.centerY + corner.y,
                    z = bounds.centerZ + corner.z,
                }
            end
        else
            local corners = {
                {x=bounds.minX, y=bounds.minY}, {x=bounds.minX, y=bounds.maxY},
                {x=bounds.maxX, y=bounds.maxY}, {x=bounds.maxX, y=bounds.minY},
            }
            for index, letter in ipairs({'a','b','c','d'}) do
                tPhysic[letter] = {x=corners[index].x, y=corners[index].y}
            end
            for _, pair in ipairs({{'e','a'}, {'f','b'}, {'g','c'}, {'h','d'}}) do
                tPhysic[pair[1]] = {x=tPhysic[pair[2]].x, y=tPhysic[pair[2]].y}
            end
        end
        return true
    end

    if tPhysic.type == 'triangle' then
        return remapPhysicsPointsToBounds({tPhysic.a, tPhysic.b, tPhysic.c}, bounds)
    end

    if tPhysic.type == 'convex_polyhedron' then
        return remapPhysicsPointsToBounds(tPhysic.points, bounds)
    end

    return false
end

-- Builds and adds a new physics shape for the given primitive-picker index. Extracted out of the
-- "Add" button's click handler so it can be called either directly (no 2D/3D-promotion conflict)
-- or after the confirm gate clears the incompatible group (see showEditPhysics).
function createPhysicsPrimitive(indexPrimitive)
    local width,height,depth = tMesh:getSize()
    if depth == nil then
        depth = 1
    end
    -- Defaults to the mesh's true AABB center (obj:getAABBCenter(), MBM_VERSION 6.9.0) instead of
    -- the hardcoded local origin -- for a mesh pivoted at its floor/base (e.g. a building), the
    -- origin is an awkward starting point for a new hitbox; this lands new shapes at the mesh's
    -- actual visual middle instead. Naturally still (0,0,0) for a mesh with no physics shapes yet
    -- (nothing to compute a center from) or one that's genuinely centered on its own pivot already.
    local cx, cy, cz = tMesh:getAABBCenter(true)
    local tInfoPhysicsInner = {x = cx or 0, y = cy or 0, z = cz or 0}
    if indexPrimitive == 1 then --rectangle in 2D, cube in 3D
        tInfoPhysicsInner.type = 'cube'
        tInfoPhysicsInner.width  = width
        tInfoPhysicsInner.height = height
        if bIs3d then
            tInfoPhysicsInner.depth = depth
        end
    elseif indexPrimitive == 2 then --Triangle/Rectangle
        local half_width = width / 2
        local half_height = height / 2
        local step_div = width / (tPhysicsOptions.iPrimitivesRectangle / 2.0);
        local step = -half_width
        for i=1, tPhysicsOptions.iPrimitivesRectangle / 2 do
            local tInfoPhysicsTriangle = {x=0,y=0,z=0,type = 'triangle'}
            tInfoPhysicsTriangle.a = {x = step,            y = -half_height}
            tInfoPhysicsTriangle.b = {x = step,            y =  half_height}
            tInfoPhysicsTriangle.c = {x = step + step_div, y = -half_height}
            addPhysics(tInfoPhysicsTriangle)
            step = step + step_div
            local tOld = tInfoPhysicsTriangle
            tInfoPhysicsTriangle = {x=0,y=0,z=0,type = 'triangle'}

            tInfoPhysicsTriangle.a = {x = tOld.c.x, y = tOld.c.y}
            tInfoPhysicsTriangle.b = {x = tOld.b.x, y = tOld.b.y}
            tInfoPhysicsTriangle.c = {x = step,     y = half_height}
            addPhysics(tInfoPhysicsTriangle)
        end
        tInfoPhysicsInner = nil

    elseif indexPrimitive == 3 then --circle in 2D, sphere in 3D
        tInfoPhysicsInner.type = 'sphere'
        tInfoPhysicsInner.ray  = width * 0.5
    elseif indexPrimitive == 4 then --Triangle/Circle
        local index      = 1
        local degree     = math.rad(360) / tPhysicsOptions.iPrimitivesCircle;
        local ray_width  = width * 0.5;
        local ray_height = height * 0.5;
        local pVertex = {[1]=math.sin(0) * ray_width,[2]=math.cos(0) * ray_height}
        for i=1, tPhysicsOptions.iPrimitivesCircle do
            table.insert(pVertex,math.sin(degree * i) * ray_width)
            table.insert(pVertex,math.cos(degree * i) * ray_height)
        end

        local index = 3
        for i=1, tPhysicsOptions.iPrimitivesCircle do
            local tInfoPhysicsTriangle = {x=0,y=0,z=0,type = 'triangle'}

            tInfoPhysicsTriangle.a = {x = 0, y = 0}
            tInfoPhysicsTriangle.b = {x = pVertex[index-2], y = pVertex[index-1]}
            tInfoPhysicsTriangle.c = {x = pVertex[index+0], y = pVertex[index+1]}
            index = index + 2
            addPhysics(tInfoPhysicsTriangle)
        end

        tInfoPhysicsInner = nil
    elseif indexPrimitive == 5 then --triangle
        tInfoPhysicsInner.type = 'triangle'
        tInfoPhysicsInner.a = {x = width * -0.25, y = height * -0.25}
        tInfoPhysicsInner.b = {x = 0, y = height * 0.25}
        tInfoPhysicsInner.c = {x = width * 0.25, y = height * -0.25}
    elseif indexPrimitive == 6 then --complex (single 8-point box)
        local corners = boxCorners(width * 0.5, height * 0.5, depth * 0.5)
        tInfoPhysicsInner.type = 'convex_polyhedron_8'
        for i,l in ipairs(BOX_LETTERS) do
            tInfoPhysicsInner[l] = {x=corners[i].x, y=corners[i].y, z=corners[i].z}
        end
    elseif indexPrimitive == 7 then --variable-vertex convex polyhedron
        local corners = boxCorners(width * 0.5, height * 0.5, depth * 0.5)
        tInfoPhysicsInner.type = 'convex_polyhedron'
        tInfoPhysicsInner.points = {}
        local pointCount = math.max(4, math.min(100, tPhysicsOptions.iConvexPolyhedronPoints or 8))
        if pointCount == 4 then
            tInfoPhysicsInner.points = {
                {x=-width * 0.5, y=-height * 0.5, z=-depth * 0.5},
                {x= width * 0.5, y=-height * 0.5, z=-depth * 0.5},
                {x=0,            y= height * 0.5, z=-depth * 0.5},
                {x=0,            y=0,             z= depth * 0.5},
            }
        else
            for i = 1, math.min(pointCount, 8) do
                local p = corners[i]
                tInfoPhysicsInner.points[i] = {x=p.x, y=p.y, z=p.z}
            end
        end
        for i = 9, pointCount do
            local t = (i - 8) / (pointCount - 8)
            local angle = t * math.pi * 2.0 * 3.0
            local radius = 0.5 + 0.5 * t
            tInfoPhysicsInner.points[i] = {
                x = math.cos(angle) * width * 0.5 * radius,
                y = math.sin(angle) * height * 0.5 * radius,
                z = math.cos(angle * 0.7) * depth * 0.5 * radius,
            }
        end
    end
    if tInfoPhysicsInner then
        addPhysics(tInfoPhysicsInner)
    end
end

function onLoop(delta)
    main_menu_physic_editor()
    updateAlphaPatternPosition()

    if tRigPhysicsRuntime and tRigSimulation then
        local ok,updated,errorMessage = dpCall(function()
            return tRigPhysicsRuntime:update()
        end)
        local runtimeError = not ok and updated or
            (updated == false and errorMessage ~= 'unchanged' and errorMessage or nil)
        if runtimeError then
            tRigSimulation.lastError = tostring(runtimeError)
            if not tRigSimulation.errorShown then
                tRigSimulation.errorShown = true
                tUtil.showMessageWarn(string.format(tLang.L('rig_simulation_update_failed_fmt'),
                    tostring(runtimeError)))
            end
        end
    end
    if tRigSimulation then
        syncRigSimulationPrimitives()
    end
    
    if tGlobalFont then
        updateText(tGlobalFont.tText,false)
    end

    tUtil.showOverlayMessage()

    if bIs3d and tMesh then
        ensureCam3dState()
        updateCam3dKeyboard(delta)
        applyCam3d(tCam3d)
        showCamera3dWindow()
    end

    if tMesh and tInfoPhysics then
        local strSelected = ''
        for i=1, #tInfoPhysics do
            if tInfoPhysics[i].bSelected then
                strSelected = 'Selected: ' .. tostring(i)
            end
        end

        if bIs3d then
            -- "Scale" is a 2D-only concept here (tMesh.sx, driven by onTouchZoom's 2D scale
            -- path) -- in 3D the equivalent zoom feedback is how far camera3d orbits from the
            -- object (tCam3d.distance IS that radius already, see cam3dGetPos/onTouchZoom's
            -- 3D branch), so show that instead of a meaningless 2D scale value.
            tUtil.showStatusMessage('Info',string.format('Distance: %2.2f\nPhysics %d\n%s',tCam3d.distance,#tInfoPhysics,strSelected))
        else
            tUtil.showStatusMessage('Info',string.format('Scale: %2.2f\nPhysics %d\n%s',tMesh.sx,#tInfoPhysics,strSelected))
        end
    end

    if tMesh and tAABBCenterMarker then
        local cx, cy, cz = tMesh:getAABBCenter(true)
        tAABBCenterMarker:setPos(cx, cy, bIs3d and cz or -100)
    end

    if bShowEditPhysics then
        showEditPhysics()
    end

    if tRigSimulation then
        local status = string.format(tLang.L('rig_simulation_status_fmt'),
            tRigSimulation.clipName or tLang.L('rig_simulation_static'),tRigSimulation.mapping)
        if tRigSimulation.lastError then status = status .. '\n' .. tostring(tRigSimulation.lastError) end
        tUtil.showStatusMessage('Rig Physics',status)
    end
    if tBox2dSimulation then
        tUtil.showStatusMessage('Box2D Simulation',
            string.format(tLang.L('box2d_simulation_status_fmt'),#tSimulate))
    end
end
