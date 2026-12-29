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

   Reader, validator, and lightweight query helpers for the local skeletal-animation catalog.
]]--

local M={}
local MAX_CATALOG_BYTES=33554432
local MAX_ENTRIES=10000
local MAX_SOURCE_CLIP_NAMES=4096

local function finite(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

local function integer(value,minimum)
    return finite(value) and value%1==0 and value>=minimum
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

local function validRelativePath(path,maximum)
    if not nonEmptyString(path,maximum) then return false end
    local normalized=path:gsub('\\','/')
    if normalized:sub(1,1)=='/' or normalized:match('^[%a]:') then return false end
    for segment in normalized:gmatch('[^/]+') do
        if segment=='.' or segment=='..' then return false end
    end
    return true
end

local function validate(data)
    if type(data)~='table' or data.schema~='mini-mbm-skeletal-catalog-1' or
            not nonEmptyString(data.sourcePackage,1024) or
            (data.sourceRoot~=nil and not nonEmptyString(data.sourceRoot,8192)) or
            not integer(data.sourceFileCount,1) then
        return false,'invalid_catalog_header'
    end
    local count=arrayCount(data.entries,MAX_ENTRIES)
    if not count or count==0 or count~=data.sourceFileCount then
        return false,'invalid_catalog_entries'
    end
    local totals=data.totals
    if type(totals)~='table' or not integer(totals.entryCount,0) or
            not integer(totals.motionCount,0) or not integer(totals.staticPoseCount,0) or
            not integer(totals.categorizedCount,0) or not integer(totals.uncategorizedCount,0) or
            totals.entryCount~=count or totals.motionCount+totals.staticPoseCount~=count or
            totals.categorizedCount+totals.uncategorizedCount~=count then
        return false,'invalid_catalog_totals'
    end

    local byId,sourcePaths,payloadFiles={}, {}, {}
    local motionCount,staticPoseCount,categorizedCount=0,0,0
    for _,entry in ipairs(data.entries) do
        if type(entry)~='table' or not nonEmptyString(entry.id,64) or
                #entry.id~=36 or
                entry.id:match('^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$')==nil or
                byId[entry.id] or not nonEmptyString(entry.name,2048) or
                not nonEmptyString(entry.description,4096) or type(entry.category)~='string' or
                (entry.kind~='motion' and entry.kind~='static_pose') or
                not validRelativePath(entry.sourceRelativePath,4096) or
                not entry.sourceRelativePath:lower():match('%.fbx$') or
                not integer(entry.sourceSizeBytes,1) or
                type(entry.sourceSha256)~='string' or #entry.sourceSha256~=64 or
                entry.sourceSha256:match('^[0-9a-fA-F]+$')==nil or
                entry.payloadFile~=('payload/'..entry.id..'.skeletal.lua') or
                not integer(entry.indexedFrames,1) or not nonEmptyString(entry.apiStatus,128) or
                type(entry.supportsInplace)~='boolean' or type(entry.loopable)~='boolean' or
                not finite(entry.catalogDurationSeconds) or entry.catalogDurationSeconds<0 or
                not integer(entry.defaultFrameLength,0) or
                not integer(entry.parameterCount,0) or type(entry.productCategory)~='string' then
            return false,'invalid_catalog_entry'
        end
        if sourcePaths[entry.sourceRelativePath] or payloadFiles[entry.payloadFile] then
            return false,'duplicate_catalog_path'
        end
        if entry.sourceClipNames~=nil then
            local sourceClipCount=arrayCount(entry.sourceClipNames,MAX_SOURCE_CLIP_NAMES)
            if sourceClipCount==nil then return false,'invalid_catalog_clip_names' end
            for _,clipName in ipairs(entry.sourceClipNames) do
                if not nonEmptyString(clipName,1024) then return false,'invalid_catalog_clip_names' end
            end
        end
        local parameterCount=arrayCount(entry.parameterDefaults,entry.parameterCount)
        if parameterCount==nil or parameterCount~=entry.parameterCount then
            return false,'invalid_catalog_parameters'
        end
        local parameterNames={}
        for _,parameter in ipairs(entry.parameterDefaults) do
            if type(parameter)~='table' or not nonEmptyString(parameter.name,1024) or
                    parameterNames[parameter.name] or not finite(parameter.default) then
                return false,'invalid_catalog_parameters'
            end
            parameterNames[parameter.name]=true
        end
        local options=entry.mixamoOptions
        if type(options)~='table' or not integer(options.modelId,0) or
                type(options.mirror)~='boolean' or type(options.inplace)~='boolean' or
                not finite(options.armSpace) or arrayCount(options.trim,2)~=2 or
                not finite(options.trim[1]) or not finite(options.trim[2]) then
            return false,'invalid_catalog_options'
        end
        if entry.kind=='static_pose' then
            local static=entry.staticInfo
            if type(static)~='table' or not integer(static.frames,1) or
                    not integer(static.curveCount,0) or not integer(static.movingCurveCount,0) or
                    static.movingCurveCount>static.curveCount or not finite(static.maxRange) or
                    static.maxRange<0 or type(static.reason)~='string' then
                return false,'invalid_static_pose_info'
            end
            staticPoseCount=staticPoseCount+1
        elseif entry.staticInfo~=nil then
            return false,'invalid_motion_static_info'
        else
            motionCount=motionCount+1
        end
        if entry.category~='' then categorizedCount=categorizedCount+1 end
        byId[entry.id]=entry
        sourcePaths[entry.sourceRelativePath]=true
        payloadFiles[entry.payloadFile]=true
    end
    if motionCount~=totals.motionCount or staticPoseCount~=totals.staticPoseCount or
            categorizedCount~=totals.categorizedCount then
        return false,'catalog_total_mismatch'
    end
    return true,nil
end

local function joinRoot(root,relativePath)
    if type(root)~='string' or root=='' then return nil end
    local cleanRoot=root:gsub('\\','/'):gsub('/+$','')
    if cleanRoot=='' then cleanRoot='/' end
    local cleanRelative=relativePath:gsub('\\','/')
    if cleanRoot=='/' then return '/'..cleanRelative end
    return cleanRoot..'/'..cleanRelative
end

local function fileExists(path)
    local file=io.open(path,'rb')
    if not file then return false end
    file:close()
    return true
end

local function lowercase(value)
    return type(value)=='string' and value:lower() or ''
end

function M.matchesQuery(entry,query,includeSourceClipNames)
    query=lowercase(query)
    if query=='' then return true end
    local searchable=lowercase(entry.name)..' '..lowercase(entry.description)..' '..
        lowercase(entry.category)..' '..lowercase(entry.sourceRelativePath)
    if includeSourceClipNames~=false then
        for _,clipName in ipairs(entry.sourceClipNames or {}) do
            searchable=searchable..' '..lowercase(clipName)
        end
    end
    return searchable:find(query,1,true)~=nil
end

local function pathFromRoot(root,relativePath)
    if type(root)~='string' or root=='' then return nil end
    return joinRoot(root,relativePath)
end

function M.validate(data)
    return validate(data)
end

function M.load(path,options)
    if type(path)~='string' or path=='' then return nil,'invalid_path' end
    local file,openError=io.open(path,'rb')
    if not file then return nil,openError or 'file_open_failed' end
    local size=file:seek('end') or 0
    file:close()
    if size<=0 or size>MAX_CATALOG_BYTES then return nil,'invalid_file_size' end
    local chunk,loadError=loadfile(path,'t',{})
    if not chunk then return nil,loadError or 'file_load_failed' end
    local ok,data=pcall(chunk)
    if not ok then return nil,'file_evaluation_failed' end
    local valid,errorCode=validate(data)
    if not valid then return nil,errorCode end
    local catalog={schema=data.schema,sourcePackage=data.sourcePackage,sourceRoot=data.sourceRoot,
        totals=data.totals,
        entries=data.entries,byId={}}
    for _,entry in ipairs(catalog.entries) do catalog.byId[entry.id]=entry end
    if type(options)=='table' and (options.sourceRoot or options.payloadRoot) then
        M.scanAvailability(catalog,options.sourceRoot,options.payloadRoot)
    end
    return catalog,nil
end

function M.scanAvailability(catalog,sourceRoot,payloadRoot)
    if type(catalog)~='table' or type(catalog.entries)~='table' then
        return nil,'invalid_catalog'
    end
    local counts={sourceAvailable=0,sourceMissing=0,payloadAvailable=0,payloadMissing=0}
    for _,entry in ipairs(catalog.entries) do
        entry.sourcePath=pathFromRoot(sourceRoot,entry.sourceRelativePath)
        entry.payloadPath=pathFromRoot(payloadRoot,entry.payloadFile)
        entry.sourceAvailable=entry.sourcePath and fileExists(entry.sourcePath) or nil
        entry.payloadAvailable=entry.payloadPath and fileExists(entry.payloadPath) or nil
        if sourceRoot and sourceRoot~='' then
            counts.sourceAvailable=counts.sourceAvailable+(entry.sourceAvailable and 1 or 0)
            counts.sourceMissing=counts.sourceMissing+(entry.sourceAvailable and 0 or 1)
        end
        if payloadRoot and payloadRoot~='' then
            counts.payloadAvailable=counts.payloadAvailable+(entry.payloadAvailable and 1 or 0)
            counts.payloadMissing=counts.payloadMissing+(entry.payloadAvailable and 0 or 1)
        end
    end
    return counts,nil
end

function M.getById(catalog,id)
    return catalog and catalog.byId and catalog.byId[id] or nil
end

function M.getCategories(catalog,kind)
    local found={}
    for _,entry in ipairs((catalog and catalog.entries) or {}) do
        if not kind or kind=='' or entry.kind==kind then found[entry.category]=true end
    end
    local categories={}
    for category in pairs(found) do categories[#categories+1]=category end
    table.sort(categories,function(a,b)
        if a=='' then return b~='' end
        if b=='' then return false end
        return a:lower()<b:lower()
    end)
    return categories
end

function M.displayCategory(entry,emptyLabel)
    if not entry or type(entry.category)~='string' or entry.category=='' then
        return emptyLabel or 'Sem categoria'
    end
    return entry.category
end

function M.filter(catalog,filter)
    local result={}
    filter=type(filter)=='table' and filter or {}
    local query=lowercase(filter.query)
    for _,entry in ipairs((catalog and catalog.entries) or {}) do
        local matchesKind=not filter.kind or filter.kind=='' or entry.kind==filter.kind
        local matchesCategory=filter.category==nil or entry.category==filter.category
        local matchesQuery=M.matchesQuery(entry,query,true)
        if matchesKind and matchesCategory and matchesQuery then
            result[#result+1]=entry
        end
    end
    return result
end

function M.getSourcePath(entry,sourceRoot)
    if type(entry)~='table' then return nil end
    return pathFromRoot(sourceRoot,entry.sourceRelativePath)
end

function M.getPayloadPath(entry,payloadRoot)
    if type(entry)~='table' then return nil end
    return pathFromRoot(payloadRoot,entry.payloadFile)
end

return M
