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

local M = {}
local PAGE_SIZE = 24
local SEARCH_FIELD_WIDTH = 360
local CLIP_NAME_FIELD_WIDTH = 360
local ENTRY_LIST_WIDTH = 680

local function pathDirectory(path)
    return type(path) == 'string' and path:match('^(.*)[/\\]') or nil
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

local function countPayloads(catalog)
    local available, missing = 0, 0
    for _, entry in ipairs(catalog and catalog.entries or {}) do
        if entry.payloadAvailable then available = available + 1 else missing = missing + 1 end
    end
    return {available = available, missing = missing}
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
    return {
        entry = entry,
        clip = clip,
        payload = payload,
        analysis = analysis,
        previewClipName = '__catalog_preview_' .. entry.id:sub(1, 8) .. '_' ..
            tostring(state.clipIndex),
    }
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
    }
end

function M.loadCatalog(state, path, payloadRoot, context)
    if type(path) ~= 'string' or path == '' then return false, 'invalid_catalog_path' end
    local catalogDirectory = pathDirectory(path) or '.'
    payloadRoot = payloadRoot or catalogDirectory
    local catalog, loadError = Catalog.load(path, {payloadRoot = payloadRoot})
    if not catalog then return false, loadError or 'catalog_load_failed' end
    if state.activePreviewClipName then M.cancelPreview(state, context) end
    state.catalog = catalog
    state.catalogPath = path
    state.defaultPayloadRoot = catalogDirectory
    state.payloadRoot = payloadRoot
    state.payloadRootOverride = payloadRoot ~= catalogDirectory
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
    state.payloadCounts = countPayloads(catalog)
    state.loadError = nil
    clearCandidateData(state)
    resetManualMap(state)
    rebuildCategories(state, context.lang)
    rebuildFilter(state)
    return true
end

function M.setPayloadRoot(state, path, context)
    if not state.catalog or type(path) ~= 'string' or path == '' then return false end
    local selectedEntry = state.catalog.byId[state.selectedEntryId]
    releaseActivePreview(state, context)
    clearCandidateData(state)
    state.sourceData = nil
    state.sourceDataId = nil
    resetManualMap(state)
    state.payloadRoot = path
    state.payloadRootOverride = path ~= state.defaultPayloadRoot
    Catalog.scanAvailability(state.catalog, nil, path)
    state.payloadCounts = countPayloads(state.catalog)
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

function M.selectEntry(state, entry, context)
    if not entry then return false end
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
    state.selectedEntryId = entry.id
    state.selectedName = entry.name
    state.clipIndex = 1
    state.previewError = nil
    if entry.payloadAvailable ~= true then
        state.previewError = 'payload_missing'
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

function M.cancelPreview(state, context)
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
    state.selectedEntryId = nil
    state.selectedName = ''
end

function M.leave(state, context)
    M.cancelPreview(state, context)
end

function M.shutdown(state, context)
    releaseActivePreview(state, context)
    clearCandidateData(state)
    resetManualMap(state)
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
    local path = context.openFolder(state.payloadRoot ~= '' and state.payloadRoot or '.')
    if not path or path == '' then return end
    M.setPayloadRoot(state, path, context)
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
            local label = entry.name .. (entry.payloadAvailable and '' or
                ' [' .. lang.L('swl_catalog_apply_missing_short') .. ']') .. '##' .. entry.id
            if im.Selectable(label, selected) then M.selectEntry(state, entry, context) end
            im.SameLine()
            im.TextDisabled(Catalog.displayCategory(entry,
                lang.L('swl_catalog_apply_uncategorized')))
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
        local errorKey = state.previewError == 'no_pairs' and
            'swl_catalog_apply_no_pairs' or state.previewError == 'saved_map_missing' and
            'swl_catalog_apply_saved_map_missing' or
            state.previewError == 'source_axis_not_processed' and
            'swl_catalog_apply_source_axis_not_processed' or nil
        local errorText = errorKey and lang.L(errorKey) or
            lang.L('swl_catalog_apply_error') .. ': ' .. tostring(state.previewError)
        im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
            errorText)
    end
    if state.candidate then
        local analysis = state.candidate.analysis or {}
        im.Text(string.format(lang.L('swl_catalog_apply_mapping_summary_fmt'),
            analysis.mappedBoneCount or analysis.boneCount or 0,
            analysis.unmappedSourceBoneCount or 0,
            analysis.unmappedTargetBoneCount or 0,
            #state.candidate.payload))
        if #state.sourceData.clips > 1 then
            local names = {}
            for index, clip in ipairs(state.sourceData.clips) do
                names[index] = clip.name or ('Clip ' .. tostring(index))
            end
            local changed, index = im.Combo(lang.L('swl_catalog_apply_source_clip'),
                state.clipIndex, names, -1)
            if changed then
                state.clipIndex = index
                state.selectedName = entry.name .. ' / ' ..
                    (state.sourceData.clips[index].name or tostring(index))
                M.refreshSelected(state, context)
            end
        end
    end
    im.PushItemWidth(CLIP_NAME_FIELD_WIDTH)
    local nameChanged, name = im.InputText(lang.L('swl_catalog_apply_clip_name'),
        state.selectedName, 256)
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

function M.draw(state, context)
    local im, lang = context.imGui, context.lang
    if not state.catalog then
        im.TextWrapped(lang.L('swl_catalog_apply_intro'))
        if im.Button(lang.L('swl_catalog_apply_load_catalog') .. '##swlCatalogApplyLoad') then
            chooseCatalog(state, context)
        end
        if state.loadError then
            im.TextColored({r = 1, g = 0.45, b = 0.25, a = 1},
                lang.L('swl_catalog_apply_error') .. ': ' .. tostring(state.loadError))
        end
        return
    end

    im.TextDisabled(string.format(lang.L('swl_catalog_apply_catalog_summary_fmt'),
        context.tUtil.getShortName(state.catalogPath), state.catalog.totals.entryCount,
        state.catalog.totals.motionCount, state.catalog.totals.staticPoseCount))
    if im.Button(lang.L('swl_catalog_apply_change_catalog') .. '##swlCatalogApplyChange') then
        chooseCatalog(state, context)
    end
    im.SameLine()
    if im.Button(lang.L('swl_catalog_apply_payload_folder') .. '##swlCatalogApplyFolder') then
        choosePayloadRoot(state, context)
    end
    if state.payloadRootOverride then
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_payload_root_override_fmt'),
            state.payloadRoot))
        im.SameLine()
        if im.Button(lang.L('swl_catalog_apply_payload_use_catalog') ..
                '##swlCatalogApplyUseCatalogFolder') then
            M.setPayloadRoot(state, state.defaultPayloadRoot, context)
        end
    else
        im.TextDisabled(string.format(lang.L('swl_catalog_apply_payload_root_fmt'),
            state.defaultPayloadRoot))
    end
    local counts = state.payloadCounts or countPayloads(state.catalog)
    state.payloadCounts = counts
    im.Text(string.format(lang.L('swl_catalog_apply_payload_counts_fmt'),
        counts.available, counts.missing))

    local kinds = kindItems(lang)
    im.PushItemWidth(190)
    local typeChanged, kindIndex = im.Combo(lang.L('swl_catalog_apply_type'),
        state.kindIndex, kinds, -1)
    im.PopItemWidth()
    if typeChanged then updateKind(state, kindIndex, context) end
    im.PushItemWidth(300)
    local categoryChanged, categoryIndex = im.Combo(lang.L('swl_catalog_apply_category'),
        state.categoryIndex, state.categoryItems, -1)
    im.PopItemWidth()
    if categoryChanged then updateCategory(state, categoryIndex) end
    im.PushItemWidth(SEARCH_FIELD_WIDTH)
    local queryChanged, query = im.InputText(lang.L('swl_catalog_apply_search'),
        state.query, 256)
    im.PopItemWidth()
    if queryChanged then
        state.query = query
        state.page = 1
        rebuildFilter(state)
    end
    drawEntryList(state, context)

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
