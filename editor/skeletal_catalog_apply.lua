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

   Catalog browser and staged application workflow for skeletal animation payloads.
]]--

local Catalog = require 'skeletal_animation_catalog'
local Source = require 'skeletal_animation_source'
local AnimationImport = require 'skeletal_animation_import'
local BoneMapper = require 'skeletal_bone_mapper'
local CatalogParameters = require 'skeletal_catalog_parameters'

local M = {}
local PAGE_SIZE = 24
local CATALOG_FIELD_WIDTH = 300
local ENTRY_LIST_WIDTH = 680
local CATALOG_INPUT_MODE_CUSTOM = 1
local CATALOG_INPUT_MODE_PACKAGE = 2
local EXTRACTION_POLL_INTERVAL = 0.15
local CATALOG_BUILD_POLL_INTERVAL = 0.2

local function pathDirectory(path)
    if type(path) ~= 'string' then return nil end
    local directory = path:match('^(.*)[/\\]')
    if directory == '' and path:sub(1, 1) == '/' then return '/' end
    return directory
end

local function joinPath(root, relative)
    local cleanRoot = tostring(root or ''):gsub('\\', '/')
    local cleanRelative = tostring(relative or ''):gsub('\\', '/'):gsub('^/+', '')
    if cleanRoot == '' or cleanRoot == '.' then return cleanRelative end
    if cleanRoot == '/' then return '/' .. cleanRelative end
    return cleanRoot:gsub('/+$', '') .. '/' .. cleanRelative
end

local function fileSize(path)
    local file = io.open(path or '', 'rb')
    if not file then return 0 end
    local size = file:seek('end') or 0
    file:close()
    return size
end

local function detectSourceRoot(catalog, catalogDirectory)
    local parent = pathDirectory(catalogDirectory) or '.'
    local candidates, seen = {}, {}
    local function add(path)
        if type(path) == 'string' and path ~= '' and not seen[path] then
            seen[path] = true
            candidates[#candidates + 1] = path
        end
    end
    add(catalog.sourceRoot)
    add(catalogDirectory)
    if type(catalog.sourcePackage) == 'string' and catalog.sourcePackage ~= '' then
        add(joinPath(catalogDirectory, catalog.sourcePackage))
        add(joinPath(parent, catalog.sourcePackage))
    end
    add(parent)
    local probeCount = math.min(#catalog.entries, 16)
    for _, root in ipairs(candidates) do
        for index = 1, probeCount do
            local entry = catalog.entries[index]
            if fileSize(joinPath(root, entry.sourceRelativePath)) > 0 then return root end
        end
    end
    return catalogDirectory
end

local function releaseActivePreview(state, context)
    if not state.activePreviewClipName then return false end
    local preview = context.editor.preview
    if preview then
        context.safeCall(function()
            return context.meshDebug:clearSkeletalAnimationPreview(preview)
        end)
    end
    state.activePreviewClipName = nil
    return true
end

local function clearCandidateData(state, keepSourceData)
    state.candidate = nil
    if not keepSourceData then
        state.sourceData = nil
        state.sourceDataId = nil
    end
    state.previewError = nil
    state.previewReady = false
end

local function resetManualMap(state)
    state.manualMap = BoneMapper.newState()
    state.manualMapSourceId = nil
    state.manualMapOpen = false
end

local function resetGlobalControls(state)
    state.overdriveValue = 50
    state.armSpaceValue = CatalogParameters.ARM_SPACE_NEUTRAL
    state.elbowValue = CatalogParameters.JOINT_NEUTRAL
    state.hipValue = CatalogParameters.JOINT_NEUTRAL
    state.kneeValue = CatalogParameters.JOINT_NEUTRAL
end

local function rebuildCategories(state, lang)
    state.categories = state.catalog and Catalog.getCategories(state.catalog,
        state.kindFilter ~= 'all' and state.kindFilter or nil) or {}
    state.categoryItems = {lang.L('swl_catalog_apply_all_categories')}
    for _, category in ipairs(state.categories) do
        state.categoryItems[#state.categoryItems + 1] = category == '' and
            lang.L('swl_catalog_apply_uncategorized') or category
    end
    state.categoryIndex = 1
    state.categoryValue = nil
end

local function rebuildFilter(state)
    if not state.catalog then
        state.filtered = {}
        state.page = 1
        return
    end
    state.filtered = Catalog.filter(state.catalog, {
        kind = state.kindFilter ~= 'all' and state.kindFilter or nil,
        category = state.categoryValue,
        query = state.query,
    })
    table.sort(state.filtered, function(a, b)
        local first = a.name:lower()
        local second = b.name:lower()
        if first == second then return a.id < b.id end
        return first < second
    end)
    local pageCount = math.max(1, math.ceil(#state.filtered / PAGE_SIZE))
    state.page = math.max(1, math.min(state.page or 1, pageCount))
end

local function extractionState()
    return {selected = {}, selectedCount = 0, status = 'idle', queue = {}, nextIndex = 1,
        total = 0, completed = 0, failed = 0, currentEntry = nil, job = nil,
        lastErrorName = '', lastError = '', lastPollAt = 0}
end

local function catalogCreationState()
    return {open = false, modeIndex = CATALOG_INPUT_MODE_CUSTOM, fileModeIndex = 1,
        packageRoot = '', sourceRoot = '',
        metadataRoot = '', fbxFiles = {}, verifySha256 = false,
        status = 'idle', statusMessage = '',
        previewPath = '', statusPath = '', logPath = '', cancelPath = '', lastPollAt = 0,
        progressCurrent = 0, progressTotal = 0, progressName = '',
        entryCount = 0, motionCount = 0, staticPoseCount = 0, categorizedCount = 0,
        metadataMatched = 0, hasMetadataCsv = false, hasParametersCsv = false,
        hasChecksumCsv = false, hasStaticCsv = false, categoryRules = {},
        categoryMatchCounts = {}, previewCatalog = nil, baseCategories = {}}
end

local function scanAvailability(state)
    local counts = Catalog.scanAvailability(state.catalog, state.sourceRoot, state.payloadRoot)
    if not counts then return false end
    state.sourceCounts = {available = counts.sourceAvailable, missing = counts.sourceMissing}
    state.payloadCounts = {available = counts.payloadAvailable, missing = counts.payloadMissing}
    for id in pairs(state.extraction.selected) do
        local entry = state.catalog.byId[id]
        if not entry or entry.payloadAvailable then
            state.extraction.selected[id] = nil
            state.extraction.selectedCount = math.max(0, state.extraction.selectedCount - 1)
        end
    end
    return true
end

local function cancelExtractionState(state)
    local extraction = state.extraction
    if not extraction then return end
    if extraction.job and extraction.job.status == 'running' then
        pcall(function() extraction.job:cancel() end)
    end
    extraction.job = nil
    extraction.currentEntry = nil
    extraction.queue = {}
    extraction.status = 'canceled'
end

local function loadSourceData(state, entry, context)
    if state.sourceDataId == entry.id and state.sourceData then return state.sourceData end
    state.sourceData = nil
    state.sourceDataId = nil
    local path = Catalog.getPayloadPath(entry, state.payloadRoot)
    if not path or entry.payloadAvailable ~= true then return nil, 'payload_missing' end
    local ok, data, errorCode = context.safeCall(function()
        return Source.loadImportData(path)
    end)
    if not ok then return nil, 'payload_read_failed' end
    if not data then return nil, errorCode or 'payload_invalid' end
    state.sourceData = data
    state.sourceDataId = entry.id
    if type(entry.sourceClipNames) ~= 'table' or #entry.sourceClipNames == 0 then
        entry.sourceClipNames = {}
        for _, clip in ipairs(data.clips) do
            entry.sourceClipNames[#entry.sourceClipNames + 1] = clip.name
        end
        rebuildFilter(state)
    end
    return data
end

local function buildMapping(state, entry, sourceData, context)
    local editor = context.editor
    if not editor.bindReport or editor.bindReport.valid ~= true then
        return nil, 'target_skeleton_invalid'
    end
    if state.mappingMode == 'manual' and not state.mappingDefinition then
        return nil, 'saved_map_missing'
    end
    if state.mappingMode == 'manual' then
        return AnimationImport.analyzeMapped(editor.bindReport, sourceData.sourceReport,
            state.mappingDefinition)
    end
    if state.mappingMode == 'automatic' then
        return AnimationImport.analyze(editor.bindReport, sourceData.sourceReport)
    end
    local definition, _, suggestError = AnimationImport.suggestMapByName(
        editor.bindReport, sourceData.sourceReport, editor.fileName or '',
        Catalog.getPayloadPath(entry, state.payloadRoot) or '')
    if not definition then return nil, suggestError or 'suggestion_failed' end
    return AnimationImport.analyzeMapped(editor.bindReport, sourceData.sourceReport, definition)
end

local function updateCandidateParameters(state, candidate)
    local payload, duration, parameterInfo, parameterError = CatalogParameters.apply(
        candidate.basePayload, candidate.analysis, candidate.baseClip.duration,
        state.overdriveValue, state.armSpaceValue, state.elbowValue,
        state.hipValue, state.kneeValue)
    if not payload then return false, parameterError or 'parameter_apply_failed' end
    local clip = {}
    for key, value in pairs(candidate.baseClip) do clip[key] = value end
    clip.duration = duration
    candidate.payload = payload
    candidate.clip = clip
    candidate.parameterInfo = parameterInfo
    return true
end

local function candidateFor(state, entry, context)
    local sourceData, sourceError = loadSourceData(state, entry, context)
    if not sourceData then return nil, sourceError end
    local source = sourceData.source
    local angles = type(source) == 'table' and source.postProcessAngles or nil
    if type(source) ~= 'table' or source.postProcess ~= true or type(angles) ~= 'table' or
            math.abs((tonumber(angles[1]) or 0) + 90) > 0.001 or
            math.abs(tonumber(angles[2]) or 0) > 0.001 or
            math.abs(tonumber(angles[3]) or 0) > 0.001 then
        return nil, 'source_axis_not_processed'
    end
    if type(sourceData.clips) ~= 'table' or #sourceData.clips == 0 then
        return nil, 'payload_has_no_clips'
    end
    state.clipIndex = math.max(1, math.min(state.clipIndex or 1, #sourceData.clips))
    local clip = sourceData.clips[state.clipIndex]
    local analysis, mappingError = buildMapping(state, entry, sourceData, context)
    if not analysis then return nil, mappingError or 'mapping_failed' end
    -- Blender extraction has converted the complete source skeleton and every animation track
    -- into the engine axis convention. Do not rotate only the retargeted root.
    local payload, payloadError = AnimationImport.buildPayload(analysis, clip, false)
    if not payload then return nil, payloadError or 'retarget_failed' end
    local candidate = {
        entry = entry,
        baseClip = clip,
        basePayload = payload,
        analysis = analysis,
        previewClipName = '__catalog_preview_' .. entry.id:sub(1, 8) .. '_' ..
            tostring(state.clipIndex),
    }
    local adjusted, parameterError = updateCandidateParameters(state, candidate)
    if not adjusted then return nil, parameterError end
    return candidate
end

local function previewCandidate(state, context, candidate)
    releaseActivePreview(state, context)
    local preview = context.editor.preview
    if not preview then return false, 'preview_mesh_missing' end
    local previewOk, loadedPreview = context.safeCall(function()
        return context.meshDebug:loadSkeletalAnimationPreview(preview,
            candidate.previewClipName, candidate.clip.duration,
            candidate.entry.kind == 'motion' and candidate.entry.loopable == true,
            candidate.payload)
    end)
    if not previewOk or not loadedPreview then return false, 'preview_mesh_apply_failed' end
    state.activePreviewClipName = candidate.previewClipName
    local playOk, playing = context.safeCall(function()
        return preview:playSkeletalAnimation(candidate.previewClipName)
    end)
    if not playOk or not playing then
        releaseActivePreview(state, context)
        return false, 'preview_clip_start_failed'
    end
    context.refreshPreview()
    return true
end

function M.newState()
    return {
        catalog = nil,
        catalogPath = '',
        defaultSourceRoot = '',
        sourceRoot = '',
        sourceRootOverride = false,
        sourceCounts = {available = 0, missing = 0},
        defaultPayloadRoot = '',
        payloadRoot = '',
        payloadRootOverride = false,
        kindFilter = 'all',
        kindIndex = 1,
        categoryValue = nil,
        categoryIndex = 1,
        categories = {},
        categoryItems = {},
        query = '',
        filtered = {},
        page = 1,
        pageSize = PAGE_SIZE,
        selectedEntryId = nil,
        selectedName = '',
        overdriveValue = 50,
        armSpaceValue = CatalogParameters.ARM_SPACE_NEUTRAL,
        elbowValue = CatalogParameters.JOINT_NEUTRAL,
        hipValue = CatalogParameters.JOINT_NEUTRAL,
        kneeValue = CatalogParameters.JOINT_NEUTRAL,
        keepGlobalControls = false,
        mappingMode = 'suggest_by_name',
        mappingIndex = 2,
        mappingPath = '',
        mappingDefinition = nil,
        manualMap = BoneMapper.newState(),
        manualMapSourceId = nil,
        manualMapOpen = false,
        clipIndex = 1,
        candidate = nil,
        sourceData = nil,
        sourceDataId = nil,
        activePreviewClipName = nil,
        previewError = nil,
        previewReady = false,
        targetReady = false,
        extraction = extractionState(),
        catalogCreation = catalogCreationState(),
    }
end

function M.loadCatalog(state, path, payloadRoot, context)
    if type(path) ~= 'string' or path == '' then return false, 'invalid_catalog_path' end
    local catalogDirectory = pathDirectory(path) or '.'
    payloadRoot = payloadRoot or catalogDirectory
    local catalog, loadError = Catalog.load(path)
    if not catalog then return false, loadError or 'catalog_load_failed' end
    if state.extraction and state.extraction.status == 'running' then
        cancelExtractionState(state)
    end
    if state.activePreviewClipName then M.cancelPreview(state, context) end
    local defaultSourceRoot = detectSourceRoot(catalog, catalogDirectory)
    state.catalog = catalog
    state.catalogPath = path
    state.defaultSourceRoot = defaultSourceRoot
    state.sourceRoot = defaultSourceRoot
    state.sourceRootOverride = false
    state.defaultPayloadRoot = catalogDirectory
    state.payloadRoot = payloadRoot
    state.payloadRootOverride = payloadRoot ~= catalogDirectory
    state.extraction = extractionState()
    state.kindFilter = 'all'
    state.kindIndex = 1
    state.query = ''
    state.page = 1
    state.selectedEntryId = nil
    state.selectedName = ''
    state.mappingDefinition = nil
    state.mappingPath = ''
    state.mappingMode = 'suggest_by_name'
    state.mappingIndex = 2
    state.loadError = nil
    clearCandidateData(state)
    resetManualMap(state)
    scanAvailability(state)
    rebuildCategories(state, context.lang)
    rebuildFilter(state)
    return true
end

function M.setPayloadRoot(state, path, context)
    if not state.catalog or state.extraction.status == 'running' or
            type(path) ~= 'string' or path == '' then return false end
    local selectedEntry = state.catalog.byId[state.selectedEntryId]
    releaseActivePreview(state, context)
    clearCandidateData(state)
    state.sourceData = nil
    state.sourceDataId = nil
    resetManualMap(state)
    state.payloadRoot = path
    state.payloadRootOverride = path ~= state.defaultPayloadRoot
    scanAvailability(state)
    state.page = 1
    rebuildFilter(state)
    if selectedEntry then
        if selectedEntry.payloadAvailable then
            M.refreshSelected(state, context)
        else
            state.previewError = 'payload_missing'
        end
    end
    return true
end

function M.setSourceRoot(state, path)
    if not state.catalog or state.extraction.status == 'running' or
            type(path) ~= 'string' or path == '' then return false end
    state.sourceRoot = path
    state.sourceRootOverride = path ~= state.defaultSourceRoot
    return scanAvailability(state)
end

local function catalogGeneratorScriptPath()
    local source = debug.getinfo(1, 'S').source or ''
    if source:sub(1, 1) == '@' then source = source:sub(2) end
    source = source:gsub('\\', '/')
    local directory = source:match('^(.*)/[^/]+$') or '.'
    return directory .. '/skeletal_catalog_generator.py'
end

local function cleanupCatalogCreationFiles(creation)
    for _, path in ipairs({creation.previewPath, creation.statusPath,
            creation.logPath, creation.cancelPath}) do
        if type(path) == 'string' and path ~= '' then pcall(os.remove, path) end
    end
    creation.previewPath = ''
    creation.statusPath = ''
    creation.logPath = ''
    creation.cancelPath = ''
end

local function resetCatalogCreationPreview(state)
    local creation = state.catalogCreation
    if creation.status == 'running' or creation.status == 'canceling' then return false end
    cleanupCatalogCreationFiles(creation)
    creation.status = 'idle'
    creation.statusMessage = ''
    creation.entryCount = 0
    creation.motionCount = 0
    creation.staticPoseCount = 0
    creation.categorizedCount = 0
    creation.metadataMatched = 0
    creation.progressCurrent = 0
    creation.progressTotal = 0
    creation.progressName = ''
    creation.previewCatalog = nil
    creation.categoryMatchCounts = {}
    creation.baseCategories = {}
    creation.hasMetadataCsv = false
    creation.hasParametersCsv = false
    creation.hasChecksumCsv = false
    creation.hasStaticCsv = false
    return true
end

local function readCatalogBuildStatus(path)
    local file = io.open(path or '', 'rb')
    if not file then return nil end
    local content = file:read('*a') or ''
    file:close()
    local fields = {}
    for field in content:gmatch('[^\t\r\n]+') do fields[#fields + 1] = field end
    return fields
end

local function lowercaseTrim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$'):lower()
end

local function categoryRuleMatches(entry, rule, needle)
    if rule.scopeIndex == 1 then
        local sourcePath = tostring(entry.sourceRelativePath or ''):gsub('\\', '/')
        local fileName = sourcePath:match('([^/]+)$') or ''
        return fileName:lower():find(needle, 1, true) ~= nil
    end
    if tostring(entry.name or ''):lower():find(needle, 1, true) then return true end
    for _, clipName in ipairs(entry.sourceClipNames or {}) do
        if tostring(clipName):lower():find(needle, 1, true) then return true end
    end
    return false
end

local function applyCategoryRules(creation)
    local catalog = creation.previewCatalog
    if not catalog then return end
    local matchCounts = {}
    for ruleIndex in ipairs(creation.categoryRules) do matchCounts[ruleIndex] = 0 end
    local categorizedCount = 0
    for _, entry in ipairs(catalog.entries) do
        local category = creation.baseCategories[entry.id] or ''
        local matchedRuleIndex = nil
        for ruleIndex, rule in ipairs(creation.categoryRules) do
            local needle = lowercaseTrim(rule.match)
            local assignedCategory = tostring(rule.category or ''):match('^%s*(.-)%s*$')
            if needle ~= '' and assignedCategory ~= '' and
                    categoryRuleMatches(entry, rule, needle) then
                category = assignedCategory
                matchedRuleIndex = ruleIndex
            end
        end
        if matchedRuleIndex then
            matchCounts[matchedRuleIndex] = matchCounts[matchedRuleIndex] + 1
        end
        entry.category = category
        if category ~= '' then categorizedCount = categorizedCount + 1 end
    end
    catalog.totals.categorizedCount = categorizedCount
    catalog.totals.uncategorizedCount = #catalog.entries - categorizedCount
    creation.categoryMatchCounts = matchCounts
    creation.categorizedCount = categorizedCount
end

local function updateCatalogCreation(state, context)
    local creation = state.catalogCreation
    if creation.status ~= 'running' and creation.status ~= 'canceling' then return end
    local now = mbm.getTimeRun()
    if now - (creation.lastPollAt or 0) < CATALOG_BUILD_POLL_INTERVAL then return end
    creation.lastPollAt = now
    local fields = readCatalogBuildStatus(creation.statusPath)
    if not fields then return end
    if fields[1] == 'progress' then
        creation.progressCurrent = tonumber(fields[2]) or 0
        creation.progressTotal = tonumber(fields[3]) or 0
        creation.progressName = fields[4] or ''
        return
    end
    if fields[1] == 'canceled' then
        creation.status = 'canceled'
        creation.statusMessage = fields[2] or 'catalog_generation_canceled'
        cleanupCatalogCreationFiles(creation)
        return
    end
    if fields[1] == 'error' then
        creation.status = 'error'
        creation.statusMessage = fields[2] or 'catalog_generation_failed'
        cleanupCatalogCreationFiles(creation)
        return
    end
    if fields[1] ~= 'ok' then
        creation.status = 'error'
        creation.statusMessage = 'catalog_generation_status_invalid'
        cleanupCatalogCreationFiles(creation)
        return
    end
    local loaded, catalog, loadError = context.safeCall(function()
        return Catalog.load(creation.previewPath)
    end)
    if not loaded or not catalog then
        creation.status = 'error'
        creation.statusMessage = tostring(catalog or loadError or 'catalog_preview_invalid')
        cleanupCatalogCreationFiles(creation)
        return
    end
    creation.entryCount = catalog.totals.entryCount
    creation.motionCount = catalog.totals.motionCount
    creation.staticPoseCount = catalog.totals.staticPoseCount
    creation.categorizedCount = catalog.totals.categorizedCount
    creation.metadataMatched = tonumber(fields[6]) or 0
    creation.hasMetadataCsv = fields[7] == '1'
    creation.hasParametersCsv = fields[8] == '1'
    creation.hasChecksumCsv = fields[9] == '1'
    creation.hasStaticCsv = fields[10] == '1'
    creation.previewCatalog = catalog
    creation.baseCategories = {}
    for _, entry in ipairs(catalog.entries) do
        creation.baseCategories[entry.id] = entry.category
    end
    applyCategoryRules(creation)
    creation.status = 'ready'
    creation.statusMessage = ''
end

local function startCatalogCreationPreview(state, context)
    local creation = state.catalogCreation
    if creation.status == 'running' then return false, 'catalog_generation_running' end
    if creation.status == 'canceling' then return false, 'catalog_generation_canceling' end
    if creation.modeIndex == CATALOG_INPUT_MODE_PACKAGE then
        if creation.packageRoot == '' then return false, 'catalog_package_root_missing' end
    else
        if creation.sourceRoot == '' then return false, 'catalog_source_root_missing' end
        if creation.fileModeIndex == 2 and #creation.fbxFiles == 0 then
            return false, 'catalog_fbx_selection_empty'
        end
    end
    if not context.blenderCli or
            type(context.blenderCli.buildCatalogGeneratorCmd) ~= 'function' then
        return false, 'catalog_generator_unavailable'
    end
    cleanupCatalogCreationFiles(creation)
    creation.previewPath = context.getTemporaryFilePath('_skeletal_catalog_preview.lua')
    creation.statusPath = context.getTemporaryFilePath('_skeletal_catalog_preview.status')
    creation.logPath = context.getTemporaryFilePath('_skeletal_catalog_preview.log')
    creation.cancelPath = context.getTemporaryFilePath('_skeletal_catalog_preview.cancel')
    creation.progressCurrent = 0
    creation.progressTotal = 0
    creation.progressName = ''
    local config = {
        scriptPath = catalogGeneratorScriptPath(),
        outputPath = creation.previewPath,
        statusPath = creation.statusPath,
        cancelPath = creation.cancelPath,
        verifySha256 = creation.verifySha256,
    }
    if creation.modeIndex == CATALOG_INPUT_MODE_PACKAGE then
        config.packageRoot = creation.packageRoot
    else
        config.sourceRoot = creation.sourceRoot
        config.metadataRoot = creation.metadataRoot
        config.fbxFiles = creation.fileModeIndex == 2 and creation.fbxFiles or {}
    end
    local built, command = context.safeCall(function()
        return context.blenderCli.buildCatalogGeneratorCmd(config)
    end)
    if not built or type(command) ~= 'string' or command == '' then
        cleanupCatalogCreationFiles(creation)
        return false, 'blender_not_available'
    end
    local launched, launchResult = context.safeCall(function()
        return context.blenderCli.launchCmdAsync(command, creation.logPath)
    end)
    if not launched or launchResult == nil or launchResult == false then
        cleanupCatalogCreationFiles(creation)
        return false, 'catalog_generator_launch_failed'
    end
    creation.status = 'running'
    creation.statusMessage = ''
    creation.lastPollAt = 0
    return true
end

local function cancelCatalogCreation(state)
    local creation = state.catalogCreation
    if creation.status ~= 'running' then return false end
    local file = io.open(creation.cancelPath, 'wb')
    if not file then
        creation.statusMessage = 'catalog_generation_cancel_failed'
        return false
    end
    file:write('cancel\n')
    file:close()
    creation.status = 'canceling'
    return true
end

local function writeCatalogFileAtomic(destination, data)
    local suffix = tostring(os.time()) .. '-' .. tostring(math.random(0, 999999))
    local temporary = destination .. '.tmp.' .. suffix
    local backup = destination .. '.bak.' .. suffix
    local output, openError = io.open(temporary, 'wb')
    if not output then return false, tostring(openError or 'catalog_write_failed') end
    local wrote, writeError = output:write(data)
    local closed, closeError = output:close()
    if not wrote or closed == nil then
        pcall(os.remove, temporary)
        return false, tostring(writeError or closeError or 'catalog_write_failed')
    end
    local renamed, renameError = os.rename(temporary, destination)
    if renamed then return true end
    local existing = io.open(destination, 'rb')
    if not existing then
        pcall(os.remove, temporary)
        return false, tostring(renameError or 'catalog_write_failed')
    end
    existing:close()
    local backedUp, backupError = os.rename(destination, backup)
    if not backedUp then
        pcall(os.remove, temporary)
        return false, tostring(backupError or renameError or 'catalog_write_failed')
    end
    renamed, renameError = os.rename(temporary, destination)
    if not renamed then
        os.rename(backup, destination)
        pcall(os.remove, temporary)
        return false, tostring(renameError or 'catalog_write_failed')
    end
    pcall(os.remove, backup)
    return true
end

local function writeCatalogPreview(state, context)
    local creation = state.catalogCreation
    if creation.status ~= 'ready' then return false, 'catalog_preview_not_ready' end
    local source = io.open(creation.previewPath, 'rb')
    if not source then return false, 'catalog_preview_missing' end
    local data = source:read('*a') or ''
    source:close()
    if data == '' then return false, 'catalog_preview_empty' end
    if #creation.categoryRules > 0 and creation.previewCatalog then
        applyCategoryRules(creation)
        local catalog = creation.previewCatalog
        local catalogData = {
            schema = catalog.schema,
            sourcePackage = catalog.sourcePackage,
            sourceRoot = catalog.sourceRoot,
            sourceFileCount = #catalog.entries,
            totals = {
                entryCount = catalog.totals.entryCount,
                motionCount = catalog.totals.motionCount,
                staticPoseCount = catalog.totals.staticPoseCount,
                categorizedCount = catalog.totals.categorizedCount,
                uncategorizedCount = catalog.totals.uncategorizedCount,
            },
            entries = catalog.entries,
        }
        local serializedOk, serialized = context.safeCall(function()
            local lines = {}
            context.tUtil.save('catalogData', catalogData, lines)
            lines[#lines + 1] = 'return catalogData'
            return table.concat(lines, '\n') .. '\n'
        end)
        if not serializedOk or type(serialized) ~= 'string' or serialized == '' then
            return false, tostring(serialized or 'catalog_serialization_failed')
        end
        data = serialized
    end
    local baseRoot = creation.modeIndex == CATALOG_INPUT_MODE_PACKAGE and
        creation.packageRoot or creation.sourceRoot
    local destination = context.saveFile(joinPath(baseRoot, 'catalog.lua'), 'lua')
    if not destination or destination == '' then return false, 'catalog_save_canceled' end
    local written, writeError = writeCatalogFileAtomic(destination, data)
    if not written then return false, writeError end
    local loaded, loadError = M.loadCatalog(state, destination, nil, context)
    if not loaded then return false, tostring(loadError or 'catalog_load_failed') end
    creation.open = false
    cleanupCatalogCreationFiles(creation)
    creation.status = 'idle'
    creation.statusMessage = ''
    return true
end

function M.selectMissingOnPage(state)
    local extraction = state.extraction
    if not state.catalog or extraction.status == 'running' then return 0 end
    local first = (state.page - 1) * PAGE_SIZE + 1
    local last = math.min(#state.filtered, first + PAGE_SIZE - 1)
    local added = 0
    for index = first, last do
        local entry = state.filtered[index]
        if not entry.payloadAvailable and not extraction.selected[entry.id] then
            extraction.selected[entry.id] = true
            extraction.selectedCount = extraction.selectedCount + 1
            added = added + 1
        end
    end
    return added
end

function M.selectMissingFiltered(state)
    local extraction = state.extraction
    if not state.catalog or extraction.status == 'running' then return 0 end
    local added = 0
    for _, entry in ipairs(state.filtered) do
        if not entry.payloadAvailable and not extraction.selected[entry.id] then
            extraction.selected[entry.id] = true
            extraction.selectedCount = extraction.selectedCount + 1
            added = added + 1
        end
    end
    return added
end

function M.clearExtractionSelection(state)
    if state.extraction.status == 'running' then return false end
    state.extraction.selected = {}
    state.extraction.selectedCount = 0
    return true
end

local function extractionQueue(state)
    local queue = {}
    for _, entry in ipairs(state.catalog.entries) do
        if state.extraction.selected[entry.id] and not entry.payloadAvailable then
            queue[#queue + 1] = entry
        end
    end
    return queue
end

local function processedPayloadError(data, entry)
    if type(data) ~= 'table' or type(data.source) ~= 'table' then
        return 'payload_invalid'
    end
    local source = data.source
    local angles = source.postProcessAngles
    if source.postProcess ~= true or type(angles) ~= 'table' or
            math.abs((tonumber(angles[1]) or 0) + 90) > 0.001 or
            math.abs(tonumber(angles[2]) or 0) > 0.001 or
            math.abs(tonumber(angles[3]) or 0) > 0.001 then
        return 'payload_axis_invalid'
    end
    if type(source.sha256) ~= 'string' or
            source.sha256:lower() ~= tostring(entry.sourceSha256 or ''):lower() then
        return 'source_hash_mismatch'
    end
    return nil
end

local function clearExtractionJobFiles(job, keepCancelFile)
    if not job then return end
    if job.log and job.log ~= '' then pcall(os.remove, job.log) end
    if not keepCancelFile and job.cancelFile and job.cancelFile ~= '' then
        pcall(os.remove, job.cancelFile)
    end
end

local function extractionFailure(state, entry, message)
    local extraction = state.extraction
    extraction.failed = extraction.failed + 1
    extraction.lastErrorName = entry and entry.name or ''
    extraction.lastError = tostring(message or 'extraction_failed')
    if entry and state.selectedEntryId == entry.id then
        state.previewError = 'payload_missing'
    end
    extraction.currentEntry = nil
    extraction.nextIndex = extraction.nextIndex + 1
end

local function extractionSuccess(state, entry, outputPath, context)
    local extraction = state.extraction
    if not entry.payloadAvailable then
        state.payloadCounts.available = state.payloadCounts.available + 1
        state.payloadCounts.missing = math.max(0, state.payloadCounts.missing - 1)
    end
    entry.payloadPath = outputPath
    entry.payloadAvailable = true
    extraction.completed = extraction.completed + 1
    if extraction.selected[entry.id] then
        extraction.selected[entry.id] = nil
        extraction.selectedCount = math.max(0, extraction.selectedCount - 1)
    end
    extraction.currentEntry = nil
    extraction.nextIndex = extraction.nextIndex + 1
    if state.selectedEntryId == entry.id then M.refreshSelected(state, context) end
end

function M.startExtraction(state, context, onlyEntry)
    if not state.catalog then return false, 'catalog_missing' end
    local extraction = state.extraction
    if extraction.status == 'running' then return false, 'extraction_running' end
    if (state.sourceCounts.available or 0) == 0 then return false, 'source_root_missing' end
    local queue
    if onlyEntry then
        queue = {}
        if not onlyEntry.payloadAvailable then queue[1] = onlyEntry end
    else
        queue = extractionQueue(state)
    end
    if #queue == 0 then return false, 'no_selected_payloads' end
    if not context.blenderMeshImporter or not context.blenderCli then
        return false, 'blender_importer_unavailable'
    end
    extraction.queue = queue
    extraction.nextIndex = 1
    extraction.total = #queue
    extraction.completed = 0
    extraction.failed = 0
    extraction.currentEntry = nil
    extraction.job = nil
    extraction.lastErrorName = ''
    extraction.lastError = ''
    extraction.status = 'running'
    return true
end

local function requestEntryExtraction(state, entry, context)
    local extraction = state.extraction
    if not extraction.selected[entry.id] then
        extraction.selected[entry.id] = true
        extraction.selectedCount = extraction.selectedCount + 1
    end
    if extraction.status == 'running' then
        for index = extraction.nextIndex, extraction.total do
            local queuedEntry = extraction.queue[index]
            if queuedEntry and queuedEntry.id == entry.id then return true end
        end
        extraction.queue[#extraction.queue + 1] = entry
        extraction.total = extraction.total + 1
        return true
    end
    local started, startError = M.startExtraction(state, context, entry)
    if not started then
        extraction.lastErrorName = entry.name
        extraction.lastError = tostring(startError or 'extraction_start_failed')
    end
    return started
end

function M.cancelExtraction(state)
    local extraction = state.extraction
    if extraction.status ~= 'running' then return false end
    local selectedEntry = state.catalog and state.catalog.byId[state.selectedEntryId] or nil
    if selectedEntry and not selectedEntry.payloadAvailable then
        state.previewError = 'payload_missing'
    end
    if extraction.job and extraction.job.status == 'running' then
        pcall(function() extraction.job:cancel() end)
        clearExtractionJobFiles(extraction.job, true)
    end
    extraction.job = nil
    extraction.currentEntry = nil
    extraction.queue = {}
    extraction.status = 'canceled'
    return true
end

local function startNextExtraction(state, context)
    local extraction = state.extraction
    if extraction.nextIndex > extraction.total then
        extraction.status = extraction.failed > 0 and 'completed_with_errors' or 'completed'
        extraction.queue = {}
        return
    end
    local entry = extraction.queue[extraction.nextIndex]
    extraction.currentEntry = entry
    local sourcePath = entry.sourcePath or joinPath(state.sourceRoot, entry.sourceRelativePath)
    local inputSize = fileSize(sourcePath)
    if inputSize == 0 then
        extractionFailure(state, entry, 'source_fbx_missing')
        return
    end
    local outputPath = Catalog.getPayloadPath(entry, state.payloadRoot)
    if not outputPath then
        extractionFailure(state, entry, 'payload_path_invalid')
        return
    end
    if fileSize(outputPath) > 0 then
        local loaded, data, loadError = context.safeCall(function()
            return Source.loadImportData(outputPath)
        end)
        local payloadError
        if loaded and data then
            payloadError = processedPayloadError(data, entry)
        else
            payloadError = tostring(data or loadError or 'payload_invalid')
        end
        if not payloadError then
            extractionSuccess(state, entry, outputPath, context)
            return
        end
        pcall(os.remove, outputPath)
        if fileSize(outputPath) > 0 then
            extractionFailure(state, entry, 'existing_payload_invalid: ' .. tostring(payloadError))
            return
        end
    end
    local logPath = context.getTemporaryFilePath('_skeletal_catalog_' .. entry.id .. '.log')
    local cancelPath = context.getTemporaryFilePath('_skeletal_catalog_' .. entry.id .. '.cancel')
    local started, job, jobError = context.safeCall(function()
        return context.blenderMeshImporter.startSkeletalSource({
            wrapper = context.blenderCli,
            input = sourcePath,
            output = outputPath,
            log = logPath,
            cancelFile = cancelPath,
            expectedFrames = entry.indexedFrames,
            timeout = 600,
            options = {importPostProcess = true, importAngleX = -90,
                importAngleY = 0, importAngleZ = 0, debugSteps = true},
        })
    end)
    if not started or not job then
        extractionFailure(state, entry, jobError or job or 'blender_start_failed')
        if logPath then pcall(os.remove, logPath) end
        if cancelPath then pcall(os.remove, cancelPath) end
        return
    end
    extraction.job = job
    job.detail = 'Extracting skeletal Lua payload'
end

local function updateExtraction(state, context)
    local extraction = state.extraction
    if extraction.status ~= 'running' then return end
    local now = mbm.getTimeRun()
    if now - (extraction.lastPollAt or 0) < EXTRACTION_POLL_INTERVAL then return end
    extraction.lastPollAt = now
    local job = extraction.job
    if job then
        local ok, jobStatus = context.safeCall(function() return job:update() end)
        if not ok then
            job.message = tostring(jobStatus)
            jobStatus = 'failed'
        end
        if jobStatus == 'running' then return end
        local entry = extraction.currentEntry
        if jobStatus == 'completed' then
            local loaded, data, loadError = context.safeCall(function()
                return Source.loadImportData(job.output)
            end)
            local payloadError
            if loaded and data then
                payloadError = processedPayloadError(data, entry)
            else
                payloadError = tostring(data or loadError or 'payload_invalid')
            end
            if payloadError then
                pcall(os.remove, job.output)
                extractionFailure(state, entry, payloadError)
            else
                clearExtractionJobFiles(job, false)
                extractionSuccess(state, entry, job.output, context)
                extraction.job = nil
                return
            end
        elseif jobStatus == 'failed' then
            extractionFailure(state, entry, job.message or 'blender_extraction_failed')
        elseif jobStatus == 'canceled' then
            if entry and state.selectedEntryId == entry.id then
                state.previewError = 'payload_missing'
            end
            clearExtractionJobFiles(job, true)
            extraction.job = nil
            extraction.currentEntry = nil
            extraction.queue = {}
            extraction.status = 'canceled'
            return
        else
            extractionFailure(state, entry, 'blender_job_invalid_status')
        end
        clearExtractionJobFiles(job, false)
        extraction.job = nil
    end
    if extraction.status == 'running' then startNextExtraction(state, context) end
end

function M.update(state, context)
    updateExtraction(state, context)
    updateCatalogCreation(state, context)
end

function M.selectEntry(state, entry, context, sourceClipIndex, sourceClipName)
    if not entry then return false end
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
    state.selectedEntryId = entry.id
    state.clipIndex = sourceClipIndex or 1
    state.selectedName = sourceClipName and
        (entry.name .. ' / ' .. sourceClipName) or entry.name
    if not state.keepGlobalControls then resetGlobalControls(state) end
    state.previewError = nil
    if entry.payloadAvailable ~= true then
        state.previewError = requestEntryExtraction(state, entry, context) and
            'payload_extracting' or 'payload_missing'
        return false
    end
    if not state.targetReady then
        state.previewError = 'target_not_ready'
        return false
    end
    local candidate, candidateError = candidateFor(state, entry, context)
    if not candidate then
        state.previewError = candidateError
        return false
    end
    state.candidate = candidate
    local previewed, previewError = previewCandidate(state, context, candidate)
    state.previewReady = previewed
    if not previewed then state.previewError = previewError end
    return previewed
end

function M.refreshSelected(state, context)
    local entry = state.catalog and state.catalog.byId[state.selectedEntryId]
    if not entry then return false end
    releaseActivePreview(state, context)
    clearCandidateData(state, true)
    if not state.targetReady then
        state.previewError = 'target_not_ready'
        return false
    end
    local candidate, candidateError = candidateFor(state, entry, context)
    if not candidate then
        state.previewError = candidateError
        return false
    end
    state.candidate = candidate
    local previewed, previewError = previewCandidate(state, context, candidate)
    state.previewReady = previewed
    if not previewed then state.previewError = previewError end
    return previewed
end

function M.setMotionControls(state, context, overdriveValue, armSpaceValue,
        elbowValue, hipValue, kneeValue)
    local candidate = state.candidate
    if not candidate then return false end
    local nextOverdrive = math.max(0, math.min(100, math.floor(tonumber(overdriveValue) or 50)))
    local nextArmSpace = math.max(CatalogParameters.CONTROL_MIN,
        math.min(CatalogParameters.CONTROL_MAX,
            math.floor(tonumber(armSpaceValue) or CatalogParameters.ARM_SPACE_NEUTRAL)))
    local nextElbow = math.max(CatalogParameters.CONTROL_MIN,
        math.min(CatalogParameters.CONTROL_MAX,
            math.floor(tonumber(elbowValue) or CatalogParameters.JOINT_NEUTRAL)))
    local nextHip = math.max(CatalogParameters.CONTROL_MIN,
        math.min(CatalogParameters.CONTROL_MAX,
            math.floor(tonumber(hipValue) or CatalogParameters.JOINT_NEUTRAL)))
    local nextKnee = math.max(CatalogParameters.CONTROL_MIN,
        math.min(CatalogParameters.CONTROL_MAX,
            math.floor(tonumber(kneeValue) or CatalogParameters.JOINT_NEUTRAL)))
    if nextOverdrive == state.overdriveValue and nextArmSpace == state.armSpaceValue and
            nextElbow == state.elbowValue and nextHip == state.hipValue and
            nextKnee == state.kneeValue then return false end
    state.overdriveValue = nextOverdrive
    state.armSpaceValue = nextArmSpace
    state.elbowValue = nextElbow
    state.hipValue = nextHip
    state.kneeValue = nextKnee
    local updated, parameterError = updateCandidateParameters(state, candidate)
    if not updated then
        state.previewError = parameterError or 'parameter_apply_failed'
        state.previewReady = false
        return false
    end
    local previewed, previewError = previewCandidate(state, context, candidate)
    state.previewReady = previewed
    if previewed then
        state.previewError = nil
    else
        state.previewError = previewError
    end
    return previewed
end

function M.cancelPreview(state, context)
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
    state.selectedEntryId = nil
    state.selectedName = ''
    if not state.keepGlobalControls then resetGlobalControls(state) end
end

function M.leave(state, context)
    M.cancelExtraction(state)
    M.cancelPreview(state, context)
end

function M.shutdown(state, context)
    M.cancelExtraction(state)
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
    if state.catalogCreation.status == 'running' then cancelCatalogCreation(state) end
    if state.catalogCreation.status ~= 'running' and
            state.catalogCreation.status ~= 'canceling' then
        cleanupCatalogCreationFiles(state.catalogCreation)
    end
end

function M.adoptAppliedAnimation(state, context, name, duration, loop, payload)
    local preview = context.editor.preview
    if not preview then return false end
    releaseActivePreview(state, context)
    local loadedOk, loaded = context.safeCall(function()
        return context.meshDebug:loadSkeletalAnimationPreview(preview, name, duration, loop, payload)
    end)
    if not loadedOk or not loaded then return false end
    local playOk, playing = context.safeCall(function()
        return preview:playSkeletalAnimation(name)
    end)
    if not playOk or not playing then
        context.safeCall(function()
            return context.meshDebug:clearSkeletalAnimationPreview(preview)
        end)
        return false
    end
    local commitOk, committed = context.safeCall(function()
        return context.meshDebug:commitSkeletalAnimationPreview(preview)
    end)
    if not commitOk or not committed then
        context.safeCall(function()
            return context.meshDebug:clearSkeletalAnimationPreview(preview)
        end)
        return false
    end
    state.activePreviewClipName = nil
    state.previewReady = false
    state.candidate = nil
    context.refreshPreview()
    return true
end

local function duplicateClipName(context, name)
    local trimmed = type(name) == 'string' and name:match('^%s*(.-)%s*$') or ''
    if trimmed == '' then return true end
    for _, clip in ipairs(context.editor.animationReport or {}) do
        if clip.name == trimmed then return true end
    end
    return false
end

local function kindItems(lang)
    return {lang.L('swl_catalog_apply_all_types'), lang.L('swl_catalog_apply_motions'),
        lang.L('swl_catalog_apply_static_poses')}
end

local function updateKind(state, index, context)
    state.kindIndex = index
    state.kindFilter = index == 2 and 'motion' or index == 3 and 'static_pose' or 'all'
    state.page = 1
    rebuildCategories(state, context.lang)
    rebuildFilter(state)
end

local function updateCategory(state, index)
    state.categoryIndex = index
    state.categoryValue = index > 1 and state.categories[index - 1] or nil
    state.page = 1
    rebuildFilter(state)
end

local function chooseCatalog(state, context)
    local path = context.openFile(state.catalogPath, 'lua')
    if not path or path == '' then return end
    local loaded, loadError = M.loadCatalog(state, path, nil, context)
    if not loaded then state.loadError = tostring(loadError or 'catalog_load_failed') end
end

local function choosePayloadRoot(state, context)
    local path = context.openFolder(state.payloadRoot ~= '' and state.payloadRoot or '.',
        context.lang.L('swl_catalog_apply_choose_payload_folder'))
    if not path or path == '' then return end
    M.setPayloadRoot(state, path, context)
end

local function chooseSourceRoot(state, context)
    local path = context.openFolder(state.sourceRoot ~= '' and state.sourceRoot or '.',
        context.lang.L('swl_catalog_apply_choose_source_folder'))
    if not path or path == '' then return end
    M.setSourceRoot(state, path)
end

local function chooseMapping(state, context)
    local path = context.openFile(state.mappingPath ~= '' and state.mappingPath or
        context.editor.fileName or '', 'lua')
    if not path or path == '' then return end
    local definition, loadError = BoneMapper.loadDefinition(path)
    if not definition then
        state.mappingError = tostring(loadError or 'invalid_map')
        return
    end
    state.mappingDefinition = definition
    state.mappingPath = path
    state.mappingMode = 'manual'
    state.mappingIndex = 3
    state.mappingError = nil
    resetManualMap(state)
    M.refreshSelected(state, context)
end

local function ensureManualMap(state, entry, context)
    local sourceData = state.sourceData
    local targetReport = context.editor.bindReport
    if not sourceData or not targetReport then return nil end
    local map = state.manualMap
    if state.manualMapSourceId == entry.id and map and
            map.sourceReport == sourceData.sourceReport and
            map.targetReport == targetReport and
            map.targetPath == (context.editor.fileName or '') then
        return map
    end

    map = BoneMapper.newState()
    map.sourcePath = entry.sourceRelativePath or entry.id
    map.sourceReport = sourceData.sourceReport
    map.targetPath = context.editor.fileName or ''
    map.targetReport = targetReport
    map.targetChoiceLabels = {context.lang.L('swl_bone_map_no_target')}
    for index, bone in ipairs(targetReport.bones or {}) do
        map.targetChoiceLabels[index + 1] = string.format('%d: %s', index,
            bone.name or '?')
    end

    if state.mappingDefinition then
        BoneMapper.applyDefinition(map, state.mappingDefinition)
    end
    if (map.mappedCount or 0) == 0 then BoneMapper.suggestByName(map) end
    state.manualMap = map
    state.manualMapSourceId = entry.id
    return map
end

local function useManualMap(state, entry, context, map)
    local definition, mapError = BoneMapper.makeDefinition(map)
    if not definition then
        state.mappingError = tostring(mapError or 'invalid_map')
        return false
    end
    if #definition.pairs == 0 then
        state.mappingError = 'empty_mapping'
        return false
    end
    state.mappingDefinition = definition
    state.mappingMode = 'manual'
    state.mappingIndex = 3
    state.mappingPath = ''
    state.mappingError = nil
    return M.refreshSelected(state, context)
end

local function saveManualMap(state, entry, context, map)
    if not context.saveFile then return end
    local definition, mapError = BoneMapper.makeDefinition(map)
    if not definition then
        state.mappingError = tostring(mapError or 'invalid_map')
        return
    end
    if #definition.pairs == 0 then
        state.mappingError = 'empty_mapping'
        return
    end
    local targetBase = (context.editor.fileName or 'skeletal-mesh'):gsub('\\', '/')
        :match('([^/]+)$') or 'skeletal-mesh'
    targetBase = targetBase:gsub('%.[^%.]+$', '')
    local path = context.saveFile(targetBase .. '-catalog-bone-map.lua', 'lua')
    if not path or path == '' then return end
    local saved, saveError = BoneMapper.saveDefinition(path, definition)
    if not saved then
        state.mappingError = tostring(saveError or 'map_write_failed')
        return
    end
    state.mappingPath = path
    state.mappingDefinition = definition
    state.mappingError = nil
    useManualMap(state, entry, context, map)
    state.mappingPath = path
end

local function drawManualMapping(state, context, entry)
    local im, lang = context.imGui, context.lang
    im.BeginDisabled(not state.sourceData)
    if im.Button(lang.L('swl_catalog_apply_edit_pairs') .. '##swlCatalogApplyEditPairs') then
        state.manualMapOpen = not state.manualMapOpen
    end
    im.EndDisabled()
    if not state.manualMapOpen or not state.sourceData then return end

    local map = ensureManualMap(state, entry, context)
    if not map then return end
    im.TextWrapped(lang.L('swl_catalog_apply_manual_mapping_help'))
    local mapped, unmappedSource, unmappedTarget = BoneMapper.counts(map)
    im.Text(string.format(lang.L('swl_bone_map_counts_fmt'), mapped,
        unmappedSource, unmappedTarget))

    local flags = im.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg',
        'ImGuiTableFlags_Resizable', 'ImGuiTableFlags_ScrollY')
    if im.BeginTable('##swlCatalogApplyManualPairs', 2, flags, {x = 0, y = 260}) then
        im.TableSetupColumn(lang.L('swl_bone_map_source_column'))
        im.TableSetupColumn(lang.L('swl_bone_map_target_column'))
        im.TableHeadersRow()
        for sourceIndex, bone in ipairs(map.sourceReport.bones) do
            im.TableNextRow()
            im.TableNextColumn()
            im.TextWrapped(bone.name or '?')
            im.TableNextColumn()
            local current = (map.pairs[sourceIndex] or 0) + 1
            im.PushItemWidth(270)
            local changed, targetChoice = im.Combo('##swlCatalogApplyManualPair' ..
                tostring(sourceIndex), current, map.targetChoiceLabels, -1)
            im.PopItemWidth()
            if changed then BoneMapper.assign(map, sourceIndex, targetChoice - 1) end
        end
        im.EndTable()
    end

    if im.Button(lang.L('swl_bone_map_suggest') .. '##swlCatalogApplySuggestPairs') then
        BoneMapper.suggestByName(map)
    end
    im.SameLine()
    if im.Button(lang.L('swl_bone_map_clear') .. '##swlCatalogApplyClearPairs') then
        BoneMapper.clear(map)
    end
    local mappedNow = BoneMapper.counts(map)
    im.BeginDisabled(mappedNow == 0)
    if im.Button(lang.L('swl_catalog_apply_use_mapping') .. '##swlCatalogApplyUseMapping') then
        useManualMap(state, entry, context, map)
    end
    im.SameLine()
    if im.Button(lang.L('swl_bone_map_save') .. '##swlCatalogApplySaveMap') then
        saveManualMap(state, entry, context, map)
    end
    im.EndDisabled()
end

local function drawEntryList(state, context)
    local im, lang = context.imGui, context.lang
    local pageCount = math.max(1, math.ceil(#state.filtered / PAGE_SIZE))
    state.page = math.max(1, math.min(state.page, pageCount))
    local first = (state.page - 1) * PAGE_SIZE + 1
    local last = math.min(#state.filtered, first + PAGE_SIZE - 1)
    im.Text(string.format(lang.L('swl_catalog_apply_results_fmt'), #state.filtered,
        state.page, pageCount))
    local opened = im.BeginChild('##swlCatalogApplyList',
        {x = ENTRY_LIST_WIDTH, y = 230}, true)
    if opened then
        for index = first, last do
            local entry = state.filtered[index]
            local selected = entry.id == state.selectedEntryId
            local sourceClipNames = entry.sourceClipNames
            if (type(sourceClipNames) ~= 'table' or #sourceClipNames == 0) and
                    entry.id == state.sourceDataId and state.sourceData then
                sourceClipNames = state.sourceData.clips
            end
            local query = tostring(state.query or ''):lower()
            local baseQueryMatch = Catalog.matchesQuery(entry, query, false)
            local displayName = entry.name
            if query ~= '' and not baseQueryMatch and type(sourceClipNames) == 'table' and
                    #sourceClipNames == 1 then
                local onlyClip = sourceClipNames[1]
                local onlyClipName = type(onlyClip) == 'string' and onlyClip or onlyClip.name or ''
                displayName = entry.name .. ' / ' .. onlyClipName
            end
            local label = displayName .. (entry.payloadAvailable and '' or
                ' [' .. lang.L('swl_catalog_apply_missing_short') .. ']') .. '##' .. entry.id
            local extraction = state.extraction
            local markedForExtraction = extraction.selected[entry.id] == true
            if entry.payloadAvailable and markedForExtraction then
                extraction.selected[entry.id] = nil
                extraction.selectedCount = math.max(0, extraction.selectedCount - 1)
                markedForExtraction = false
            end
            im.BeginDisabled(entry.payloadAvailable == true or extraction.status == 'running')
            local extractSelected = im.Checkbox(
                '##swlCatalogExtractSelect' .. entry.id, markedForExtraction)
            im.EndDisabled()
            if extractSelected ~= markedForExtraction then
                if extractSelected then
                    extraction.selected[entry.id] = true
                    extraction.selectedCount = extraction.selectedCount + 1
                else
                    extraction.selected[entry.id] = nil
                    extraction.selectedCount = math.max(0, extraction.selectedCount - 1)
                end
            end
            im.SameLine()
            if im.Selectable(label, selected) then M.selectEntry(state, entry, context) end
            im.SameLine()
            im.TextDisabled(Catalog.displayCategory(entry,
                lang.L('swl_catalog_apply_uncategorized')))
            if type(sourceClipNames) == 'table' and #sourceClipNames > 1 then
                for clipIndex, clip in ipairs(sourceClipNames) do
                    local clipName = type(clip) == 'string' and clip or
                        clip.name or ('Clip ' .. tostring(clipIndex))
                    local matchesClipName = query == '' or
                        clipName:lower():find(query, 1, true) ~= nil
                    if query == '' or baseQueryMatch or matchesClipName then
                        local clipSelected = entry.id == state.selectedEntryId and
                            state.clipIndex == clipIndex
                        local clipLabel = '  - ' .. clipName .. '##' .. entry.id ..
                            '_source_clip_' .. tostring(clipIndex)
                        if im.Selectable(clipLabel, clipSelected) and not clipSelected then
                            M.selectEntry(state, entry, context, clipIndex, clipName)
                        end
                    end
                end
            end
        end
        im.EndChild()
    else
        im.EndChild()
    end
    im.BeginDisabled(state.page <= 1)
    if im.Button(lang.L('swl_catalog_apply_previous') .. '##swlCatalogApplyPrevious') then
        state.page = math.max(1, state.page - 1)
    end
    im.EndDisabled()
    im.SameLine()
    im.BeginDisabled(state.page >= pageCount)
    if im.Button(lang.L('swl_catalog_apply_next') .. '##swlCatalogApplyNext') then
        state.page = math.min(pageCount, state.page + 1)
    end
    im.EndDisabled()
    im.SameLine()
    im.BeginDisabled(state.extraction.status == 'running')
    if im.Button(lang.L('swl_catalog_apply_extract_clear_selection') ..
            '##swlCatalogExtractClear') then
        M.clearExtractionSelection(state)
    end
    im.EndDisabled()
end

local function drawSelected(state, context)
    local im, lang = context.imGui, context.lang
    local entry = state.catalog and state.catalog.byId[state.selectedEntryId] or nil
    if not entry then return end
    im.Separator()
    im.TextWrapped(entry.name)
    im.TextDisabled(Catalog.displayCategory(entry,
        lang.L('swl_catalog_apply_uncategorized')))
    im.TextDisabled(entry.sourceRelativePath)
    if entry.description ~= '' then im.TextWrapped(entry.description) end
    if entry.kind == 'static_pose' then
        im.TextDisabled(lang.L('swl_catalog_apply_static_pose_note'))
    else
        im.TextDisabled(lang.L('swl_catalog_apply_parameters_note'))
    end
    if state.previewError then
        if state.previewError == 'payload_extracting' then
            im.TextDisabled(lang.L('swl_catalog_apply_payload_extracting'))
        else
            local errorKey = state.previewError == 'no_pairs' and
                'swl_catalog_apply_no_pairs' or state.previewError == 'saved_map_missing' and
                'swl_catalog_apply_saved_map_missing' or
                state.previewError == 'source_axis_not_processed' and
                'swl_catalog_apply_source_axis_not_processed' or nil
            local errorText = errorKey and lang.L(errorKey) or
                lang.L('swl_catalog_apply_error') .. ': ' .. tostring(state.previewError)
            im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1}, errorText)
        end
    end
    if state.candidate then
        local analysis = state.candidate.analysis or {}
        im.Text(string.format(lang.L('swl_catalog_apply_mapping_summary_fmt'),
            analysis.mappedBoneCount or analysis.boneCount or 0,
            analysis.unmappedSourceBoneCount or 0,
            analysis.unmappedTargetBoneCount or 0,
            #state.candidate.payload))
    end
    if entry.kind == 'motion' and state.candidate then
        im.Separator()
        im.Text(lang.L('swl_catalog_apply_controls'))
        im.PushItemWidth(CATALOG_FIELD_WIDTH)
        local overdriveChanged, overdriveValue = im.SliderInt(
            lang.L('swl_catalog_apply_overdrive'), state.overdriveValue, 0, 100)
        local armSpaceChanged, armSpaceValue = im.SliderInt(
            lang.L('swl_catalog_apply_arm_space'), state.armSpaceValue,
            CatalogParameters.CONTROL_MIN, CatalogParameters.CONTROL_MAX)
        local elbowChanged, elbowValue = im.SliderInt(
            lang.L('swl_catalog_apply_elbows'), state.elbowValue,
            CatalogParameters.CONTROL_MIN, CatalogParameters.CONTROL_MAX)
        local hipChanged, hipValue = im.SliderInt(
            lang.L('swl_catalog_apply_hips'), state.hipValue,
            CatalogParameters.CONTROL_MIN, CatalogParameters.CONTROL_MAX)
        local kneeChanged, kneeValue = im.SliderInt(
            lang.L('swl_catalog_apply_knees'), state.kneeValue,
            CatalogParameters.CONTROL_MIN, CatalogParameters.CONTROL_MAX)
        im.PopItemWidth()
        im.TextDisabled(lang.L('swl_catalog_apply_controls_note'))
        if (overdriveChanged or armSpaceChanged or elbowChanged or hipChanged or kneeChanged) and
                (overdriveValue ~= state.overdriveValue or armSpaceValue ~= state.armSpaceValue or
                elbowValue ~= state.elbowValue or hipValue ~= state.hipValue or
                kneeValue ~= state.kneeValue) then
            M.setMotionControls(state, context,
                overdriveChanged and overdriveValue or state.overdriveValue,
                armSpaceChanged and armSpaceValue or state.armSpaceValue,
                elbowChanged and elbowValue or state.elbowValue,
                hipChanged and hipValue or state.hipValue,
                kneeChanged and kneeValue or state.kneeValue)
        end
        if state.armSpaceValue ~= CatalogParameters.ARM_SPACE_NEUTRAL and
                state.candidate.parameterInfo and
                state.candidate.parameterInfo.armSpaceAppliedBoneCount == 0 then
            im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
                lang.L('swl_catalog_apply_arm_space_unmapped'))
        end
        local parameterInfo = state.candidate.parameterInfo or {}
        if state.elbowValue ~= CatalogParameters.JOINT_NEUTRAL and
                parameterInfo.elbowAppliedBoneCount == 0 then
            im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
                lang.L('swl_catalog_apply_elbows_unmapped'))
        end
        if state.hipValue ~= CatalogParameters.JOINT_NEUTRAL and
                parameterInfo.hipAppliedBoneCount == 0 then
            im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
                lang.L('swl_catalog_apply_hips_unmapped'))
        end
        if state.kneeValue ~= CatalogParameters.JOINT_NEUTRAL and
                parameterInfo.kneeAppliedBoneCount == 0 then
            im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
                lang.L('swl_catalog_apply_knees_unmapped'))
        end
    end
    if state.candidate then
        local keepGlobalControls = im.Checkbox(
            lang.L('swl_catalog_apply_keep_global_adjustments') ..
                '##swlCatalogKeepGlobalAdjustments', state.keepGlobalControls == true)
        state.keepGlobalControls = keepGlobalControls == true
    end
    local sourceFileName = tostring(entry.sourceRelativePath or entry.name or ''):gsub('\\', '/')
    sourceFileName = sourceFileName:match('([^/]+)$') or tostring(entry.name or '')
    sourceFileName = sourceFileName:gsub('%.[Ff][Bb][Xx]$', '')
    if im.Button(lang.L('swl_catalog_apply_use_source_filename') ..
            '##swlCatalogApplyUseSourceFilename') then
        state.selectedName = sourceFileName
    end
    im.PushItemWidth(CATALOG_FIELD_WIDTH)
    local nameChanged, name = im.InputText(lang.L('swl_catalog_apply_clip_name'),
        state.selectedName)
    im.PopItemWidth()
    if nameChanged then state.selectedName = name end

    local mappings = {lang.L('swl_catalog_apply_automatic_mapping'),
        lang.L('swl_catalog_apply_suggest_mapping'), lang.L('swl_catalog_apply_saved_mapping')}
    im.PushItemWidth(300)
    local mappingChanged, mappingIndex = im.Combo(lang.L('swl_catalog_apply_mapping'),
        state.mappingIndex, mappings, -1)
    im.PopItemWidth()
    if mappingChanged then
        state.mappingIndex = mappingIndex
        state.mappingMode = mappingIndex == 1 and 'automatic' or
            mappingIndex == 3 and 'manual' or 'suggest_by_name'
        if mappingIndex ~= 3 then
            state.mappingDefinition = nil
            state.mappingPath = ''
            state.mappingError = nil
        end
        M.refreshSelected(state, context)
    end
    if state.mappingMode == 'manual' then
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_map_file_fmt'),
            context.tUtil.getShortName(state.mappingPath)))
    end
    if im.Button(lang.L('swl_catalog_apply_load_mapping') .. '##swlCatalogApplyLoadMap') then
        chooseMapping(state, context)
    end
    if state.mappingError then
        im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
            lang.L('swl_catalog_apply_error') .. ': ' .. tostring(state.mappingError))
    end
    drawManualMapping(state, context, entry)
    if im.Button(lang.L('swl_catalog_apply_cancel_preview') .. '##swlCatalogApplyCancel') then
        M.cancelPreview(state, context)
        return
    end
    im.SameLine()
    local duplicate = duplicateClipName(context, state.selectedName)
    local canApply = state.previewReady and state.candidate and not duplicate and
        state.targetReady and state.selectedName:match('%S') ~= nil
    im.BeginDisabled(not canApply)
    if im.Button(lang.L('swl_catalog_apply_confirm') .. '##swlCatalogApplyConfirm') then
        context.apply(state.selectedName:match('^%s*(.-)%s*$'), state.candidate.payload,
            state.candidate.clip, state.candidate.entry)
    end
    im.EndDisabled()
    if duplicate then im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
        lang.L('swl_catalog_apply_duplicate_name')) end
end

local function chooseCatalogCreationFolder(creation, context, field, titleKey)
    if creation.status == 'running' or creation.status == 'canceling' then return end
    local current = creation[field] ~= '' and creation[field] or '.'
    local path = context.openFolder(current, context.lang.L(titleKey))
    if not path or path == '' then return end
    resetCatalogCreationPreview({catalogCreation = creation})
    creation[field] = path
    if field == 'sourceRoot' then creation.fbxFiles = {} end
end

local function chooseCatalogCreationFbx(creation, context)
    if creation.status == 'running' or creation.status == 'canceling' or
            creation.sourceRoot == '' then return end
    local path = context.openFile(creation.sourceRoot, 'fbx')
    if not path or path == '' then return end
    for _, existing in ipairs(creation.fbxFiles) do
        if existing == path then return end
    end
    resetCatalogCreationPreview({catalogCreation = creation})
    creation.fbxFiles[#creation.fbxFiles + 1] = path
end

local function catalogCreationErrorText(creation, lang)
    local errorKeys = {
        catalog_package_root_missing = 'swl_catalog_create_error_package_root_missing',
        catalog_source_root_missing = 'swl_catalog_create_error_source_root_missing',
        catalog_fbx_selection_empty = 'swl_catalog_create_error_fbx_selection_empty',
        catalog_generator_unavailable = 'swl_catalog_create_error_generator_unavailable',
        blender_not_available = 'swl_catalog_create_error_blender_missing',
        catalog_generator_launch_failed = 'swl_catalog_create_error_launch_failed',
        catalog_generation_status_invalid = 'swl_catalog_create_error_status_invalid',
        catalog_generation_cancel_failed = 'swl_catalog_create_error_cancel_failed',
    }
    return errorKeys[creation.statusMessage] and lang.L(errorKeys[creation.statusMessage]) or
        tostring(creation.statusMessage)
end

local function drawCategoryRulesModal(state, context)
    local im, lang = context.imGui, context.lang
    local creation = state.catalogCreation
    im.SetNextWindowSize({x = 920, y = 430}, im.Flags('ImGuiCond_Appearing'))
    local opened = im.BeginPopupModal(
        lang.L('swl_catalog_create_categories_title') .. '###swlCatalogCategoryRules', false, 0)
    if not opened then return end
    im.TextWrapped(lang.L('swl_catalog_create_categories_help'))
    local scopes = {lang.L('swl_catalog_create_category_file'),
        lang.L('swl_catalog_create_category_animation')}
    local flags = im.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg',
        'ImGuiTableFlags_Resizable', 'ImGuiTableFlags_ScrollY')
    local changed = false
    local removeIndex = nil
    if im.BeginTable('##swlCatalogCategoryRulesTable', 5, flags, {x = 760, y = 260}) then
        im.TableSetupColumn(lang.L('swl_catalog_create_category_field'))
        im.TableSetupColumn(lang.L('swl_catalog_create_category_contains'))
        im.TableSetupColumn(lang.L('swl_catalog_create_category_name'))
        im.TableSetupColumn(lang.L('swl_catalog_create_category_matches'))
        im.TableSetupColumn(lang.L('swl_catalog_create_remove'))
        im.TableHeadersRow()
        for index, rule in ipairs(creation.categoryRules) do
            im.TableNextRow()
            im.TableNextColumn()
            im.PushItemWidth(-1)
            local scopeChanged, scopeIndex = im.Combo('##swlCatalogCategoryScope' .. index,
                rule.scopeIndex or 1, scopes, -1)
            im.PopItemWidth()
            if scopeChanged then
                rule.scopeIndex = scopeIndex
                changed = true
            end
            im.TableNextColumn()
            im.PushItemWidth(-1)
            local matchChanged, match = im.InputText('##swlCatalogCategoryMatch' .. index,
                rule.match or '')
            im.PopItemWidth()
            if matchChanged then
                rule.match = match
                changed = true
            end
            im.TableNextColumn()
            im.PushItemWidth(-1)
            local categoryChanged, category = im.InputText('##swlCatalogCategoryName' .. index,
                rule.category or '')
            im.PopItemWidth()
            if categoryChanged then
                rule.category = category
                changed = true
            end
            im.TableNextColumn()
            im.Text(tostring(creation.categoryMatchCounts[index] or 0))
            im.TableNextColumn()
            if im.Button(lang.L('swl_catalog_create_remove') .. '##swlCatalogCategoryRemove' .. index) then
                removeIndex = index
            end
        end
        im.EndTable()
    end
    if removeIndex then
        table.remove(creation.categoryRules, removeIndex)
        changed = true
    end
    if im.Button(lang.L('swl_catalog_create_category_add') .. '##swlCatalogCategoryAdd') then
        creation.categoryRules[#creation.categoryRules + 1] = {
            scopeIndex = 1, match = '', category = '',
        }
        changed = true
    end
    if changed then applyCategoryRules(creation) end
    im.SameLine()
    if im.Button(lang.L('swl_catalog_create_category_close') .. '##swlCatalogCategoryClose') then
        im.CloseCurrentPopup()
    end
    im.EndPopup()
end

local function drawCatalogCreation(state, context)
    local im, lang = context.imGui, context.lang
    local creation = state.catalogCreation
    if not creation.open then return end
    im.Separator()
    im.Text(lang.L('swl_catalog_create_title'))
    im.TextWrapped(lang.L('swl_catalog_create_intro'))
    local creationRunning = creation.status == 'running' or creation.status == 'canceling'
    im.BeginDisabled(creationRunning)
    if im.Button(lang.L('swl_catalog_create_close') .. '##swlCatalogCreateClose') then
        creation.open = false
    end
    im.PushItemWidth(360)
    local modes = {lang.L('swl_catalog_create_mode_custom'),
        lang.L('swl_catalog_create_mode_package')}
    local modeChanged, modeIndex = im.Combo(lang.L('swl_catalog_create_mode'),
        creation.modeIndex, modes, -1)
    im.PopItemWidth()
    if modeChanged and modeIndex ~= creation.modeIndex then
        resetCatalogCreationPreview(state)
        creation.modeIndex = modeIndex
    end

    if creation.modeIndex == CATALOG_INPUT_MODE_PACKAGE then
        if im.Button(lang.L('swl_catalog_create_choose_package') .. '##swlCatalogCreatePackage') then
            chooseCatalogCreationFolder(creation, context, 'packageRoot',
                'swl_catalog_create_choose_package_prompt')
        end
        if creation.packageRoot ~= '' then
            im.TextDisabled(creation.packageRoot)
        end
        im.TextWrapped(lang.L('swl_catalog_create_package_help'))
    else
        if im.Button(lang.L('swl_catalog_create_choose_source') .. '##swlCatalogCreateSource') then
            chooseCatalogCreationFolder(creation, context, 'sourceRoot',
                'swl_catalog_create_choose_source_prompt')
        end
        if creation.sourceRoot ~= '' then im.TextDisabled(creation.sourceRoot) end
        if im.Button(lang.L('swl_catalog_create_choose_metadata') ..
                '##swlCatalogCreateMetadata') then
            chooseCatalogCreationFolder(creation, context, 'metadataRoot',
                'swl_catalog_create_choose_metadata_prompt')
        end
        if creation.metadataRoot ~= '' then
            im.TextDisabled(string.format(lang.L('swl_catalog_create_metadata_root_fmt'),
                creation.metadataRoot))
            im.SameLine()
            if im.Button(lang.L('swl_catalog_create_metadata_use_source') ..
                    '##swlCatalogCreateMetadataUseSource') then
                resetCatalogCreationPreview(state)
                creation.metadataRoot = ''
            end
        else
            im.TextDisabled(lang.L('swl_catalog_create_metadata_auto'))
        end
        im.PushItemWidth(360)
        local fileModes = {lang.L('swl_catalog_create_scan_folder'),
            lang.L('swl_catalog_create_select_files')}
        local fileModeChanged, fileModeIndex = im.Combo(lang.L('swl_catalog_create_fbx_scope'),
            creation.fileModeIndex, fileModes, -1)
        im.PopItemWidth()
        if fileModeChanged and fileModeIndex ~= creation.fileModeIndex then
            resetCatalogCreationPreview(state)
            creation.fileModeIndex = fileModeIndex
            creation.fbxFiles = {}
        end
        if creation.fileModeIndex == 2 then
            im.BeginDisabled(creation.sourceRoot == '')
            if im.Button(lang.L('swl_catalog_create_add_fbx') .. '##swlCatalogCreateAddFbx') then
                chooseCatalogCreationFbx(creation, context)
            end
            im.EndDisabled()
            im.Text(string.format(lang.L('swl_catalog_create_fbx_count_fmt'),
                #creation.fbxFiles))
            im.SameLine()
            if im.Button(lang.L('swl_catalog_create_clear_fbx') ..
                    '##swlCatalogCreateClearFbx') then
                resetCatalogCreationPreview(state)
                creation.fbxFiles = {}
            end
            local showCount = math.min(#creation.fbxFiles, 5)
            for index = 1, showCount do
                im.TextDisabled(context.tUtil.getShortName(creation.fbxFiles[index]))
                im.SameLine()
                if im.Button(lang.L('swl_catalog_create_remove_fbx') ..
                        '##swlCatalogCreateRemove' .. tostring(index)) then
                    resetCatalogCreationPreview(state)
                    table.remove(creation.fbxFiles, index)
                    break
                end
            end
            if #creation.fbxFiles > showCount then
                im.TextDisabled(string.format(lang.L('swl_catalog_create_fbx_more_fmt'),
                    #creation.fbxFiles - showCount))
            end
        end
        im.TextWrapped(lang.L('swl_catalog_create_custom_help'))
    end
    local verifySha256 = im.Checkbox(
        lang.L('swl_catalog_create_verify_sha256'), creation.verifySha256)
    if verifySha256 ~= creation.verifySha256 then
        resetCatalogCreationPreview(state)
        creation.verifySha256 = verifySha256
    end
    im.EndDisabled()

    local canBuild = not creationRunning and
        ((creation.modeIndex == CATALOG_INPUT_MODE_PACKAGE and creation.packageRoot ~= '') or
        (creation.modeIndex == CATALOG_INPUT_MODE_CUSTOM and creation.sourceRoot ~= '' and
            (creation.fileModeIndex ~= 2 or #creation.fbxFiles > 0)))
    im.BeginDisabled(not canBuild)
    local buildLabel = creation.status == 'ready' and
        lang.L('swl_catalog_create_rebuild_preview') or lang.L('swl_catalog_create_preview')
    if im.Button(buildLabel .. '##swlCatalogCreatePreview') then
        local started, startError = startCatalogCreationPreview(state, context)
        if not started then
            creation.status = 'error'
            creation.statusMessage = tostring(startError or 'catalog_generation_failed')
        end
    end
    im.EndDisabled()
    if creation.status == 'running' then
        if creation.progressTotal > 0 then
            im.TextWrapped(string.format(lang.L('swl_catalog_create_progress_fmt'),
                creation.progressCurrent, creation.progressTotal, creation.progressName))
        else
            im.Text(lang.L('swl_catalog_create_generating'))
        end
        im.SameLine()
        if im.Button(lang.L('swl_catalog_create_cancel') .. '##swlCatalogCreateCancel') then
            cancelCatalogCreation(state)
        end
        if creation.statusMessage ~= '' then
            im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
                catalogCreationErrorText(creation, lang))
        end
    elseif creation.status == 'canceling' then
        im.Text(lang.L('swl_catalog_create_canceling'))
    elseif creation.status == 'canceled' then
        im.TextDisabled(lang.L('swl_catalog_create_canceled'))
    elseif creation.status == 'ready' then
        im.TextWrapped(string.format(lang.L('swl_catalog_create_summary_fmt'),
            creation.entryCount, creation.motionCount, creation.staticPoseCount,
            creation.categorizedCount, creation.metadataMatched))
        if creation.metadataMatched < creation.entryCount then
            im.TextWrapped(lang.L('swl_catalog_create_basic_records_note'))
        end
        local found = lang.L('swl_catalog_create_csv_found')
        local missing = lang.L('swl_catalog_create_csv_missing')
        im.TextWrapped(string.format(lang.L('swl_catalog_create_csv_summary_fmt'),
            creation.hasMetadataCsv and found or missing,
            creation.hasParametersCsv and found or missing,
            creation.hasChecksumCsv and found or missing,
            creation.hasStaticCsv and found or missing))
        if im.Button(lang.L('swl_catalog_create_categories_button') ..
                '##swlCatalogCreateCategories') then
            im.OpenPopup('swlCatalogCategoryRules')
        end
        im.SameLine()
        if im.Button(lang.L('swl_catalog_create_save') .. '##swlCatalogCreateSave') then
            local saved, saveError = writeCatalogPreview(state, context)
            if not saved and saveError ~= 'catalog_save_canceled' then
                creation.status = 'error'
                creation.statusMessage = tostring(saveError or 'catalog_write_failed')
            end
        end
    elseif creation.status == 'error' then
        im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
            catalogCreationErrorText(creation, lang))
    end
    drawCategoryRulesModal(state, context)
end

local function drawExtractionControls(state, context)
    local im, lang = context.imGui, context.lang
    local extraction = state.extraction
    im.Separator()
    im.Text(string.format(lang.L('swl_catalog_apply_extract_selected_count_fmt'),
        extraction.selectedCount))
    im.BeginDisabled(extraction.status == 'running')
    if im.Button(lang.L('swl_catalog_apply_extract_select_page') ..
            '##swlCatalogExtractSelectPage') then
        M.selectMissingOnPage(state)
    end
    if im.Button(lang.L('swl_catalog_apply_extract_select_filtered') ..
            '##swlCatalogExtractSelectFiltered') then
        M.selectMissingFiltered(state)
    end
    im.EndDisabled()

    local canStart = extraction.status ~= 'running' and extraction.selectedCount > 0 and
        (state.sourceCounts.available or 0) > 0
    im.BeginDisabled(not canStart)
    if im.Button(string.format(lang.L('swl_catalog_apply_extract_selected_fmt'),
            extraction.selectedCount) .. '##swlCatalogExtractStart') then
        local started, startError = M.startExtraction(state, context)
        if not started then
            extraction.lastErrorName = ''
            extraction.lastError = tostring(startError or 'extraction_start_failed')
        end
    end
    im.EndDisabled()
    if extraction.status == 'running' then
        local current = extraction.currentEntry
        if current then
            im.TextWrapped(string.format(lang.L('swl_catalog_apply_extract_progress_fmt'),
                extraction.nextIndex, extraction.total, current.name))
            if extraction.job and (tonumber(extraction.job.progress) or 0) > 0 then
                im.Text(string.format(lang.L('swl_catalog_apply_extract_item_progress_fmt'),
                    math.floor(extraction.job.progress * 100 + 0.5)))
            end
        else
            im.Text(string.format(lang.L('swl_catalog_apply_extract_progress_fmt'),
                extraction.nextIndex, extraction.total, '...'))
        end
        im.SameLine()
        if im.Button(lang.L('swl_catalog_apply_extract_cancel') ..
                '##swlCatalogExtractCancel') then
            M.cancelExtraction(state)
        end
    elseif extraction.status == 'completed' or extraction.status == 'completed_with_errors' then
        im.Text(string.format(lang.L('swl_catalog_apply_extract_done_fmt'),
            extraction.completed, extraction.failed))
    elseif extraction.status == 'canceled' then
        im.Text(string.format(lang.L('swl_catalog_apply_extract_canceled_fmt'),
            extraction.completed, extraction.failed))
    end
    if extraction.lastError ~= '' then
        local errorKeys = {
            source_root_missing = 'swl_catalog_apply_extract_error_source_root_missing',
            source_fbx_missing = 'swl_catalog_apply_extract_error_source_fbx_missing',
            payload_axis_invalid = 'swl_catalog_apply_extract_error_payload_axis_invalid',
            source_hash_mismatch = 'swl_catalog_apply_extract_error_source_hash_mismatch',
            blender_importer_unavailable = 'swl_catalog_apply_extract_error_blender_unavailable',
        }
        local errorCode = extraction.lastError:match('^([%w_]+)')
        local errorKey = errorKeys[errorCode]
        local errorText = errorKey and lang.L(errorKey) or extraction.lastError
        if extraction.lastErrorName ~= '' then
            errorText = extraction.lastErrorName .. ': ' .. errorText
        end
        im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
            lang.L('swl_catalog_apply_extract_last_error') .. errorText)
    end
end

function M.draw(state, context)
    local im, lang = context.imGui, context.lang
    updateExtraction(state, context)
    updateCatalogCreation(state, context)
    if not state.catalog then
        im.TextWrapped(lang.L('swl_catalog_apply_intro'))
        im.BeginDisabled(state.catalogCreation.status == 'running' or
            state.catalogCreation.status == 'canceling')
        if im.Button(lang.L('swl_catalog_apply_load_catalog') .. '##swlCatalogApplyLoad') then
            chooseCatalog(state, context)
        end
        im.SameLine()
        if im.Button(lang.L('swl_catalog_create_button') .. '##swlCatalogCreateOpen') then
            state.catalogCreation.open = not state.catalogCreation.open
        end
        im.EndDisabled()
        drawCatalogCreation(state, context)
        if state.loadError then
            im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
                lang.L('swl_catalog_apply_error') .. ': ' .. tostring(state.loadError))
        end
        return
    end

    im.TextDisabled(string.format(lang.L('swl_catalog_apply_catalog_summary_fmt'),
        context.tUtil.getShortName(state.catalogPath), state.catalog.totals.entryCount,
        state.catalog.totals.motionCount, state.catalog.totals.staticPoseCount))
    im.BeginDisabled(state.extraction.status == 'running' or
        state.catalogCreation.status == 'running' or
        state.catalogCreation.status == 'canceling')
    if im.Button(lang.L('swl_catalog_apply_change_catalog') .. '##swlCatalogApplyChange') then
        chooseCatalog(state, context)
    end
    im.SameLine()
    if im.Button(lang.L('swl_catalog_create_button') .. '##swlCatalogCreateOpen') then
        state.catalogCreation.open = not state.catalogCreation.open
    end
    im.SameLine()
    if im.Button(lang.L('swl_catalog_apply_source_folder') .. '##swlCatalogApplySourceFolder') then
        chooseSourceRoot(state, context)
    end
    im.EndDisabled()
    if state.sourceRootOverride then
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_source_root_override_fmt'),
            state.sourceRoot))
        im.SameLine()
        im.BeginDisabled(state.extraction.status == 'running')
        if im.Button(lang.L('swl_catalog_apply_source_use_catalog') ..
                '##swlCatalogApplyUseDetectedSource') then
            M.setSourceRoot(state, state.defaultSourceRoot)
        end
        im.EndDisabled()
    else
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_source_root_fmt'),
            state.defaultSourceRoot))
    end
    im.Text(string.format(lang.L('swl_catalog_apply_source_counts_fmt'),
        state.sourceCounts.available, state.catalog.totals.entryCount))
    im.BeginDisabled(state.extraction.status == 'running')
    if im.Button(lang.L('swl_catalog_apply_payload_folder') .. '##swlCatalogApplyFolder') then
        choosePayloadRoot(state, context)
    end
    im.EndDisabled()
    if state.payloadRootOverride then
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_payload_root_override_fmt'),
            state.payloadRoot))
        im.SameLine()
        im.BeginDisabled(state.extraction.status == 'running')
        if im.Button(lang.L('swl_catalog_apply_payload_use_catalog') ..
                '##swlCatalogApplyUseCatalogFolder') then
            M.setPayloadRoot(state, state.defaultPayloadRoot, context)
        end
        im.EndDisabled()
    else
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_payload_root_fmt'),
            state.defaultPayloadRoot))
    end
    local counts = state.payloadCounts
    im.Text(string.format(lang.L('swl_catalog_apply_payload_counts_fmt'),
        counts.available, counts.missing))
    drawCatalogCreation(state, context)

    local kinds = kindItems(lang)
    im.PushItemWidth(190)
    local typeChanged, kindIndex = im.Combo(lang.L('swl_catalog_apply_type'),
        state.kindIndex, kinds, -1)
    im.PopItemWidth()
    if typeChanged then updateKind(state, kindIndex, context) end
    im.PushItemWidth(CATALOG_FIELD_WIDTH)
    local categoryChanged, categoryIndex = im.Combo(lang.L('swl_catalog_apply_category'),
        state.categoryIndex, state.categoryItems, -1)
    im.PopItemWidth()
    if categoryChanged then updateCategory(state, categoryIndex) end
    im.PushItemWidth(CATALOG_FIELD_WIDTH)
    local queryChanged, query = im.InputText(lang.L('swl_catalog_apply_search'),
        state.query)
    im.PopItemWidth()
    if queryChanged then
        state.query = query
        state.page = 1
        rebuildFilter(state)
    end
    drawEntryList(state, context)
    drawExtractionControls(state, context)

    local ready = context.editor.bindReport and context.editor.bindReport.valid == true and
        context.editor.meshD ~= nil
    if not ready then state.targetReady = false end
    if not state.targetReady then
        im.TextColored({r = 1, g = 0.55, b = 0.2, a = 1},
            lang.L('swl_catalog_apply_target_required'))
    end
    drawSelected(state, context)
end

return M
