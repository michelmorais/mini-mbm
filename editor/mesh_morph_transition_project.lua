--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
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

   Versioned save data for the Mesh Morph Transition editor.
]]--

local M = {}
local ProjectIO = require 'editor_project_io'
local tVolumes = require 'mesh_morph_transition_volumes'
local tGuides = require 'mesh_morph_transition_guides'
local MAX_PROJECT_BYTES = 4 * 1024 * 1024
local MAX_REGION_POINTS = 10000
local MAX_VOLUME_PAIRS = tVolumes.MAX_VOLUME_PAIRS

local function finite(value)
    return type(value) == 'number' and value == value and
        value ~= math.huge and value ~= -math.huge
end

local function checkPath(value, name)
    assert(type(value) == 'string' and #value <= 4096 and not value:find('%z'),
        name .. ': invalid path')
end

local function checkRegion(region, name)
    assert(type(region) == 'table' and type(region.closed) == 'boolean' and
        type(region.points) == 'table', name .. ': invalid region')
    assert(#region.points <= MAX_REGION_POINTS, name .. ': too many region points')
    local count = 0
    for key in pairs(region.points) do
        assert(type(key) == 'number' and key >= 1 and key % 1 == 0 and
            key <= #region.points, name .. ': points must be a dense array')
        count = count + 1
    end
    assert(count == #region.points, name .. ': points must be a dense array')
    for index, point in ipairs(region.points) do
        assert(type(point) == 'table' and finite(point.index) and point.index >= 1 and
            point.index % 1 == 0, name .. '.points[' .. index .. ']: invalid vertex index')
        if point.offset ~= nil then
            assert(type(point.offset) == 'table' and finite(point.offset.x) and
                finite(point.offset.y) and finite(point.offset.z),
                name .. '.points[' .. index .. ']: invalid offset')
        end
    end
end

local function checkVector(vector,name,positive)
    assert(type(vector)=='table',name..': invalid vector')
    for _,axis in ipairs({'x','y','z'}) do
        assert(finite(vector[axis]),name..'.'..axis..': invalid number')
        if positive then assert(vector[axis]>0,name..'.'..axis..': must be positive') end
    end
    for key in pairs(vector) do
        assert(key=='x' or key=='y' or key=='z',name..': unknown field '..tostring(key))
    end
end

local function checkVolumeBox(box,name)
    assert(type(box)=='table',name..': invalid box')
    checkVector(box.center,name..'.center',false)
    checkVector(box.size,name..'.size',true)
    checkVector(box.rotation,name..'.rotation',false)
    for key in pairs(box) do
        assert(key=='center' or key=='size' or key=='rotation',
            name..': unknown field '..tostring(key))
    end
end

local function checkVolumePairs(volumePairs)
    assert(type(volumePairs)=='table','volumePairs: invalid list')
    assert(#volumePairs<=MAX_VOLUME_PAIRS,'volumePairs: too many pairs')
    local count,names=0,{}
    for key in pairs(volumePairs) do
        assert(type(key)=='number' and key>=1 and key%1==0 and key<=#volumePairs,
            'volumePairs: list must be dense')
        count=count+1
    end
    assert(count==#volumePairs,'volumePairs: list must be dense')
    for index,pair in ipairs(volumePairs) do
        assert(type(pair)=='table' and type(pair.name)=='string' and
            #pair.name>0 and #pair.name<=64 and not pair.name:find('%z'),
            'volumePairs['..index..']: invalid name')
        assert(not names[pair.name],'volumePairs['..index..']: duplicate name')
        names[pair.name]=true
        checkVolumeBox(pair.source,'volumePairs['..index..'].source')
        checkVolumeBox(pair.destination,'volumePairs['..index..'].destination')
        for key in pairs(pair) do
            assert(key=='name' or key=='source' or key=='destination',
                'volumePairs['..index..']: unknown field '..tostring(key))
        end
    end
end

local function checkGuideSide(side,name)
    assert(type(side)=='table',name..': invalid guide')
    checkVolumeBox(side.box,name..'.box')
    assert(type(side.enabled)=='boolean',name..'.enabled: invalid flag')
    checkVector(side.direction,name..'.direction',false)
    assert(side.direction.x*side.direction.x+side.direction.y*side.direction.y+
        side.direction.z*side.direction.z>1e-12,name..'.direction: cannot be zero')
    assert(type(side.useDesiredDisplacement)=='boolean',
        name..'.useDesiredDisplacement: invalid flag')
    assert(finite(side.desiredDistance) and side.desiredDistance>=0,
        name..'.desiredDistance: must be finite and non-negative')
    assert(finite(side.strength) and side.strength>=0 and side.strength<=1,
        name..'.strength: must be between 0 and 1')
    assert(finite(side.falloff) and side.falloff>=0 and side.falloff<=1,
        name..'.falloff: must be between 0 and 1')
    for key in pairs(side) do
        assert(key=='box' or key=='enabled' or key=='direction' or
            key=='useDesiredDisplacement' or key=='desiredDistance' or
            key=='strength' or key=='falloff',name..': unknown field '..tostring(key))
    end
end

local function checkGuidePairs(guidePairs)
    assert(type(guidePairs)=='table','guidePairs: invalid list')
    assert(#guidePairs<=tGuides.MAX_GUIDE_PAIRS,'guidePairs: too many pairs')
    local count,names=0,{}
    for key in pairs(guidePairs) do
        assert(type(key)=='number' and key>=1 and key%1==0 and key<=#guidePairs,
            'guidePairs: list must be dense')
        count=count+1
    end
    assert(count==#guidePairs,'guidePairs: list must be dense')
    for index,pair in ipairs(guidePairs) do
        assert(type(pair)=='table' and type(pair.name)=='string' and
            #pair.name>0 and #pair.name<=64 and not pair.name:find('%z'),
            'guidePairs['..index..']: invalid name')
        assert(not names[pair.name],'guidePairs['..index..']: duplicate name')
        names[pair.name]=true
        checkGuideSide(pair.source,'guidePairs['..index..'].source')
        checkGuideSide(pair.destination,'guidePairs['..index..'].destination')
        for key in pairs(pair) do
            assert(key=='name' or key=='source' or key=='destination',
                'guidePairs['..index..']: unknown field '..tostring(key))
        end
    end
end

function M.defaults()
    return {
        version = 9,
        language = 'en', workspace = 'source',
        sourcePath = '', destinationPath = '',
        forwardCarrierPath = '', reverseCarrierPath = '', runtimeOutputPath = '',
        runtimeDestinationOutputPath = '',
        runtimeOutputCurrent = false,
        sourceSubset = 1, destinationSubset = 1,
        animationName = '', sourceHandoffTime = 0, destinationStartTime = 0,
        useRegions = false,
        sourceRegion = {closed = false, points = {}},
        destinationRegion = {closed = false, points = {}},
        limitDistance = false, maxDistance = 1,
        targetName = 'morph_to_destination', reverseTargetName = 'morph_to_source',
        useAnimationPose = true, timelineAnimateClips = false,
        timelineDuration = 2,
        bakeAtlasesOnSave = false, sourceAtlasPath = '', destinationAtlasPath = '',
        sourceTexturePath = '', destinationTexturePath = '',
        sourceAtlasBaked = false, destinationAtlasBaked = false,
        volumePairs = {}, activeVolumePair = 1,
        volumeConstraintsEnabled = true,
        guidePairs = {}, activeGuidePair = 1,
        transitionProgress = 0.5, sourceMorphPreviewProgress = 0,
        destinationMorphPreviewProgress = 1,
        camera = {fx = 0, fy = 0, fz = 0, distance = 10, azimuth = 0.45, elevation = 0.22},
        light = {
            enabled = true,
            ambientColor = {r = 0.2, g = 0.2, b = 0.2, a = 1},
            directionalColor = {r = 1, g = 1, b = 1, a = 1},
            directionalDirection = {x = -0.373, y = -0.635, z = -0.677}
        }
    }
end

local function checkShape(value, reference, name)
    assert(type(value) == type(reference), name .. ': invalid type')
    if type(reference) == 'number' then
        assert(finite(value), name .. ': invalid number')
    elseif type(reference) == 'string' then
        assert(#value <= 4096 and not value:find('%z'), name .. ': invalid text')
    elseif type(reference) == 'table' then
        if name:match('%.points$') or name=='project.volumePairs' or
                name=='project.guidePairs' then return end
        for key, expected in pairs(reference) do
            assert(value[key] ~= nil, name .. '.' .. key .. ': missing value')
            checkShape(value[key], expected, name .. '.' .. key)
        end
        for key in pairs(value) do
            assert(reference[key] ~= nil, name .. ': unknown field ' .. tostring(key))
        end
    end
end

function M.validate(project)
    checkShape(project, M.defaults(), 'project')
    assert(project.version == M.defaults().version, 'Unsupported mesh morph project version')
    assert(project.language == 'en' or project.language == 'pt_br', 'Invalid project language')
    assert(project.workspace == 'source' or project.workspace == 'destination' or
        project.workspace == 'atlas' or project.workspace == 'morph' or
        project.workspace == 'compare', 'Invalid project workspace')
    checkPath(project.sourcePath, 'sourcePath')
    checkPath(project.destinationPath, 'destinationPath')
    checkPath(project.forwardCarrierPath, 'forwardCarrierPath')
    checkPath(project.reverseCarrierPath, 'reverseCarrierPath')
    checkPath(project.runtimeOutputPath, 'runtimeOutputPath')
    checkPath(project.runtimeDestinationOutputPath, 'runtimeDestinationOutputPath')
    checkPath(project.sourceAtlasPath, 'sourceAtlasPath')
    checkPath(project.destinationAtlasPath, 'destinationAtlasPath')
    checkPath(project.sourceTexturePath, 'sourceTexturePath')
    checkPath(project.destinationTexturePath, 'destinationTexturePath')
    assert(project.sourcePath ~= '' and project.destinationPath ~= '',
        'A project requires both source and destination meshes')
    assert(project.sourceSubset >= 1 and project.sourceSubset % 1 == 0 and
        project.destinationSubset >= 1 and project.destinationSubset % 1 == 0,
        'Invalid subset selection')
    assert(#project.animationName <= 255, 'Animation name is too long')
    assert(project.sourceHandoffTime >= 0 and project.destinationStartTime >= 0,
        'Animation times cannot be negative')
    assert(project.maxDistance >= 0, 'Maximum projection distance cannot be negative')
    assert(#project.targetName > 0 and #project.targetName < 32 and
        #project.reverseTargetName > 0 and #project.reverseTargetName < 32,
        'Morph target names must contain 1..31 bytes')
    assert(project.timelineDuration >= 0.5 and project.timelineDuration <= 10,
        'Timeline duration must be between 0.5 and 10 seconds')
    assert(project.transitionProgress >= 0 and project.transitionProgress <= 1 and
        project.sourceMorphPreviewProgress >= 0 and project.sourceMorphPreviewProgress <= 1 and
        project.destinationMorphPreviewProgress >= 0 and
        project.destinationMorphPreviewProgress <= 1,
        'Transition preview progress must be between 0 and 1')
    assert(project.camera.distance > 0 and math.abs(project.camera.elevation) < math.pi / 2,
        'Invalid camera')
    local light=project.light
    assert(type(light.enabled)=='boolean','Invalid light enabled state')
    local direction=light.directionalDirection
    assert(direction.x*direction.x+direction.y*direction.y+direction.z*direction.z>0.000001,
        'Directional light direction cannot be zero')
    checkRegion(project.sourceRegion, 'sourceRegion')
    checkRegion(project.destinationRegion, 'destinationRegion')
    checkVolumePairs(project.volumePairs)
    assert(project.activeVolumePair>=1 and project.activeVolumePair%1==0 and
        project.activeVolumePair<=math.max(1,#project.volumePairs),
        'Invalid active volume pair')
    checkGuidePairs(project.guidePairs)
    assert(project.activeGuidePair>=1 and project.activeGuidePair%1==0 and
        project.activeGuidePair<=math.max(1,#project.guidePairs),
        'Invalid active guide pair')
    return project
end

local function serialize(value)
    local kind = type(value)
    if kind == 'string' then return string.format('%q', value) end
    if kind == 'number' then
        return (string.format('%.17g', value):gsub(',', '.'))
    end
    if kind ~= 'table' then return tostring(value) end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) < type(b)
    end)
    local output = {'{'}
    for _, key in ipairs(keys) do
        output[#output + 1] = '[' .. serialize(key) .. ']=' .. serialize(value[key]) .. ','
    end
    output[#output + 1] = '}'
    return table.concat(output, '\n')
end

local function serializeWithNumericCLocale(value)
    return ProjectIO.withNumericLocale(serialize, value)
end

local function directory(path)
    return path:match('^(.*[/\\])') or './'
end

local function absolute(path, base)
    if path:match('^[/\\]') or path:match('^%a:') then return path end
    return base .. path
end

local function relative(path, base)
    if path:sub(1, #base) == base then return path:sub(#base + 1) end
    return path
end

local function publish(stage, path)
    local ok, err = os.rename(stage, path)
    if ok then return end
    local existing = io.open(path, 'rb')
    if not existing then error(err) end
    existing:close()
    local backup = path .. '.bak'
    os.remove(backup)
    assert(os.rename(path, backup))
    local replaced, replaceError = os.rename(stage, path)
    if not replaced then
        local restored, restoreError = os.rename(backup, path)
        assert(restored, 'Restore failed: ' .. tostring(restoreError))
        error(replaceError)
    end
    os.remove(backup)
end

local function fileExists(path)
    local file = io.open(path, 'rb')
    if file then
        file:close()
        return true
    end
    return os.rename(path, path) == true
end

local function uniqueSibling(path, tag)
    local folder, fileName = path:match('^(.*[/\\])([^/\\]+)$')
    fileName = fileName or path
    local stem, extension = fileName:match('^(.*)(%.[^.]*)$')
    stem = stem or fileName
    extension = extension or ''
    local token = string.format('%d-%06d', os.time(), math.random(0, 999999))
    return (folder or '') .. stem .. '.mmtp-' .. tag .. '-' .. token .. extension
end

function M.stagingPath(path)
    return uniqueSibling(path, 'stage')
end

function M.publishPair(firstStage, firstPath, secondStage, secondPath)
    assert(firstPath ~= secondPath, 'Runtime output paths must be distinct')
    local firstBackup = uniqueSibling(firstPath, 'backup')
    local secondBackup = uniqueSibling(secondPath, 'backup')
    local hadFirst = fileExists(firstPath)
    local hadSecond = fileExists(secondPath)
    local backedFirst, backedSecond, installedFirst, installedSecond = false, false, false, false

    local function rollback()
        if installedSecond then os.remove(secondPath) end
        if installedFirst then os.remove(firstPath) end
        if backedSecond then
            local restored, err = os.rename(secondBackup, secondPath)
            assert(restored, 'Could not restore second runtime output: ' .. tostring(err))
        end
        if backedFirst then
            local restored, err = os.rename(firstBackup, firstPath)
            assert(restored, 'Could not restore first runtime output: ' .. tostring(err))
        end
    end

    if hadFirst then
        local moved, err = os.rename(firstPath, firstBackup)
        if not moved then error(err or 'Could not back up first runtime output') end
        backedFirst = true
    end
    if hadSecond then
        local moved, err = os.rename(secondPath, secondBackup)
        if not moved then
            rollback()
            error(err or 'Could not back up second runtime output')
        end
        backedSecond = true
    end

    local installed, err = os.rename(firstStage, firstPath)
    if not installed then
        rollback()
        error(err or 'Could not publish first runtime output')
    end
    installedFirst = true

    installed, err = os.rename(secondStage, secondPath)
    if not installed then
        rollback()
        error(err or 'Could not publish second runtime output')
    end
    installedSecond = true

    if backedFirst then os.remove(firstBackup) end
    if backedSecond then os.remove(secondBackup) end
end

function M.suggestedPath(source, destination)
    local folder, sourceName = source:match('^(.*[/\\])([^/\\]+)$')
    sourceName = sourceName or source
    local destinationName = destination:match('[^/\\]+$') or destination
    local sourceStem = sourceName:match('^(.+)%.[^.]+$') or sourceName
    local destinationStem = destinationName:match('^(.+)%.[^.]+$') or destinationName
    return (folder or '') .. sourceStem .. '_to_' .. destinationStem .. '.mmtp'
end

local function suggestedMeshOutputPath(path, suffix)
    local folder, fileName = path:match('^(.*[/\\])([^/\\]+)$')
    fileName = fileName or path
    local stem = fileName:match('^(.+)%.%w+$') or fileName
    return (folder or '') .. stem .. suffix .. '.msh'
end

function M.suggestedRuntimePaths(source, destination)
    return suggestedMeshOutputPath(source, '-origin'),
        suggestedMeshOutputPath(destination, '-destination')
end

function M.suggestedPreviewPath(originPath, destinationPath)
    local folder, originName = originPath:match('^(.*[/\\])([^/\\]+)$')
    originName = originName or originPath
    local _, destinationName = destinationPath:match('^(.*[/\\])([^/\\]+)$')
    destinationName = destinationName or destinationPath
    local originStem = originName:match('^(.+)%.%w+$') or originName
    local destinationStem = destinationName:match('^(.+)%.%w+$') or destinationName
    return (folder or '') .. originStem .. '_to_' .. destinationStem .. '_preview.lua'
end

function M.suggestedAtlasPaths(projectPath)
    local stem = projectPath:gsub('%.[^./\\]+$', '')
    return stem .. '_source_atlas.png', stem .. '_destination_atlas.png'
end

function M.save(path, project)
    M.validate(project)
    local data = {}
    for key, value in pairs(project) do data[key] = value end
    data.sourcePath = relative(data.sourcePath, directory(path))
    data.destinationPath = relative(data.destinationPath, directory(path))
    if data.forwardCarrierPath ~= '' then
        data.forwardCarrierPath = relative(data.forwardCarrierPath, directory(path))
    end
    if data.reverseCarrierPath ~= '' then
        data.reverseCarrierPath = relative(data.reverseCarrierPath, directory(path))
    end
    if data.runtimeOutputPath ~= '' then
        data.runtimeOutputPath = relative(data.runtimeOutputPath, directory(path))
    end
    if data.runtimeDestinationOutputPath ~= '' then
        data.runtimeDestinationOutputPath = relative(data.runtimeDestinationOutputPath, directory(path))
    end
    if data.sourceAtlasPath ~= '' then
        data.sourceAtlasPath = relative(data.sourceAtlasPath, directory(path))
    end
    if data.destinationAtlasPath ~= '' then
        data.destinationAtlasPath = relative(data.destinationAtlasPath, directory(path))
    end
    if data.sourceTexturePath ~= '' then
        data.sourceTexturePath = relative(data.sourceTexturePath, directory(path))
    end
    if data.destinationTexturePath ~= '' then
        data.destinationTexturePath = relative(data.destinationTexturePath, directory(path))
    end
    local serialized = serializeWithNumericCLocale(data)
    local stage = path .. '.tmp'
    local file, err = io.open(stage, 'wb')
    assert(file, err)
    local wrote, writeError = file:write('return ', serialized, '\n')
    local closed, closeError = file:close()
    if not wrote or not closed then
        os.remove(stage)
        error(writeError or closeError)
    end
    publish(stage, path)
end

function M.load(path)
    local file, err = io.open(path, 'rb')
    assert(file, err)
    local source = file:read(MAX_PROJECT_BYTES + 1) or ''
    file:close()
    assert(#source <= MAX_PROJECT_BYTES, 'Project is too large')
    local chunk = assert(ProjectIO.loadSource(source, '@' .. path, 't', {}))
    local thread = coroutine.create(chunk)
    debug.sethook(thread, function() error('Project instruction limit exceeded') end, '', 1000000)
    local ok, project = coroutine.resume(thread)
    debug.sethook(thread)
    assert(ok, project)
    assert(type(project) == 'table', 'Invalid mesh morph project')
    if project.version == 7 then
        project.version = 8
        project.sourceTexturePath = project.sourceTexturePath or ''
        project.destinationTexturePath = project.destinationTexturePath or ''
    end
    if project.version==8 then
        project.version=9
        project.volumeConstraintsEnabled=true
        project.guidePairs={}
        project.activeGuidePair=1
    end
    assert(project.version == M.defaults().version, 'Unsupported mesh morph project version')
    M.validate(project)
    local base = directory(path)
    project.sourcePath = absolute(project.sourcePath, base)
    project.destinationPath = absolute(project.destinationPath, base)
    if project.forwardCarrierPath ~= '' then
        project.forwardCarrierPath = absolute(project.forwardCarrierPath, base)
    end
    if project.reverseCarrierPath ~= '' then
        project.reverseCarrierPath = absolute(project.reverseCarrierPath, base)
    end
    if project.runtimeOutputPath ~= '' then
        project.runtimeOutputPath = absolute(project.runtimeOutputPath, base)
    end
    if project.runtimeDestinationOutputPath ~= '' then
        project.runtimeDestinationOutputPath = absolute(project.runtimeDestinationOutputPath, base)
    end
    if project.sourceAtlasPath ~= '' then
        project.sourceAtlasPath = absolute(project.sourceAtlasPath, base)
    end
    if project.destinationAtlasPath ~= '' then
        project.destinationAtlasPath = absolute(project.destinationAtlasPath, base)
    end
    if project.sourceTexturePath ~= '' then
        project.sourceTexturePath = absolute(project.sourceTexturePath, base)
    end
    if project.destinationTexturePath ~= '' then
        project.destinationTexturePath = absolute(project.destinationTexturePath, base)
    end
    return project
end

return ProjectIO.wrap(M, {'save', 'load'})
