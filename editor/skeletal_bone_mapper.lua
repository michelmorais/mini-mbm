--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation the   |
| rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit |
| persons to whom the Software is furnished to do so, subject to the following conditions:                               |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Visual source-to-target skeletal bone mapping for the Skeletal Animation Editor.
]]--

local M={}
local skeletalVisual=require 'skeletal_animation_visual'
local SPHERE_VERTICES=skeletalVisual.unitSphereVertices(6,8)

local function validReport(report)
    return type(report)=='table' and report.canonical==true and report.valid==true and
        type(report.bones)=='table' and #report.bones>0
end

local function makeBonePaths(report)
    if not validReport(report) then return nil,'invalid_skeleton' end
    local paths, siblingCounts={},{}
    for index,bone in ipairs(report.bones) do
        if type(bone)~='table' or type(bone.name)~='string' or bone.name=='' then
            return nil,'invalid_skeleton'
        end
        local parentIndex=tonumber(bone.parentIndex) or 0
        if parentIndex<0 or parentIndex%1~=0 or parentIndex>=index then
            return nil,'invalid_skeleton'
        end
        local key=tostring(parentIndex)..'\0'..bone.name
        siblingCounts[key]=(siblingCounts[key] or 0)+1
        local segment=bone.name..'['..siblingCounts[key]..']'
        local parentPath=parentIndex>0 and paths[parentIndex] or nil
        paths[index]=parentPath and (parentPath..'/'..segment) or segment
    end
    return paths,nil
end

local function sameList(a,b)
    if a==nil and b==nil then return true end
    if type(a)~='table' or type(b)~='table' or #a~=#b then return false end
    for index,value in ipairs(a) do if value~=b[index] then return false end end
    return true
end

local function reportBounds(report)
    if not validReport(report) then return nil end
    local bounds
    local function include(x,y,z)
        if not bounds then bounds={minX=x,maxX=x,minY=y,maxY=y,minZ=z,maxZ=z}; return end
        bounds.minX=math.min(bounds.minX,x); bounds.maxX=math.max(bounds.maxX,x)
        bounds.minY=math.min(bounds.minY,y); bounds.maxY=math.max(bounds.maxY,y)
        bounds.minZ=math.min(bounds.minZ,z); bounds.maxZ=math.max(bounds.maxZ,z)
    end
    for _,bone in ipairs(report.bones) do
        local matrix=bone.globalBindMatrix or {}
        include(matrix[13] or 0,matrix[14] or 0,matrix[15] or 0)
    end
    return bounds
end

local function cleanBounds(bounds,report)
    if type(bounds)=='table' and type(bounds.minX)=='number' and type(bounds.maxX)=='number' and
            type(bounds.minY)=='number' and type(bounds.maxY)=='number' and
            type(bounds.minZ)=='number' and type(bounds.maxZ)=='number' then return bounds end
    return reportBounds(report)
end

local function pointFor(bone,offset)
    local matrix=bone.globalBindMatrix or {}
    return {x=(matrix[13] or 0)+(offset.x or 0),
        y=(matrix[14] or 0)+(offset.y or 0),z=(matrix[15] or 0)+(offset.z or 0)}
end

local function destroyObject(object)
    if not object then return end
    pcall(function() object:destroy() end)
end

local function destroyVisuals(state)
    for _,side in pairs(state.visuals or {}) do
        for _,node in pairs(side.nodes or {}) do
            destroyObject(node.marker)
            destroyObject(node.segment)
        end
    end
    state.visuals={}
    state.visualBounds=nil
end

local function normalizeSkeletonBounds(report,bounds)
    local result=cleanBounds(bounds,report)
    if not result then return nil end
    local width=math.max(result.maxX-result.minX,0.001)
    local height=math.max(result.maxY-result.minY,0.001)
    local depth=math.max(result.maxZ-result.minZ,0.001)
    return {minX=result.minX,maxX=result.maxX,minY=result.minY,maxY=result.maxY,
        minZ=result.minZ,maxZ=result.maxZ,width=width,height=height,depth=depth,
        centerX=(result.minX+result.maxX)*0.5,centerY=(result.minY+result.maxY)*0.5,
        centerZ=(result.minZ+result.maxZ)*0.5}
end

local function makeLayout(targetReport,targetBounds,sourceReport,sourceBounds)
    local target=normalizeSkeletonBounds(targetReport,targetBounds)
    if not target then return nil end
    local source=normalizeSkeletonBounds(sourceReport,sourceBounds)
    if not source then
        return {target={x=0,y=0,z=0},source=nil,
            bounds={minX=target.minX,minY=target.minY,minZ=target.minZ,
                maxX=target.maxX,maxY=target.maxY,maxZ=target.maxZ}}
    end
    local margin=math.max(target.height,source.height)*0.25
    local centerDistance=(target.width+source.width)*0.5+margin
    local targetCenter=-centerDistance*0.5
    local sourceCenter=centerDistance*0.5
    local targetOffset={x=targetCenter-target.centerX,y=-target.minY,z=-target.centerZ}
    local sourceOffset={x=sourceCenter-source.centerX,y=-source.minY,z=-source.centerZ}
    return {target=targetOffset,source=sourceOffset,
        bounds={minX=targetCenter-target.width*0.5,minY=0,
            minZ=-math.max(target.depth,source.depth)*0.5,
            maxX=sourceCenter+source.width*0.5,
            maxY=math.max(target.height,source.height),
            maxZ=math.max(target.depth,source.depth)*0.5}}
end

local function baseBones(report,offset)
    local result={}
    if not validReport(report) then return result end
    for index,bone in ipairs(report.bones) do
        result[index]={index=index,name=bone.name,boneId=bone.boneId,
            parentIndex=bone.parentIndex or 0,point=pointFor(bone,offset)}
    end
    return result
end

local function addShapeMarker(point,radius,name,color)
    local marker=shape:new('3d',point.x,point.y,point.z)
    if not marker:create(SPHERE_VERTICES,nil,name) then
        destroyObject(marker)
        return nil
    end
    marker:setScale(radius,radius,radius)
    marker:setColor(color.r,color.g,color.b,color.a)
    marker.alwaysRender=true
    marker.alwaysOnTop=true
    marker.alwaysOnTopPriority=3
    return marker
end

local function addBoneSegment(parent,child,name,color)
    local segment=line:new('3d',parent.x,parent.y,parent.z)
    segment:add({0,0,0,child.x-parent.x,child.y-parent.y,child.z-parent.z})
    segment:setColor(color.r,color.g,color.b,color.a)
    segment.alwaysRender=true
    segment.alwaysOnTop=true
    segment.alwaysOnTopPriority=2
    return segment
end

local function currentCounterpart(state)
    if state.selectedSide=='source' and state.selectedSourceIndex then
        return 'target',state.pairs[state.selectedSourceIndex]
    end
    if state.selectedSide=='target' and state.selectedTargetIndex then
        for sourceIndex,targetIndex in pairs(state.pairs) do
            if targetIndex==state.selectedTargetIndex then return 'source',sourceIndex end
        end
    end
    return nil,nil
end

local function setObjectColor(object,color)
    if object then object:setColor(color.r,color.g,color.b,color.a) end
end

local function updateColors(state)
    local pairedSide,pairedIndex=currentCounterpart(state)
    local mappedTargets={}
    for _,targetIndex in pairs(state.pairs or {}) do mappedTargets[targetIndex]=true end
    for sideName,side in pairs(state.visuals or {}) do
        for boneIndex,node in pairs(side.nodes or {}) do
            local color
            local selected=(state.selectedSide==sideName and
                ((sideName=='source' and state.selectedSourceIndex==boneIndex) or
                 (sideName=='target' and state.selectedTargetIndex==boneIndex)))
            local counterpart=pairedSide==sideName and pairedIndex==boneIndex
            local mapped=sideName=='source' and state.pairs[boneIndex]~=nil or
                sideName=='target' and mappedTargets[boneIndex]==true
            if selected then color={r=1,g=0.84,b=0.12,a=1}
            elseif counterpart then color={r=0.15,g=1,b=0.55,a=1}
            elseif mapped then
                color=sideName=='source' and {r=0.9,g=0.35,b=0.82,a=0.92} or
                    {r=0.2,g=0.65,b=1,a=0.95}
            else
                color=sideName=='source' and {r=0.48,g=0.3,b=0.52,a=0.82} or
                    {r=0.27,g=0.4,b=0.5,a=0.82}
            end
            setObjectColor(node.marker,color)
            setObjectColor(node.segment,color)
        end
    end
end

local function rebuildVisuals(state)
    destroyVisuals(state)
    if not validReport(state.targetReport) then return end
    local layout=makeLayout(state.targetReport,state.targetBounds,
        state.sourceReport,state.sourceBounds)
    if not layout then return end
    state.targetOffset=layout.target
    state.sourceOffset=layout.source or {x=0,y=0,z=0}
    state.visualBounds=layout.bounds
    local targetBones=baseBones(state.targetReport,state.targetOffset)
    local sourceBones=baseBones(state.sourceReport,state.sourceOffset)
    local maxDimension=math.max(layout.bounds.maxX-layout.bounds.minX,
        layout.bounds.maxY-layout.bounds.minY,layout.bounds.maxZ-layout.bounds.minZ,0.1)
    state.displayExtent=maxDimension
    local markerRadius=math.max(maxDimension*0.012,0.004)
    local function buildSide(sideName,bones)
        local side={bones=bones,nodes={}}
        local neutral=sideName=='source' and {r=0.48,g=0.3,b=0.52,a=0.82} or
            {r=0.27,g=0.4,b=0.5,a=0.82}
        for boneIndex,bone in ipairs(bones) do
            local node={marker=addShapeMarker(bone.point,markerRadius,
                'swl_bone_map_'..sideName..'_'..boneIndex..'_',neutral)}
            local parent=bone.parentIndex>0 and bones[bone.parentIndex] or nil
            if parent then
                node.segment=addBoneSegment(parent.point,bone.point,
                    'swl_bone_map_segment_'..sideName..'_'..boneIndex..'_',neutral)
            end
            side.nodes[boneIndex]=node
        end
        state.visuals[sideName]=side
    end
    buildSide('target',targetBones)
    buildSide('source',sourceBones)
    updateColors(state)
end

local function commonPrefix(names)
    if #names==0 then return '' end
    local prefix=names[1]
    for index=2,#names do
        local name=names[index]
        local limit=math.min(#prefix,#name)
        local count=0
        while count<limit and prefix:byte(count+1)==name:byte(count+1) do count=count+1 end
        prefix=prefix:sub(1,count)
        if prefix=='' then return '' end
    end
    local boundary=0
    for index=1,#prefix do
        local c=prefix:sub(index,index)
        if c==':' or c=='|' or c=='/' or c=='\\' or c=='_' or c=='.' or c=='-' then
            boundary=index
        end
    end
    return prefix:sub(1,boundary)
end

local function normalizedNames(report)
    local names={}
    for index,bone in ipairs(report.bones) do names[index]=bone.name end
    local prefix=commonPrefix(names)
    local result={}
    for index,name in ipairs(names) do
        local normalized=name:sub(#prefix+1)
        normalized=normalized:gsub('^.*:', ''):gsub('^.*|', ''):gsub('^.*[/\\]', '')
        result[index]=normalized:match('^%s*(.-)%s*$'):lower()
    end
    return result
end

local function pairCounts(state)
    local mapped=state.mappedCount or 0
    local sourceCount=validReport(state.sourceReport) and #state.sourceReport.bones or 0
    local targetCount=validReport(state.targetReport) and #state.targetReport.bones or 0
    return mapped,sourceCount-mapped,targetCount-mapped
end

local function clearPairForTarget(state,targetIndex)
    for sourceIndex,existingTarget in pairs(state.pairs) do
        if existingTarget==targetIndex then state.pairs[sourceIndex]=nil end
    end
end

local function assign(state,sourceIndex,targetIndex)
    if not validReport(state.sourceReport) or not validReport(state.targetReport) or
            type(sourceIndex)~='number' or sourceIndex<1 or sourceIndex>#state.sourceReport.bones or
            type(targetIndex)~='number' or targetIndex<0 or targetIndex>#state.targetReport.bones then
        return false
    end
    if targetIndex>0 then clearPairForTarget(state,targetIndex) end
    state.pairs[sourceIndex]=targetIndex>0 and targetIndex or nil
    state.mappedCount=0
    for _ in pairs(state.pairs) do state.mappedCount=state.mappedCount+1 end
    state.selectedSide='source'
    state.selectedSourceIndex=sourceIndex
    state.selectedTargetIndex=targetIndex>0 and targetIndex or nil
    state.pendingSide=nil
    state.pendingIndex=nil
    state.modified=true
    updateColors(state)
    return true
end

local function suggestByName(state)
    if not validReport(state.sourceReport) or not validReport(state.targetReport) then return 0 end
    local sourceNames=normalizedNames(state.sourceReport)
    local targetNames=normalizedNames(state.targetReport)
    local targetByName,ambiguous={},{}
    for targetIndex,name in ipairs(targetNames) do
        if name=='' or targetByName[name] then ambiguous[name]=true
        else targetByName[name]=targetIndex end
    end
    local pairsBySource,usedTargets={},{}
    for sourceIndex,name in ipairs(sourceNames) do
        local targetIndex=not ambiguous[name] and targetByName[name] or nil
        if targetIndex and not usedTargets[targetIndex] then
            pairsBySource[sourceIndex]=targetIndex
            usedTargets[targetIndex]=true
        end
    end
    state.pairs=pairsBySource
    state.mappedCount=0
    for _ in pairs(state.pairs) do state.mappedCount=state.mappedCount+1 end
    local mapped=state.mappedCount
    state.modified=true
    updateColors(state)
    return mapped
end

local function makeDefinition(state)
    if not validReport(state.sourceReport) or not validReport(state.targetReport) then
        return nil,'invalid_skeleton'
    end
    local sourcePaths,sourceError=makeBonePaths(state.sourceReport)
    local targetPaths,targetError=makeBonePaths(state.targetReport)
    if not sourcePaths or not targetPaths then return nil,sourceError or targetError end
    local entries={}
    for sourceIndex,targetIndex in pairs(state.pairs or {}) do
        if targetIndex and targetIndex>0 then
            entries[#entries+1]={source=sourcePaths[sourceIndex],target=targetPaths[targetIndex]}
        end
    end
    table.sort(entries,function(a,b) return a.source<b.source end)
    return {schema='mini-mbm-bone-map-1',source={mesh=state.sourcePath or '',bonePaths=sourcePaths},
        target={mesh=state.targetPath or '',bonePaths=targetPaths},pairs=entries},nil
end

local function resolveDefinition(definition,targetReport,sourceReport)
    if type(definition)~='table' or definition.schema~='mini-mbm-bone-map-1' or
            type(definition.source)~='table' or type(definition.target)~='table' or
            type(definition.pairs)~='table' then return nil,'invalid_map' end
    local sourcePaths,sourceError=makeBonePaths(sourceReport)
    local targetPaths,targetError=makeBonePaths(targetReport)
    if not sourcePaths or not targetPaths then return nil,sourceError or targetError end
    if not sameList(definition.source.bonePaths,sourcePaths) then return nil,'source_skeleton_mismatch' end
    if not sameList(definition.target.bonePaths,targetPaths) then return nil,'target_skeleton_mismatch' end
    local sourceByPath,targetByPath={},{}
    for index,path in ipairs(sourcePaths) do sourceByPath[path]=index end
    for index,path in ipairs(targetPaths) do targetByPath[path]=index end
    local mapping,usedTargets={},{}
    for _,entry in ipairs(definition.pairs) do
        if type(entry)~='table' or type(entry.source)~='string' or type(entry.target)~='string' then
            return nil,'invalid_map'
        end
        local sourceIndex=sourceByPath[entry.source]
        local targetIndex=targetByPath[entry.target]
        if not sourceIndex or not targetIndex then return nil,'map_bone_missing' end
        if mapping[sourceIndex] or usedTargets[targetIndex] then return nil,'duplicate_map_bone' end
        mapping[sourceIndex]=targetIndex
        usedTargets[targetIndex]=true
    end
    return mapping,nil
end

local function serializeDefinition(definition)
    local out={"return {",string.format("    schema = %q,",definition.schema),
        "    source = {",string.format("        mesh = %q,",definition.source.mesh or ''),
        "        bonePaths = {"}
    for _,path in ipairs(definition.source.bonePaths or {}) do
        out[#out+1]=string.format('            %q,',path)
    end
    out[#out+1]='        },'; out[#out+1]='    },'
    out[#out+1]='    target = {'
    out[#out+1]=string.format("        mesh = %q,",definition.target.mesh or '')
    out[#out+1]='        bonePaths = {'
    for _,path in ipairs(definition.target.bonePaths or {}) do
        out[#out+1]=string.format('            %q,',path)
    end
    out[#out+1]='        },'; out[#out+1]='    },'; out[#out+1]='    pairs = {'
    for _,entry in ipairs(definition.pairs or {}) do
        out[#out+1]=string.format('        {source=%q, target=%q},',entry.source,entry.target)
    end
    out[#out+1]='    },'; out[#out+1]='}'
    return table.concat(out,'\n')..'\n'
end

local function saveDefinition(path,definition)
    local text=serializeDefinition(definition)
    local file,openError=io.open(path,'w')
    if not file then return false,openError end
    local ok,writeError=file:write(text)
    file:close()
    if not ok then return false,writeError end
    return true
end

local function loadDefinition(path)
    local chunk,loadError=loadfile(path,'t',{})
    if not chunk then return nil,loadError end
    local ok,definition=pcall(chunk)
    if not ok then return nil,definition end
    if type(definition)~='table' or definition.schema~='mini-mbm-bone-map-1' or
            type(definition.pairs)~='table' then return nil,'invalid_map' end
    return definition,nil
end

local function applyDefinition(state,definition)
    local mapping,resolveError=resolveDefinition(definition,state.targetReport,state.sourceReport)
    if not mapping then return false,resolveError end
    state.pairs=mapping
    state.mappedCount=0
    for _ in pairs(mapping) do state.mappedCount=state.mappedCount+1 end
    state.mappingPath=state.mappingPath or ''
    state.modified=false
    state.pendingSide=nil
    state.pendingIndex=nil
    state.selectedSide=nil
    state.selectedSourceIndex=nil
    state.selectedTargetIndex=nil
    updateColors(state)
    return true
end

local function raySphereDistance(ox,oy,oz,dx,dy,dz,cx,cy,cz,radius)
    local lx,ly,lz=cx-ox,cy-oy,cz-oz
    local projected=lx*dx+ly*dy+lz*dz
    if projected<0 then return nil end
    local perpendicular=lx*lx+ly*ly+lz*lz-projected*projected
    if perpendicular>radius*radius then return nil end
    return projected-math.sqrt(math.max(0,radius*radius-perpendicular))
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
    local segmentT=math.abs(denominator)<1e-12 and -vw/lengthSquared or
        (vw-uv*uw)/denominator
    segmentT=math.max(0,math.min(1,segmentT))
    local px,py,pz=a.x+vx*segmentT,a.y+vy*segmentT,a.z+vz*segmentT
    local rayT=(px-ox)*dx+(py-oy)*dy+(pz-oz)*dz
    if rayT<0 then return nil end
    local qx,qy,qz=ox+dx*rayT,oy+dy*rayT,oz+dz*rayT
    local ex,ey,ez=px-qx,py-qy,pz-qz
    if ex*ex+ey*ey+ez*ez>radius*radius then return nil end
    return rayT
end

local function selectBone(state,side,index)
    local bones=side=='source' and state.sourceReport and state.sourceReport.bones or
        state.targetReport and state.targetReport.bones or nil
    if type(bones)~='table' or type(index)~='number' or index<1 or index>#bones then return false end
    local sourceIndex=side=='source' and index or nil
    local targetIndex=side=='target' and index or nil
    if state.selectedSide=='source' and state.selectedSourceIndex and state.pairs[state.selectedSourceIndex] then
        sourceIndex=state.selectedSourceIndex
    elseif state.selectedSide=='target' and state.selectedTargetIndex then
        for candidateSource,candidateTarget in pairs(state.pairs) do
            if candidateTarget==state.selectedTargetIndex then sourceIndex=candidateSource break end
        end
    end
    if state.pendingSide and state.pendingSide~=side then
        if state.pendingSide=='source' then
            assign(state,state.pendingIndex,index)
        else
            assign(state,index,state.pendingIndex)
        end
        sourceIndex=side=='source' and index or (state.selectedSourceIndex or sourceIndex)
        targetIndex=side=='target' and index or state.pairs[sourceIndex]
        state.selectedSide=side
        state.selectedSourceIndex=sourceIndex
        state.selectedTargetIndex=targetIndex
        state.pendingSide=nil
        state.pendingIndex=nil
    else
        local mappedTarget=side=='source' and state.pairs[index] or nil
        local mappedSource=nil
        if side=='target' then
            for candidateSource,candidateTarget in pairs(state.pairs) do
                if candidateTarget==index then mappedSource=candidateSource break end
            end
        end
        state.selectedSide=side
        state.selectedSourceIndex=side=='source' and index or mappedSource
        state.selectedTargetIndex=side=='target' and index or mappedTarget
        state.pendingSide=side
        state.pendingIndex=index
    end
    updateColors(state)
    return true
end

local function hitTest(state,sx,sy,mbmApi)
    local ok,ox,oy,oz,dx,dy,dz=pcall(mbmApi.getPickRay,sx,sy)
    if not ok then return nil end
    local best,bestDistance=nil,math.huge
    local radius=math.max(state.displayExtent*0.02,0.005)
    for sideName,side in pairs(state.visuals or {}) do
        for index,bone in ipairs(side.bones or {}) do
            local point=bone.point
            local distance=raySphereDistance(ox,oy,oz,dx,dy,dz,
                point.x,point.y,point.z,radius*1.35)
            local parent=bone.parentIndex>0 and side.bones[bone.parentIndex] or nil
            if parent then
                local segmentDistance=raySegmentDistance(ox,oy,oz,dx,dy,dz,
                    parent.point,point,radius)
                if segmentDistance and (not distance or segmentDistance<distance) then
                    distance=segmentDistance
                end
            end
            if distance and distance<bestDistance then
                bestDistance=distance
                best={side=sideName,index=index}
            end
        end
    end
    return best
end

local function setVisible(state,visible,showMeshes)
    for _,side in pairs(state.visuals or {}) do
        for _,node in pairs(side.nodes or {}) do
            if node.marker then node.marker.visible=visible==true end
            if node.segment then node.segment.visible=visible==true end
        end
    end
    if state.sourcePreview then
        state.sourcePreview.visible=visible==true and showMeshes==true
        state.sourcePreview.alwaysRender=state.sourcePreview.visible
    end
end

function M.newState()
    return {sourceMesh=nil,sourcePreview=nil,sourcePath='',sourceReport=nil,sourceBounds=nil,
        targetPath='',targetReport=nil,targetBounds=nil,targetPaths=nil,sourcePaths=nil,
        sourceOffset={x=0,y=0,z=0},targetOffset={x=0,y=0,z=0},visualBounds=nil,
        visualExtent=1,visuals={},pairs={},selectedSide=nil,selectedSourceIndex=nil,
        selectedTargetIndex=nil,pendingSide=nil,pendingIndex=nil,mappingPath='',modified=false,
        context=nil,mappedCount=0,targetChoiceLabels=nil}
end

function M.attachTarget(state,path,report,bounds)
    local pathChanged=path~=(state.targetPath or '')
    local reportChanged=state.targetReport~=report
    local boundsChanged=state.targetBounds~=bounds
    if not pathChanged and not reportChanged and not boundsChanged then return false end
    local newPaths=(pathChanged or reportChanged) and makeBonePaths(report) or state.targetPaths
    local identityChanged=pathChanged or not sameList(newPaths,state.targetPaths)
    local visualsChanged=identityChanged or reportChanged or boundsChanged
    state.targetPath=path or ''
    state.targetReport=report
    state.targetBounds=bounds
    state.targetPaths=newPaths
    if identityChanged then
        state.pairs={}
        state.mappedCount=0
        state.mappingPath=''
        state.modified=false
        state.selectedSide=nil
        state.selectedSourceIndex=nil
        state.selectedTargetIndex=nil
        state.targetChoiceLabels=nil
    end
    if visualsChanged then rebuildVisuals(state) end
    return visualsChanged
end

function M.loadSource(state,path,context)
    if not path or path=='' then return false,'load_failed' end
    context.addPath(path:match('^(.*)[/\\]') or '')
    local source=context.createMeshDebug()
    local ok,loaded=context.safeCall(function() return source:load(path) end)
    if not ok or not loaded then
        context.destroyObject(source)
        return false,'load_failed'
    end
    local reportOk,report=context.safeCall(function() return source:getSkeletonBindReport(false) end)
    if not reportOk or not validReport(report) then
        context.destroyObject(source)
        return false,'invalid_skeleton'
    end
    local sourcePaths,pathError=makeBonePaths(report)
    if not sourcePaths then
        context.destroyObject(source)
        return false,pathError or 'invalid_skeleton'
    end
    local preview=mesh:new('3d')
    local previewOk,previewLoaded=context.safeCall(function() return preview:load(path) end)
    if not previewOk or not previewLoaded then
        context.destroyObject(source); context.destroyObject(preview)
        return false,'preview_failed'
    end
    context.safeCall(function() preview:stopSkeletalAnimation() end)
    preview.alwaysRender=true
    preview.visible=false
    local sourceBounds=context.computeBounds(source)
    context.destroyObject(source)
    destroyVisuals(state)
    destroyObject(state.sourceMesh)
    destroyObject(state.sourcePreview)
    state.sourceMesh=nil
    state.sourcePreview=preview
    state.sourcePath=path
    state.sourceReport=report
    state.sourceBounds=sourceBounds
    state.sourcePaths=sourcePaths
    state.pairs={}; state.mappingPath=''; state.modified=false; state.mappedCount=0
    state.selectedSide=nil; state.selectedSourceIndex=nil; state.selectedTargetIndex=nil
    rebuildVisuals(state)
    return true
end

function M.getVisualBounds(state)
    return state and state.visualBounds or nil
end

function M.updateColors(state)
    updateColors(state)
end

function M.setVisible(state,visible,showMeshes)
    setVisible(state,visible,showMeshes)
end

function M.hitTest(state,sx,sy,mbmApi)
    return hitTest(state,sx,sy,mbmApi)
end

function M.selectBone(state,side,index)
    return selectBone(state,side,index)
end

function M.assign(state,sourceIndex,targetIndex)
    return assign(state,sourceIndex,targetIndex)
end

function M.suggestByName(state)
    return suggestByName(state)
end

function M.clear(state)
    state.pairs={}
    state.mappedCount=0
    state.selectedSide=nil; state.selectedSourceIndex=nil; state.selectedTargetIndex=nil
    state.pendingSide=nil; state.pendingIndex=nil
    state.modified=true
    updateColors(state)
end

function M.makeDefinition(state)
    return makeDefinition(state)
end

function M.resolveDefinition(definition,targetReport,sourceReport)
    return resolveDefinition(definition,targetReport,sourceReport)
end

function M.saveDefinition(path,definition)
    return saveDefinition(path,definition)
end

function M.loadDefinition(path)
    return loadDefinition(path)
end

function M.applyDefinition(state,definition,path)
    local ok,err=applyDefinition(state,definition)
    if ok then state.mappingPath=path or state.mappingPath or '' end
    return ok,err
end

function M.counts(state)
    return pairCounts(state)
end

local function drawPairTable(state,imGui,lang)
    if not validReport(state.sourceReport) then return end
    local pairedSide,pairedIndex=currentCounterpart(state)
    local flags=imGui.Flags('ImGuiTableFlags_Borders','ImGuiTableFlags_RowBg',
        'ImGuiTableFlags_Resizable','ImGuiTableFlags_ScrollY')
    if imGui.BeginTable('##swlBoneMapPairs',3,flags,{x=0,y=300}) then
        imGui.TableSetupColumn(lang.L('swl_bone_map_source_column'))
        imGui.TableSetupColumn(lang.L('swl_bone_map_target_column'))
        imGui.TableSetupColumn(lang.L('swl_bone_map_status_column'))
        imGui.TableHeadersRow()
        for sourceIndex,bone in ipairs(state.sourceReport.bones) do
            imGui.TableNextRow()
            imGui.TableNextColumn()
            local selected=(state.selectedSide=='source' and
                state.selectedSourceIndex==sourceIndex) or
                (pairedSide=='source' and pairedIndex==sourceIndex)
            if imGui.Selectable((bone.name or '?')..'##swlBoneMapSource'..sourceIndex,
                    selected,imGui.Flags('ImGuiSelectableFlags_SpanAllColumns')) then
                selectBone(state,'source',sourceIndex)
            end
            imGui.TableNextColumn()
            local current=(state.pairs[sourceIndex] or 0)+1
            local changed,newChoice=imGui.Combo('##swlBoneMapTarget'..sourceIndex,current,
                state.targetChoiceLabels,-1)
            if changed then assign(state,sourceIndex,newChoice-1) end
            imGui.TableNextColumn()
            imGui.Text(state.pairs[sourceIndex] and lang.L('swl_bone_map_mapped') or
                lang.L('swl_bone_map_unmapped'))
        end
        imGui.EndTable()
    end
end

function M.drawWorkspace(state,context)
    local imGui,lang=context.imGui,context.lang
    local map=state.mapBones
    local visualsChanged=M.attachTarget(map,context.targetPath,context.targetReport,context.targetBounds)
    if visualsChanged then
        context.setPreviewOffsets(map.targetOffset,map.sourceOffset)
        if map.visualBounds then context.frameCamera(map.visualBounds) end
    end
    imGui.TextWrapped(lang.L('swl_bone_map_help'))
    if not validReport(map.targetReport) then
        imGui.TextWrapped(lang.L('swl_bone_map_target_missing'))
        return
    end
    if not map.targetChoiceLabels then
        map.targetChoiceLabels={lang.L('swl_bone_map_no_target')}
        for index,bone in ipairs(map.targetReport.bones) do
            map.targetChoiceLabels[index+1]=string.format('%d: %s',index,bone.name or '?')
        end
    end
    imGui.Text(string.format(lang.L('swl_bone_map_target_fmt'),context.shortName(map.targetPath),
        #map.targetReport.bones))
    if imGui.Button(lang.L('swl_bone_map_choose_source')..'##swlBoneMapChooseSource') then
        local path=context.openFile(map.sourcePath~='' and map.sourcePath or map.targetPath,'msh')
        if path then
            local ok,err=M.loadSource(map,path,context)
            if ok then
                M.setVisible(map,true,context.meshVisible)
                context.setPreviewOffsets(map.targetOffset,map.sourceOffset)
                context.frameCamera(map.visualBounds)
                context.setStatus(string.format(lang.L('swl_bone_map_source_loaded_fmt'),
                    context.shortName(path),#map.sourceReport.bones),false,true)
            else
                context.setStatus(lang.L(err=='invalid_skeleton' and
                    'swl_bone_map_source_invalid' or err=='preview_failed' and
                    'swl_bone_map_preview_failed' or 'swl_bone_map_source_load_failed'),true)
            end
        end
    end
    imGui.SameLine()
    imGui.TextDisabled(map.sourcePath~='' and context.shortName(map.sourcePath) or
        lang.L('swl_bone_map_source_missing'))
    if validReport(map.sourceReport) then
        imGui.Text(string.format(lang.L('swl_bone_map_source_fmt'),#map.sourceReport.bones))
        local mapped,unmappedSource,unmappedTarget=pairCounts(map)
        imGui.Text(string.format(lang.L('swl_bone_map_counts_fmt'),mapped,
            unmappedSource,unmappedTarget))
        if imGui.Button(lang.L('swl_bone_map_suggest')..'##swlBoneMapSuggest') then
            local count=suggestByName(map)
            context.setStatus(string.format(lang.L('swl_bone_map_suggested_fmt'),count),false,true)
        end
        imGui.SameLine()
        if imGui.Button(lang.L('swl_bone_map_clear')..'##swlBoneMapClear') then clear(map) end
        imGui.SameLine()
        imGui.BeginDisabled(mapped==0)
        if imGui.Button(lang.L('swl_bone_map_save')..'##swlBoneMapSave') then
            local defaultPath=map.mappingPath~='' and map.mappingPath or
                map.targetPath:gsub('%.[^./\\]+$','')..'-bone-map.lua'
            local path=context.saveFile(defaultPath,'lua')
            if path then
                local definition,definitionError=makeDefinition(map)
                local saved,saveError=false,definitionError
                if definition then saved,saveError=saveDefinition(path,definition) end
                if saved then
                    map.mappingPath=path; map.modified=false
                    context.setStatus(string.format(lang.L('swl_bone_map_saved_fmt'),path),false,true)
                else
                    context.setStatus(string.format(lang.L('swl_bone_map_save_failed_fmt'),
                        tostring(saveError or 'invalid map')),true)
                end
            end
        end
        imGui.EndDisabled()
        imGui.SameLine()
        imGui.BeginDisabled(not map.sourceReport)
        if imGui.Button(lang.L('swl_bone_map_load')..'##swlBoneMapLoad') then
            local path=context.openFile(map.mappingPath~='' and map.mappingPath or map.targetPath,'lua')
            if path then
                local definition,loadError=loadDefinition(path)
                local loaded,resolveError=false,loadError
                if definition then loaded,resolveError=M.applyDefinition(map,definition,path) end
                if loaded then
                    updateColors(map)
                    context.setStatus(string.format(lang.L('swl_bone_map_loaded_fmt'),path),false,true)
                else
                    context.setStatus(string.format(lang.L('swl_bone_map_load_failed_fmt'),
                        tostring(resolveError or 'invalid map')),true)
                end
            end
        end
        imGui.EndDisabled()
        if map.mappingPath~='' then
            imGui.TextDisabled(string.format(lang.L('swl_bone_map_path_fmt'),map.mappingPath))
        end
        imGui.TextWrapped(lang.L('swl_bone_map_selection_help'))
        drawPairTable(map,imGui,lang)
        imGui.TextWrapped(lang.L('swl_bone_map_color_legend'))
    end
end

function M.reset(state,destroy)
    local context=state.context
    destroyVisuals(state)
    if destroy then
        destroy(state.sourceMesh)
        destroy(state.sourcePreview)
    else
        destroyObject(state.sourceMesh)
        destroyObject(state.sourcePreview)
    end
    local fresh=M.newState()
    for key in pairs(state) do state[key]=nil end
    for key,value in pairs(fresh) do state[key]=value end
    state.context=context
end

return M
