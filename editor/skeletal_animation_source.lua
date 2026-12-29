--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation      |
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

   Validated reader and adapter for Blender-exported skeletal animation source data.
]]--

local M={}
local MAX_FILE_BYTES=268435456
local MAX_BONES=4096
local MAX_CLIPS=4096
local MAX_TRACK_KEYS=100000
local MAX_TOTAL_KEYS=2000000

local function finite(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

local function integer(value,minimum,maximum)
    return finite(value) and value%1==0 and value>=minimum and value<=maximum
end

local function arrayCount(value,maximum)
    if type(value)~='table' then return nil end
    local count,largest=0,0
    for key in pairs(value) do
        if type(key)~='number' or key%1~=0 or key<1 then return nil end
        count=count+1
        if key>largest then largest=key end
    end
    if count~=largest or count>maximum then return nil end
    return count
end

local function nonEmptyString(value,maximum)
    return type(value)=='string' and #value>0 and #value<=maximum and
        value:match('^%s*$')==nil
end

local function validHex(value,length)
    return type(value)=='string' and #value==length and value:match('^[%da-fA-F]+$')~=nil
end

local function validId(value)
    return validHex(value,16) and value:match('^0+$')==nil
end

local function validVector(value,count)
    if arrayCount(value,count)~=count then return false end
    for index=1,count do if not finite(value[index]) then return false end end
    return true
end

local function validQuaternion(value)
    if not validVector(value,4) then return false end
    local magnitude=math.sqrt(value[1]*value[1]+value[2]*value[2]+
        value[3]*value[3]+value[4]*value[4])
    return magnitude>1e-8 and math.abs(magnitude-1)<=1e-3
end

local function validate(data)
    if type(data)~='table' or data.schema~='mini-mbm-skeletal-source-1' then
        return false,'invalid_schema'
    end
    local source=data.source
    if type(source)~='table' or not nonEmptyString(source.kind,32) or
            not nonEmptyString(source.path,8192) or not validHex(source.sha256,64) or
            not finite(source.frameRate) or source.frameRate<=0 then
        return false,'invalid_source'
    end
    if source.postProcess~=nil and type(source.postProcess)~='boolean' then
        return false,'invalid_source'
    end
    if source.postProcessAngles~=nil and not validVector(source.postProcessAngles,3) then
        return false,'invalid_source'
    end

    local skeleton=data.skeleton
    if type(skeleton)~='table' or not validId(skeleton.skeletonId) then
        return false,'invalid_skeleton'
    end
    local boneCount=arrayCount(skeleton.bones,MAX_BONES)
    if not boneCount or boneCount==0 then return false,'invalid_skeleton' end
    local boneById,boneIndexById,boneNames={}, {}, {}
    for index,bone in ipairs(skeleton.bones) do
        if type(bone)~='table' or not validId(bone.boneId) or
                not nonEmptyString(bone.name,1024) or
                not integer(bone.parentIndex,0,index-1) or
                boneById[bone.boneId] or boneNames[bone.name] then
            return false,'invalid_bone'
        end
        if bone.parentIndex>0 then
            local parent=skeleton.bones[bone.parentIndex]
            if not parent or bone.parentBoneId~=parent.boneId then return false,'invalid_bone_parent' end
        elseif bone.parentBoneId~=nil then
            return false,'invalid_bone_parent'
        end
        local bind=bone.bindLocal
        if type(bind)~='table' or not validVector(bind.translation,3) or
                not validQuaternion(bind.rotation) or not validVector(bind.scale,3) or
                not validVector(bone.bindGlobalMatrix,16) or not finite(bone.bindGlobalY) or
                not finite(bone.length) or bone.length<0 or not finite(bone.radius) or
                bone.radius<0 or not validVector(bone.tailOffset,3) or
                type(bone.connectedToParent)~='boolean' then
            return false,'invalid_bone_transform'
        end
        for _,scale in ipairs(bind.scale) do
            if math.abs(scale)<=1e-8 then return false,'invalid_bone_scale' end
        end
        boneById[bone.boneId]=bone
        boneIndexById[bone.boneId]=index
        boneNames[bone.name]=true
    end

    local clipCount=arrayCount(data.clips,MAX_CLIPS)
    if not clipCount or clipCount==0 then return false,'invalid_clips' end
    local clipIds,clipNames={},{}
    local totalKeys=0
    for _,clip in ipairs(data.clips) do
        if type(clip)~='table' or not validId(clip.clipId) or
                not nonEmptyString(clip.name,1024) or clipIds[clip.clipId] or
                clipNames[clip.name] or not finite(clip.duration) or clip.duration<=0 or
                not integer(clip.frameStart,1,2147483647) or
                not integer(clip.frameEnd,clip.frameStart,2147483647) or
                not integer(clip.sampleStep,1,2147483647) or
                type(clip.sourceAction)~='string' or #clip.sourceAction>1024 or
                not nonEmptyString(clip.sourceObject,1024) then
            return false,'invalid_clip'
        end
        local sampling=clip.sampling
        if type(sampling)~='table' or sampling.interpolation~='linear' or
                not finite(sampling.frameRate) or sampling.frameRate<=0 or
                math.abs(sampling.frameRate-source.frameRate)>1e-4 then
            return false,'invalid_sampling'
        end
        local trackCount=arrayCount(clip.tracks,boneCount)
        if not trackCount or trackCount==0 then return false,'invalid_tracks' end
        local seenTracks={}
        for _,track in ipairs(clip.tracks) do
            if type(track)~='table' or not validId(track.boneId) or
                    not nonEmptyString(track.boneName,1024) or
                    not integer(track.channelMask,1,7) or seenTracks[track.boneId] then
                return false,'invalid_track'
            end
            local bone=boneById[track.boneId]
            if not bone or bone.name~=track.boneName then return false,'unknown_track_bone' end
            local keyCount=arrayCount(track.keys,MAX_TRACK_KEYS)
            if not keyCount or keyCount==0 then return false,'invalid_keys' end
            totalKeys=totalKeys+keyCount
            if totalKeys>MAX_TOTAL_KEYS then return false,'too_many_keys' end
            local previousTime=-math.huge
            for keyIndex,key in ipairs(track.keys) do
                if type(key)~='table' or not finite(key.time) or key.time<0 or
                        key.time<=previousTime or key.time>clip.duration+1e-4 or
                        (keyIndex==1 and math.abs(key.time)>1e-6) or
                        not validVector(key.translation,3) or not validQuaternion(key.rotation) or
                        not validVector(key.scale,3) then
                    return false,'invalid_key'
                end
                for _,scale in ipairs(key.scale) do
                    if math.abs(scale)<=1e-8 then return false,'invalid_key_scale' end
                end
                previousTime=key.time
            end
            seenTracks[track.boneId]=true
        end
        clipIds[clip.clipId]=true
        clipNames[clip.name]=true
    end
    return true,nil
end

local function vector(value)
    return {x=value[1],y=value[2],z=value[3]}
end

local function quaternion(value)
    return {x=value[1],y=value[2],z=value[3],w=value[4]}
end

local function toImportData(data)
    local valid,errorCode=validate(data)
    if not valid then return nil,errorCode end
    local sourceBones,sourceIndexById={},{}
    for index,bone in ipairs(data.skeleton.bones) do
        sourceIndexById[bone.boneId]=index
        sourceBones[index]={boneId=bone.boneId,parentBoneId=bone.parentBoneId,
            name=bone.name,parentIndex=bone.parentIndex,
            localTranslation=vector(bone.bindLocal.translation),
            localRotation=quaternion(bone.bindLocal.rotation),
            localScale=vector(bone.bindLocal.scale),
            globalBindMatrix=bone.bindGlobalMatrix,y=bone.bindGlobalY,
            length=bone.length,radius=bone.radius,tailOffset=vector(bone.tailOffset),
            hasExplicitTail=true,connectedToParent=bone.connectedToParent}
    end
    local clips={}
    for clipIndex,clip in ipairs(data.clips) do
        local tracks={}
        for _,track in ipairs(clip.tracks) do
            local keys={}
            for _,key in ipairs(track.keys) do
                keys[#keys+1]={time=key.time,translation=vector(key.translation),
                    rotation=quaternion(key.rotation),scale=vector(key.scale)}
            end
            tracks[#tracks+1]={boneIndex=sourceIndexById[track.boneId],
                boneName=track.boneName,channelMask=track.channelMask,keys=keys}
        end
        clips[clipIndex]={clipId=clip.clipId,name=clip.name,duration=clip.duration,
            tracks=tracks,sourceAction=clip.sourceAction,sourceObject=clip.sourceObject,
            frameStart=clip.frameStart,frameEnd=clip.frameEnd,sampleStep=clip.sampleStep}
    end
    return {sourceReport={valid=true,canonical=true,boneCount=#sourceBones,bones=sourceBones},
        clips=clips,source=data.source,skeletonId=data.skeleton.skeletonId},nil
end

function M.validate(data)
    return validate(data)
end

function M.load(path)
    if type(path)~='string' or path=='' then return nil,'invalid_path' end
    local file,openError=io.open(path,'rb')
    if not file then return nil,openError or 'file_open_failed' end
    local size=file:seek('end') or 0
    file:close()
    if size<=0 or size>MAX_FILE_BYTES then return nil,'invalid_file_size' end
    local chunk,loadError=loadfile(path,'t',{})
    if not chunk then return nil,loadError or 'file_load_failed' end
    local ok,data=pcall(chunk)
    if not ok then return nil,'file_evaluation_failed' end
    local valid,errorCode=validate(data)
    if not valid then return nil,errorCode end
    return data,nil
end

function M.toImportData(data)
    return toImportData(data)
end

function M.loadImportData(path)
    local data,loadError=M.load(path)
    if not data then return nil,loadError end
    return toImportData(data)
end

return M
