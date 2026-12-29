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
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Offline skeletal-animation import and bind-relative retarget helpers.
]]--

local function commonPrefix(names)
    if #names==0 then return '' end
    local prefix=names[1]
    for index=2,#names do
        local name=names[index]
        local length=math.min(#prefix,#name)
        local match=0
        while match<length and prefix:byte(match+1)==name:byte(match+1) do match=match+1 end
        prefix=prefix:sub(1,match)
        if prefix=='' then return '' end
    end
    local boundary=0
    for index=1,#prefix do
        local character=prefix:sub(index,index)
        if character==':' or character=='|' or character=='/' or character=='\\' or
                character=='_' or character=='.' or character=='-' then boundary=index end
    end
    return prefix:sub(1,boundary)
end

local function normalizedBoneName(name,prefix)
    local normalized=name:sub(#prefix+1)
    normalized=normalized:gsub('^.*:', ''):gsub('^.*|', ''):gsub('^.*[/\\]', '')
    return normalized:match('^%s*(.-)%s*$'):lower()
end

local function analyze(targetReport,sourceReport)
    if not targetReport or not sourceReport or targetReport.valid~=true or sourceReport.valid~=true or
            type(targetReport.bones)~='table' or type(sourceReport.bones)~='table' then
        return nil,'invalid_skeleton'
    end
    local targetNames,sourceNames={},{}
    for index,bone in ipairs(targetReport.bones) do targetNames[index]=bone.name end
    for index,bone in ipairs(sourceReport.bones) do sourceNames[index]=bone.name end
    local targetPrefix,sourcePrefix=commonPrefix(targetNames),commonPrefix(sourceNames)
    local targetByNormalized={}
    for index,bone in ipairs(targetReport.bones) do
        local normalized=normalizedBoneName(bone.name,targetPrefix)
        if normalized=='' or targetByNormalized[normalized] then return nil,'ambiguous_target_names' end
        targetByNormalized[normalized]={index=index,bone=bone,normalized=normalized}
    end
    local mapping={}
    for sourceIndex,sourceBone in ipairs(sourceReport.bones) do
        local normalized=normalizedBoneName(sourceBone.name,sourcePrefix)
        local target=targetByNormalized[normalized]
        if not target then return nil,'missing_bone',sourceBone.name end
        mapping[sourceIndex]={sourceIndex=sourceIndex,targetIndex=target.index,
            source=sourceBone,target=target.bone,normalized=normalized}
    end
    if #mapping~=#targetReport.bones then return nil,'bone_count_mismatch' end
    for sourceIndex,item in ipairs(mapping) do
        local sourceParent=item.source.parentIndex or 0
        local targetParent=item.target.parentIndex or 0
        local mappedParent=sourceParent>0 and mapping[sourceParent] and mapping[sourceParent].targetIndex or 0
        if targetParent~=mappedParent then return nil,'hierarchy_mismatch',item.source.name end
    end
    local targetMin,targetMax,sourceMin,sourceMax=nil,nil,nil,nil
    for _,item in ipairs(mapping) do
        local targetY=item.target.y or (item.target.globalBindMatrix and item.target.globalBindMatrix[14])
        local sourceY=item.source.y or (item.source.globalBindMatrix and item.source.globalBindMatrix[14])
        if targetY and sourceY then
            targetMin=targetMin and math.min(targetMin,targetY) or targetY
            targetMax=targetMax and math.max(targetMax,targetY) or targetY
            sourceMin=sourceMin and math.min(sourceMin,sourceY) or sourceY
            sourceMax=sourceMax and math.max(sourceMax,sourceY) or sourceY
        end
    end
    local targetHeight=targetMin and targetMax-targetMin or 0
    local sourceHeight=sourceMin and sourceMax-sourceMin or 0
    local heightRatio=sourceHeight>1e-8 and targetHeight/sourceHeight or 1
    for _,item in ipairs(mapping) do item.heightRatio=heightRatio end
    return {mapping=mapping,targetPrefix=targetPrefix,sourcePrefix=sourcePrefix,
        boneCount=#mapping,mappedBoneCount=#mapping,unmappedSourceBoneCount=0,
        unmappedTargetBoneCount=0,hierarchyMismatchCount=0,heightRatio=heightRatio},nil
end

local function hierarchyMismatchCount(targetReport,sourceReport,mapping)
    local targetBySourceAncestor={}
    for sourceIndex,targetIndex in pairs(mapping) do targetBySourceAncestor[targetIndex]=sourceIndex end
    local function nearestMappedSource(index)
        local parent=sourceReport.bones[index].parentIndex or 0
        while parent>0 do
            if mapping[parent] then return parent end
            parent=sourceReport.bones[parent] and sourceReport.bones[parent].parentIndex or 0
        end
        return nil
    end
    local function nearestMappedTarget(index)
        local parent=targetReport.bones[index].parentIndex or 0
        while parent>0 do
            if targetBySourceAncestor[parent] then return targetBySourceAncestor[parent] end
            parent=targetReport.bones[parent] and targetReport.bones[parent].parentIndex or 0
        end
        return nil
    end
    local count=0
    for sourceIndex,targetIndex in pairs(mapping) do
        if nearestMappedSource(sourceIndex)~=nearestMappedTarget(targetIndex) then count=count+1 end
    end
    return count
end

local function verticalSpan(report)
    local minimum,maximum=nil,nil
    for _,bone in ipairs(report.bones or {}) do
        local y=bone.y or (bone.globalBindMatrix and bone.globalBindMatrix[14])
        if y then
            minimum=minimum and math.min(minimum,y) or y
            maximum=maximum and math.max(maximum,y) or y
        end
    end
    return minimum and maximum and maximum-minimum or 0
end

local function analyzeMapped(targetReport,sourceReport,definition)
    if not targetReport or not sourceReport or targetReport.valid~=true or sourceReport.valid~=true or
            type(targetReport.bones)~='table' or type(sourceReport.bones)~='table' then
        return nil,'invalid_skeleton'
    end
    local sourceToTarget,resolveError=require('skeletal_bone_mapper').resolveDefinition(
        definition,targetReport,sourceReport)
    if not sourceToTarget then return nil,resolveError end
    local mapping={}
    local mappedCount=0
    for sourceIndex,targetIndex in pairs(sourceToTarget) do
        local sourceBone=sourceReport.bones[sourceIndex]
        local targetBone=targetReport.bones[targetIndex]
        mapping[sourceIndex]={sourceIndex=sourceIndex,targetIndex=targetIndex,
            source=sourceBone,target=targetBone,normalized=sourceBone.name:lower()}
        mappedCount=mappedCount+1
    end
    if mappedCount==0 then return nil,'empty_mapping' end
    local targetHeight=verticalSpan(targetReport)
    local sourceHeight=verticalSpan(sourceReport)
    local heightRatio=sourceHeight>1e-8 and targetHeight/sourceHeight or 1
    for _,item in pairs(mapping) do item.heightRatio=heightRatio end
    return {mapping=mapping,sourcePrefix='',targetPrefix='',boneCount=mappedCount,
        mappedBoneCount=mappedCount,
        unmappedSourceBoneCount=#sourceReport.bones-mappedCount,
        unmappedTargetBoneCount=#targetReport.bones-mappedCount,
        hierarchyMismatchCount=hierarchyMismatchCount(targetReport,sourceReport,sourceToTarget),
        heightRatio=heightRatio,manual=true},nil
end

local function multiplyQuaternion(a,b)
    return {x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
        z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
        w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z}
end

local function normalizedQuaternion(q)
    local length=math.sqrt(q.x*q.x+q.y*q.y+q.z*q.z+q.w*q.w)
    if length<=1e-12 then return nil end
    return {x=q.x/length,y=q.y/length,z=q.z/length,w=q.w/length}
end

local function eulerDegreesQuaternion(rotation)
    local radians=math.pi/180
    local halfX=(tonumber(rotation and rotation.x) or 0)*radians*0.5
    local halfY=(tonumber(rotation and rotation.y) or 0)*radians*0.5
    local halfZ=(tonumber(rotation and rotation.z) or 0)*radians*0.5
    local qx={x=math.sin(halfX),y=0,z=0,w=math.cos(halfX)}
    local qy={x=0,y=math.sin(halfY),z=0,w=math.cos(halfY)}
    local qz={x=0,y=0,z=math.sin(halfZ),w=math.cos(halfZ)}
    return normalizedQuaternion(multiplyQuaternion(qz,multiplyQuaternion(qy,qx)))
end

local function retargetKey(key,item,subtractBindPoseRotationOffset)
    local sourceBind=item.source.localTranslation
    local sourceRotation=item.source.localRotation
    local sourceScale=item.source.localScale
    local targetBind=item.target.localTranslation
    local targetRotation=item.target.localRotation
    local targetScale=item.target.localScale
    if not sourceBind or not sourceRotation or not sourceScale or not targetBind or
            not targetRotation or not targetScale then return nil end
    local sourceLength=math.max(math.abs(item.source.length or 0),1e-8)
    local targetLength=math.max(math.abs(item.target.length or 0),1e-8)
    local ratio=targetLength/sourceLength
    if (item.source.parentIndex or 0)==0 then
        ratio=item.heightRatio or 1
    end
    local sourceKeyRotation=normalizedQuaternion(key.rotation)
    local sourceBindRotation=normalizedQuaternion(sourceRotation)
    local targetBindRotation=normalizedQuaternion(targetRotation)
    if not sourceKeyRotation or not sourceBindRotation or not targetBindRotation then return nil end
    local rotation
    if subtractBindPoseRotationOffset then
        rotation=sourceKeyRotation
    elseif (item.source.parentIndex or 0)==0 then
        -- Root rotation is a character-space delta. Engine skeleton matrices compose local
        -- transforms with row-vector order, so transfer the source delta onto the target bind
        -- on the opposite side from a parent-relative child-bone delta.
        local delta=normalizedQuaternion(multiplyQuaternion(sourceKeyRotation,
            {x=-sourceBindRotation.x,y=-sourceBindRotation.y,z=-sourceBindRotation.z,
                w=sourceBindRotation.w}))
        rotation=delta and normalizedQuaternion(multiplyQuaternion(delta,targetBindRotation)) or nil
    else
        local delta=normalizedQuaternion(multiplyQuaternion(
            {x=-sourceBindRotation.x,y=-sourceBindRotation.y,z=-sourceBindRotation.z,
                w=sourceBindRotation.w},sourceKeyRotation))
        rotation=delta and normalizedQuaternion(multiplyQuaternion(targetBindRotation,delta)) or nil
    end
    if not rotation or math.abs(sourceScale.x)<1e-12 or math.abs(sourceScale.y)<1e-12 or
            math.abs(sourceScale.z)<1e-12 then return nil end
    return {targetBind.x+(key.translation.x-sourceBind.x)*ratio,
        targetBind.y+(key.translation.y-sourceBind.y)*ratio,
        targetBind.z+(key.translation.z-sourceBind.z)*ratio,
        rotation.x,rotation.y,rotation.z,rotation.w,
        targetScale.x*(key.scale.x/sourceScale.x),
        targetScale.y*(key.scale.y/sourceScale.y),
        targetScale.z*(key.scale.z/sourceScale.z)}
end

local function buildPayload(analysis,clip,subtractBindPoseRotationOffset,orientationCorrection)
    if not analysis or not clip or type(clip.tracks)~='table' then return nil,'invalid_clip' end
    local payload={}
    local correction=eulerDegreesQuaternion(orientationCorrection)
    local hasCorrection=correction and (math.abs(correction.x)>1e-8 or
        math.abs(correction.y)>1e-8 or math.abs(correction.z)>1e-8)
    local correctedRoot=false
    for _,track in ipairs(clip.tracks) do
        local item=analysis.mapping[track.boneIndex or 0]
        if item then
            for _,key in ipairs(track.keys or {}) do
                local values=retargetKey(key,item,subtractBindPoseRotationOffset==true)
                if not values then return nil,'invalid_key',track.boneName end
                local channelMask=tonumber(track.channelMask) or 0
                local hasRotationChannel=math.floor(channelMask/2)%2==1
                if hasCorrection and (item.target.parentIndex or 0)==0 and hasRotationChannel then
                    -- Root rotation is global relative to the character; leave its translation alone.
                    local adjusted=normalizedQuaternion(multiplyQuaternion(correction,
                        {x=values[4],y=values[5],z=values[6],w=values[7]}))
                    if not adjusted then return nil,'invalid_key',track.boneName end
                    values[4],values[5],values[6],values[7]=adjusted.x,adjusted.y,
                        adjusted.z,adjusted.w
                    correctedRoot=true
                end
                local bezier=key.bezier or {}
                payload[#payload+1]={item.target.boneId,track.channelMask,key.time,
                    values[1],values[2],values[3],values[4],values[5],values[6],values[7],
                    values[8],values[9],values[10],key.easing or 0,bezier[1] or 0,
                    bezier[2] or 0,bezier[3] or 1,bezier[4] or 1}
            end
        elseif not analysis.manual then
            return nil,'unmapped_track',track.boneName
        end
    end
    if hasCorrection and not correctedRoot then return nil,'no_mapped_root_rotation_track' end
    if #payload==0 then return nil,'no_mapped_tracks' end
    return payload,nil
end

local function defaultClipName(path,clipName)
    local sourceName=type(clipName)=='string' and clipName:match('^%s*(.-)%s*$') or ''
    if sourceName~='' then return sourceName end
    local base=(path or ''):match('([^/\\]+)$') or ''
    base=base:gsub('%.[^%.]+$','')
    local candidate=base:match('([^_]+)$') or base
    if candidate=='' then candidate='Imported Clip' end
    return candidate:sub(1,1):upper()..candidate:sub(2)
end

local function cleanSourceClipName(name,index)
    local clean=type(name)=='string' and name:match('^%s*(.-)%s*$') or ''
    return clean~='' and clean or ('Clip '..tostring(index))
end

local function buildBulkPlan(analysis,clips,targetClips,subtractBindPoseRotationOffset,
        orientationCorrection)
    if type(clips)~='table' or #clips==0 then return nil,'no_clips' end
    local existingNames={}
    for _,clip in ipairs(targetClips or {}) do
        if type(clip.name)=='string' then existingNames[clip.name]=true end
    end
    local plannedNames,items={},{}
    local skipped=0
    for index,clip in ipairs(clips) do
        if type(clip)~='table' then return nil,'invalid_clip','Clip '..index,'invalid_clip' end
        local payload,payloadError=buildPayload(analysis,clip,subtractBindPoseRotationOffset,
            orientationCorrection)
        if payload then
            local name=cleanSourceClipName(clip.name,index)
            if existingNames[name] then return nil,'duplicate_target_clip',name end
            if plannedNames[name] then return nil,'duplicate_source_clip',name end
            plannedNames[name]=true
            items[#items+1]={name=name,duration=clip.duration or 0,loop=clip.loop==true,
                payload=payload}
        elseif payloadError=='no_mapped_tracks' then
            skipped=skipped+1
        else
            return nil,'invalid_clip',cleanSourceClipName(clip.name,index),payloadError or 'invalid_clip'
        end
    end
    if #items==0 then return nil,'no_mapped_tracks',nil,skipped end
    return {clips=items,skippedNoMappedTracks=skipped},nil
end

local function suggestMapByName(targetReport,sourceReport,targetPath,sourcePath,tempPath)
    local mapper=require 'skeletal_bone_mapper'
    local map=mapper.newState()
    map.targetPath=targetPath or ''
    map.targetReport=targetReport
    map.sourcePath=sourcePath or ''
    map.sourceReport=sourceReport
    local count=mapper.suggestByName(map)
    if count==0 then return nil,0,'no_pairs' end
    local definition,definitionError=mapper.makeDefinition(map)
    if not definition then return nil,0,definitionError or 'invalid_map' end
    if not tempPath or tempPath=='' then return definition,count,nil end
    local saved,saveError=mapper.saveDefinition(tempPath,definition)
    if not saved then
        pcall(os.remove,tempPath)
        return nil,0,saveError or 'map_write_failed'
    end
    local loaded,loadError=mapper.loadDefinition(tempPath)
    pcall(os.remove,tempPath)
    if not loaded then return nil,0,loadError or 'map_read_failed' end
    return loaded,count,nil
end

return {analyze=analyze,analyzeMapped=analyzeMapped,buildPayload=buildPayload,
    defaultClipName=defaultClipName,
    buildBulkPlan=buildBulkPlan,suggestMapByName=suggestMapByName,
    commonPrefix=commonPrefix}
