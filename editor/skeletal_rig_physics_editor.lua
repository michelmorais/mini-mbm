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

   Rig physics authoring controls shared by the skeletal and Physics editors.

   The caller selects the allowed target kinds; the module edits backend-neutral collider
   definitions and leaves runtime bodies to the selected editor or physics plugin.

]]--

local M = {}
local model = require 'rig_physics_model'

local MOTION_MODES = {'follow_pose', 'kinematic', 'dynamic'}
local DEFAULT_TARGET_KINDS = {'bone', 'socket'}

local function quaternionAngleZDegrees(rotation)
    rotation = rotation or {}
    local x, y = rotation.x or 0, rotation.y or 0
    local z, w = rotation.z or 0, rotation.w or 1
    return math.deg(math.atan(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)))
end

local function zRotationQuaternion(degrees)
    local halfAngle = math.rad(degrees) * 0.5
    return {x=0, y=0, z=math.sin(halfAngle), w=math.cos(halfAngle)}
end

local function targetList(targets, kind)
    if targets and targets.bones then
        local key=kind=='bone' and 'bones' or kind=='part' and 'parts' or
            kind=='socket' and 'sockets' or nil
        return key and targets[key] or {}
    end
    return kind == 'bone' and (targets or {}) or {}
end

local function targetKindAllowed(kind, targetKinds)
    if not targetKinds then return true end
    for _, allowedKind in ipairs(targetKinds) do
        if allowedKind == kind then return true end
    end
    return false
end

local function colliderAllowed(collider, targetKinds)
    local target = collider and collider.target
    local targetEnd = collider and collider.targetEnd
    return target and targetKindAllowed(target.kind, targetKinds) and
        (not targetEnd or targetKindAllowed(targetEnd.kind, targetKinds)) or false
end

local function targetLabel(target)
    return target and (target.name or target.label) or '<unnamed>'
end

local function targetIndexById(targets, kind, id)
    for index, target in ipairs(targetList(targets, kind)) do
        local targetId=target.id or target.boneId
        if targetId == id then return index end
    end
    return nil
end

local function defaultDraft(targetKind)
    return {targetKind=targetKind or 'bone', targetIndex=1, targetEndIndex=0, useEnd=false, shape='capsule',
        dimensions={radius=0.1, length=1, x=1, y=1, z=1},
        motion='follow_pose', authority='pose', bodyType='kinematic', sensor=false, autoSize=true, suggestedRadius=0.1,
        suggestedLength=1, offset={x=0,y=0,z=0}, rotationZ=0, rotationEdited=false, base=nil, id=nil}
end

local function selectedIndex(authoring)
    if not authoring.selectedId then return 0 end
    for index, collider in ipairs(authoring.data.colliders) do
        if collider.id == authoring.selectedId then return index end
    end
    return 0
end

local function draftFromCollider(collider, targets)
    local draft = defaultDraft()
    draft.id = collider.id
    draft.base = model.copy(collider)
    draft.targetKind = collider.target.kind or 'bone'
    local targetIndex=targetIndexById(targets,draft.targetKind,collider.target.id)
    local targetEndIndex=collider.targetEnd and
        targetIndexById(targets,draft.targetKind,collider.targetEnd.id) or nil
    draft.targetIndex = targetIndex or 0
    draft.targetEndIndex = targetEndIndex or 0
    draft.unresolvedTarget = targetIndex == nil or (collider.targetEnd ~= nil and targetEndIndex == nil)
    draft.useEnd = draft.targetEndIndex > 0
    draft.shape = collider.shape
    draft.dimensions = model.copy(collider.dimensions)
    draft.motion = collider.motion or 'follow_pose'
    draft.authority = collider.authority
    draft.bodyType = collider.bodyType
    model.normalizeMotion(draft)
    draft.sensor = collider.sensor ~= false
    draft.autoSize = false
    draft.offset = model.copy(collider.offset or {x=0,y=0,z=0})
    draft.rotationZ = quaternionAngleZDegrees(collider.rotation)
    draft.rotationEdited = false
    return draft
end

local function boneHead(bone)
    return bone and {x=bone.x or 0, y=bone.y or 0, z=bone.z or 0} or nil
end

local function boneTail(bone)
    if not bone then return nil end
    local matrix = bone.globalMatrix or {}
    local offset = bone.tailOffset or {x=0, y=math.max(bone.length or 0, 0.001), z=0}
    return {x=(matrix[13] or bone.x or 0) + (matrix[1] or 1) * (offset.x or 0) +
            (matrix[5] or 0) * (offset.y or 0) + (matrix[9] or 0) * (offset.z or 0),
        y=(matrix[14] or bone.y or 0) + (matrix[2] or 0) * (offset.x or 0) +
            (matrix[6] or 1) * (offset.y or 0) + (matrix[10] or 0) * (offset.z or 0),
        z=(matrix[15] or bone.z or 0) + (matrix[3] or 0) * (offset.x or 0) +
            (matrix[7] or 0) * (offset.y or 0) + (matrix[11] or 1) * (offset.z or 0)}
end

local function targetEndpoints(target)
    if not target then return nil, nil end
    if target.kind == 'bone' or (target.head == nil and target.tail == nil) then
        return boneHead(target), boneTail(target)
    end
    return target.head, target.tail or target.head
end

local function suggestDimensions(draft, targets)
    local list=targetList(targets,draft.targetKind)
    local startTarget = list[draft.targetIndex]
    local endTarget = draft.useEnd and list[draft.targetEndIndex] or nil
    local start, startTail = targetEndpoints(startTarget)
    local finish = endTarget and select(1,targetEndpoints(endTarget)) or startTail
    if not start or not finish then return end
    local dx, dy, dz = finish.x - start.x, finish.y - start.y, finish.z - start.z
    local span = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.001)
    local authoredRadius = math.max(tonumber(startTarget.radius) or 0,
        tonumber(endTarget and endTarget.radius) or 0)
    local radius = math.max(authoredRadius, span * 0.08, 0.001)
    draft.suggestedRadius = radius
    draft.suggestedLength = span
    if not draft.autoSize then return end
    if draft.shape == 'cube' then
        draft.dimensions = {x=radius * 2, y=span, z=radius * 2}
    elseif draft.shape == 'sphere' then
        draft.dimensions = {radius=radius}
    elseif draft.shape == 'triangle' then
        draft.dimensions = {x=radius * 2, y=span, z=0}
    else
        draft.dimensions = {radius=radius, length=span}
    end
end

local function draftFor(authoring, targets, allowedTargetKinds)
    local index = selectedIndex(authoring)
    if index > 0 then
        local draft = draftFromCollider(authoring.data.colliders[index], targets)
        return draft
    end
    local targetKind = allowedTargetKinds[1] or 'bone'
    local draft = defaultDraft(targetKind)
    draft.targetEndIndex = targetKind == 'bone' and #targetList(targets,'bone') > 1 and 2 or 0
    draft.useEnd = false
    return draft
end

local function syncDraft(authoring, targets, allowedTargetKinds)
    local signature = tostring(authoring.selectedId or '<new>') .. ':' ..
        table.concat(allowedTargetKinds, ',') .. ':' ..
        tostring(#targetList(targets,'bone')) .. ':' .. tostring(#targetList(targets,'part')) .. ':' ..
        tostring(#targetList(targets,'socket'))
    if authoring.draftSignature ~= signature then
        authoring.draft = draftFor(authoring, targets, allowedTargetKinds)
        authoring.draftSignature = signature
        suggestDimensions(authoring.draft, targets)
    end
end

local function targetFromDraft(draft, targets, index)
    local target = targetList(targets,draft.targetKind)[index]
    local id=target and (target.id or target.boneId) or nil
    if not target or id == nil then return nil end
    local result = {kind=draft.targetKind, id=id}
    if draft.targetKind == 'bone' and target.tailOffset then
        result.tailOffset = model.copy(target.tailOffset)
    end
    return result
end

local function makeDefinition(draft, targets)
    if draft.unresolvedTarget then return nil, 'rig_physics_target_not_found' end
    local target = targetFromDraft(draft, targets, draft.targetIndex)
    if not target then return nil, 'rig_physics_invalid_target' end
    local definition = model.copy(draft.base or {})
    definition.id = draft.id
    definition.target = target
    definition.targetEnd = draft.useEnd and targetFromDraft(draft, targets, draft.targetEndIndex) or nil
    definition.shape = draft.shape
    definition.dimensions = model.copy(draft.dimensions)
    definition.motion = draft.motion
    definition.authority = draft.authority
    definition.bodyType = draft.bodyType
    definition.sensor = draft.sensor
    definition.offset = model.copy(draft.offset or {x=0,y=0,z=0})
    definition.enabled = definition.enabled ~= false
    if draft.rotationEdited then
        definition.rotation = zRotationQuaternion(draft.rotationZ or 0)
    else
        definition.rotation = definition.rotation or {x=0, y=0, z=0, w=1}
    end
    definition.scale = definition.scale or {x=1, y=1, z=1}
    return definition
end

local function shapeEntries(lang, sprite2d)
    if sprite2d then
        return {
            {value='cube', label=lang.L('rectangle')},
            {value='sphere', label=lang.L('circle')},
            {value='triangle', label=lang.L('triangle')},
            {value='capsule', label=lang.L('swl_rig_physics_shape_capsule')},
        }
    end
    return {
        {value='cube', label=lang.L('swl_rig_physics_shape_cube')},
        {value='sphere', label=lang.L('swl_rig_physics_shape_sphere')},
        {value='capsule', label=lang.L('swl_rig_physics_shape_capsule')},
        {value='cylinder', label=lang.L('swl_rig_physics_shape_cylinder')},
    }
end

local function motionOptions(lang)
    return {lang.L('swl_rig_physics_motion_follow'), lang.L('swl_rig_physics_motion_kinematic'),
        lang.L('swl_rig_physics_motion_dynamic')}
end

local function optionIndex(options, value)
    for index, item in ipairs(options) do if item == value then return index end end
    return 1
end

local function mutate(callbacks, description, operation)
    if callbacks and callbacks.mutate then return callbacks.mutate(description, operation) end
    return true, operation()
end

function M.newState()
    return {data=model.new(), selectedId=nil, draft=nil, draftSignature=nil,
        renameInputId=nil, renameDraft='', renameErrorKey=nil,
        meshPath=nil, dirty=false, undo={}, redo={}, viewportBoneIndex=1,
        viewportEndpoint='start', visuals={}, visualsDirty=false, alwaysOnTop=true,
        highlightTarget=true, useAuthoringPose=false, visualCoordinateSystem='3d',
        offsetGizmo={axes={}}}
end

function M.reset(authoring, data, meshPath)
    M.destroyVisuals(authoring)
    authoring.data = data or model.new()
    authoring.meshPath = meshPath
    authoring.selectedId = nil
    authoring.draft = nil
    authoring.draftSignature = nil
    authoring.renameInputId = nil
    authoring.renameDraft = ''
    authoring.renameErrorKey = nil
    authoring.dirty = false
    authoring.undo = {}
    authoring.redo = {}
    authoring.viewportBoneIndex = 1
    authoring.viewportEndpoint = 'start'
    authoring.visuals = {}
    authoring.visualsDirty = false
    authoring.alwaysOnTop = true
    authoring.highlightTarget = true
    authoring.liveEdit = nil
    authoring.useAuthoringPose = false
    authoring.visualCoordinateSystem = authoring.visualCoordinateSystem or '3d'
end

local function finishLiveEdit(authoring, callbacks)
    local liveEdit = authoring.liveEdit
    if not liveEdit then return end
    if callbacks and callbacks.commitLive then callbacks.commitLive(liveEdit) end
    authoring.liveEdit = nil
end

local function applyLiveDefinition(authoring, bones, callbacks)
    if not authoring.selectedId then return false end
    local definition = makeDefinition(authoring.draft, bones)
    if not definition then return false end
    if not authoring.liveEdit then
        authoring.liveEdit={before=model.copy(authoring.data),
            descriptionKey='swl_history_rig_physics_update'}
    end
    local ok = pcall(function()
        model.updateCollider(authoring.data, authoring.selectedId, definition)
    end)
    if not ok then return false end
    authoring.dirty=true
    authoring.visualsDirty=true
    if authoring.offsetGizmo then authoring.offsetGizmo.colliderDirty=true end
    if callbacks and callbacks.changed then callbacks.changed() end
    return true
end

function M.selectBone(authoring, bones, index, endpoint)
    if not authoring or authoring.selectedId ~= nil or type(bones) ~= 'table' or
        not bones[index] then return false end
    local targets={bones=bones,parts={},sockets={}}
    local draft=authoring.draft or defaultDraft()
    authoring.draft=draft
    local previousKind=draft.targetKind
    draft.targetKind='bone'
    draft.unresolvedTarget=false
    if previousKind~='bone' or draft.targetIndex<1 then draft.targetIndex=index end
    local target = endpoint == 'end' and 'end' or 'start'
    authoring.viewportBoneIndex = index
    authoring.viewportEndpoint = target
    draft.autoSize = true
    if target == 'end' then
        draft.useEnd = true
        draft.targetEndIndex = index
    else
        draft.targetIndex = index
    end
    suggestDimensions(draft, targets)
    return true
end

function M.draw(authoring, targets, imgui, lang, callbacks)
    if not authoring or not authoring.data then return end
    callbacks = callbacks or {}
    targets = targets or {bones={},parts={},sockets={}}
    local allowedTargetKinds = callbacks.targetKinds or DEFAULT_TARGET_KINDS
    local totalTargets=0
    for _, kind in ipairs(allowedTargetKinds) do totalTargets=totalTargets+#targetList(targets,kind) end
    if authoring.selectedId then
        local selectedCollider
        for _, collider in ipairs(authoring.data.colliders) do
            if collider.id == authoring.selectedId then selectedCollider = collider; break end
        end
        if not colliderAllowed(selectedCollider, allowedTargetKinds) then
            finishLiveEdit(authoring, callbacks)
            authoring.selectedId = nil
            authoring.draftSignature = nil
        end
    end
    local helpKey=callbacks.helpKey or 'swl_rig_physics_help'
    local viewportHintKey=callbacks.viewportHintKey or 'swl_rig_physics_viewport_hint'
    local storageKey=callbacks.storageKey or 'swl_rig_physics_storage'
    local requiresTargetKey=callbacks.requiresTargetKey or 'swl_rig_physics_requires_skeleton'
    local targetLabelKey=callbacks.targetLabelKey or 'swl_rig_physics_target'
    local targetEndLabelKey=callbacks.targetEndLabelKey or 'swl_rig_physics_target_end'
    local comboWidth=callbacks.comboWidth or 168
    imgui.TextWrapped(lang.L(helpKey))
    imgui.TextDisabled(lang.L(viewportHintKey))
    if callbacks.showAuthoringPose ~= false then
        local useAuthoringPose=imgui.Checkbox(lang.L('swl_rig_physics_use_pose')..
            '##rigPhysicsUsePose',authoring.useAuthoringPose)
        if useAuthoringPose~=authoring.useAuthoringPose then
            authoring.useAuthoringPose=useAuthoringPose
            authoring.visualsDirty=true
            if callbacks and callbacks.poseChanged then callbacks.poseChanged() end
        end
    end
    if callbacks.showMappingHint ~= false then
        imgui.TextDisabled(lang.L('swl_rig_physics_mapping_xy'))
    end
    imgui.TextDisabled(lang.L(storageKey))
    authoring.alwaysOnTop = imgui.Checkbox(lang.L('swl_rig_physics_always_on_top') ..
        '##rigPhysicsAlwaysOnTop', authoring.alwaysOnTop)
    local previousHighlightTarget = authoring.highlightTarget
    authoring.highlightTarget = imgui.Checkbox(lang.L('swl_rig_physics_highlight_target') ..
        '##rigPhysicsHighlightTarget', authoring.highlightTarget)
    if previousHighlightTarget ~= authoring.highlightTarget and callbacks.highlightChanged then
        callbacks.highlightChanged(authoring.highlightTarget)
    end
    if totalTargets == 0 then
        imgui.TextWrapped(lang.L(requiresTargetKey))
        return
    end

    syncDraft(authoring, targets, allowedTargetKinds)
    local entries = {lang.L('swl_rig_physics_new')}
    local visibleColliders = {}
    for _, collider in ipairs(authoring.data.colliders) do
        if colliderAllowed(collider, allowedTargetKinds) then
            visibleColliders[#visibleColliders + 1] = collider
            entries[#entries + 1] = collider.id .. ' - ' .. collider.shape
        end
    end
    local current = 1
    for index, collider in ipairs(visibleColliders) do
        if collider.id == authoring.selectedId then current = index + 1; break end
    end
    imgui.PushItemWidth(comboWidth)
    local changed, selected = imgui.Combo(lang.L('swl_rig_physics_select') .. '##rigPhysicsSelect',
        current, entries, -1)
    imgui.PopItemWidth()
    if changed and selected then
        finishLiveEdit(authoring, callbacks)
        local colliderIndex=tonumber(selected) and math.tointeger(selected-1) or nil
        local collider=colliderIndex and visibleColliders[colliderIndex] or nil
        authoring.selectedId = selected == 1 and nil or collider and collider.id or nil
        authoring.draftSignature = nil
        syncDraft(authoring, targets, allowedTargetKinds)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end
    if imgui.Button(lang.L('swl_rig_physics_new') .. '##rigPhysicsNew') then
        finishLiveEdit(authoring, callbacks)
        authoring.selectedId = nil
        authoring.draftSignature = nil
        syncDraft(authoring, targets, allowedTargetKinds)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end

    if authoring.renameInputId ~= authoring.selectedId then
        authoring.renameInputId = authoring.selectedId
        authoring.renameDraft = authoring.selectedId or ''
        authoring.renameErrorKey = nil
    end
    if authoring.selectedId then
        imgui.PushItemWidth(comboWidth)
        local nameChanged, newName = imgui.InputText(lang.L('swl_rig_physics_name') ..
            '##rigPhysicsColliderName', authoring.renameDraft)
        imgui.PopItemWidth()
        if nameChanged then
            authoring.renameDraft = newName
            authoring.renameErrorKey = nil
        end
        imgui.TextDisabled(lang.L('swl_rig_physics_name_hint'))
        if imgui.Button(lang.L('swl_rig_physics_rename') .. '##rigPhysicsRename') then
            local newId = (authoring.renameDraft or ''):gsub('^%s+', ''):gsub('%s+$', '')
            if newId == '' then
                authoring.renameErrorKey = 'swl_rig_physics_name_empty'
            elseif #newId > 0xFFFF then
                authoring.renameErrorKey = 'swl_rig_physics_name_too_long'
            elseif newId == authoring.selectedId then
                authoring.renameDraft = newId
                authoring.renameErrorKey = nil
            elseif model.findCollider(authoring.data, newId) then
                authoring.renameErrorKey = 'swl_rig_physics_name_duplicate'
            else
                finishLiveEdit(authoring, callbacks)
                local previousId = authoring.selectedId
                local previousUndoCount = authoring.undo and #authoring.undo or 0
                local renamedOk, renamed = mutate(callbacks, 'swl_history_rig_physics_update', function()
                    return model.renameCollider(authoring.data, previousId, newId)
                end)
                if renamedOk and renamed then
                    if authoring.undo and #authoring.undo > previousUndoCount then
                        local undoEntry = authoring.undo[#authoring.undo]
                        undoEntry.hasSelectedId = true
                        undoEntry.selectedId = previousId
                    end
                    authoring.selectedId = renamed.id
                    authoring.draft.id = renamed.id
                    authoring.draftSignature = nil
                    authoring.renameInputId = renamed.id
                    authoring.renameDraft = renamed.id
                    authoring.renameErrorKey = nil
                    authoring.dirty = true
                    if callbacks.changed then callbacks.changed() end
                else
                    authoring.renameErrorKey = 'swl_rig_physics_rename_failed'
                end
            end
        end
        if authoring.renameErrorKey then
            imgui.TextColored({r=1,g=0.35,b=0.25,a=1}, lang.L(authoring.renameErrorKey))
        end
    end

    local draft = authoring.draft
    local kindNames = {}
    for _, kind in ipairs(allowedTargetKinds) do
        kindNames[#kindNames + 1] = lang.L('swl_rig_physics_target_' .. kind)
    end
    imgui.PushItemWidth(comboWidth)
    local kindChanged, kindIndex = imgui.Combo(lang.L('swl_rig_physics_target_kind') ..
        '##rigPhysicsTargetKind',optionIndex(allowedTargetKinds,draft.targetKind),kindNames,-1)
    imgui.PopItemWidth()
    if kindChanged and allowedTargetKinds[kindIndex] then
        finishLiveEdit(authoring,callbacks)
        draft.targetKind=allowedTargetKinds[kindIndex]
        draft.targetIndex=1; draft.targetEndIndex=0; draft.useEnd=false; draft.autoSize=true
        draft.unresolvedTarget=false
        suggestDimensions(draft,targets)
        applyLiveDefinition(authoring,targets,callbacks)
        finishLiveEdit(authoring,callbacks)
    end
    local targetOptionsList=targetList(targets,draft.targetKind)
    local targetOptions = {}
    for _, target in ipairs(targetOptionsList) do targetOptions[#targetOptions + 1] = targetLabel(target) end
    imgui.PushItemWidth(comboWidth)
    local selectedTargetLabelKey = callbacks.targetLabelKeys and
        callbacks.targetLabelKeys[draft.targetKind] or targetLabelKey
    local targetChanged, target = imgui.Combo(lang.L(selectedTargetLabelKey) .. '##rigPhysicsTarget',
        math.max(1, math.min(draft.targetIndex, #targetOptions)), targetOptions, -1)
    imgui.PopItemWidth()
    if targetChanged and targetOptionsList[target] then
        draft.targetIndex = target
        draft.unresolvedTarget=false
        draft.autoSize = true
        authoring.viewportBoneIndex = target
        authoring.viewportEndpoint = 'start'
        suggestDimensions(draft, targets)
        applyLiveDefinition(authoring,targets,callbacks)
        finishLiveEdit(authoring,callbacks)
        if callbacks.targetChanged then
            callbacks.targetChanged(draft.targetKind,target,targetOptionsList[target])
        end
    end
    local useEnd = imgui.Checkbox(lang.L('swl_rig_physics_use_end') .. '##rigPhysicsUseEnd', draft.useEnd)
    if useEnd ~= draft.useEnd then
        draft.useEnd = useEnd
        draft.autoSize = true
        suggestDimensions(draft, targets)
        applyLiveDefinition(authoring,targets,callbacks)
        finishLiveEdit(authoring,callbacks)
    end
    if draft.useEnd then
        imgui.PushItemWidth(comboWidth)
        local selectedTargetEndLabelKey = callbacks.targetEndLabelKeys and
            callbacks.targetEndLabelKeys[draft.targetKind] or targetEndLabelKey
        local endChanged, targetEnd = imgui.Combo(lang.L(selectedTargetEndLabelKey) .. '##rigPhysicsTargetEnd',
            math.max(1, math.min(draft.targetEndIndex > 0 and draft.targetEndIndex or draft.targetIndex, #targetOptions)),
            targetOptions, -1)
        imgui.PopItemWidth()
        if endChanged and targetOptionsList[targetEnd] then
            draft.targetEndIndex = targetEnd
            draft.unresolvedTarget=false
            draft.autoSize = true
            authoring.viewportBoneIndex = targetEnd
            authoring.viewportEndpoint = 'end'
            suggestDimensions(draft, targets)
            applyLiveDefinition(authoring,targets,callbacks)
            finishLiveEdit(authoring,callbacks)
        end
    end

    local availableShapeEntries = shapeEntries(lang, callbacks.sprite2d == true)
    local shapeNames = {}
    local shapeValues = {}
    for index, entry in ipairs(availableShapeEntries) do
        shapeNames[index] = entry.label
        shapeValues[index] = entry.value
    end
    imgui.PushItemWidth(comboWidth)
    local shapeChanged, shape = imgui.Combo(lang.L('swl_rig_physics_shape') .. '##rigPhysicsShape',
        optionIndex(shapeValues, draft.shape), shapeNames, -1)
    imgui.PopItemWidth()
    if shapeChanged and shapeValues[shape] then
        draft.shape = shapeValues[shape]
        draft.autoSize = true
        suggestDimensions(draft, targets)
    end

    local autoSize = imgui.Checkbox(lang.L('swl_rig_physics_auto_size') .. '##rigPhysicsAutoSize', draft.autoSize)
    if autoSize ~= draft.autoSize then
        draft.autoSize = autoSize
        if autoSize then suggestDimensions(draft, targets) end
    end

    imgui.PushItemWidth(120)
    local dimensionsChanged=false
    local dimensionsFinished=false
    if draft.shape == 'cube' then
        local xChanged, x = imgui.DragFloat(lang.L('swl_rig_physics_width') .. '##rigPhysicsWidth',
            draft.dimensions.x or 1, 0.01, 0.001, 0, '%.4f')
        local xFinished=imgui.IsItemDeactivatedAfterEdit()
        local yChanged, y = imgui.DragFloat(lang.L('swl_rig_physics_height') .. '##rigPhysicsHeight',
            draft.dimensions.y or 1, 0.01, 0.001, 0, '%.4f')
        local yFinished=imgui.IsItemDeactivatedAfterEdit()
        local zChanged, z = false, draft.dimensions.z or 1
        local zFinished=false
        if not callbacks.sprite2d then
            zChanged, z = imgui.DragFloat(lang.L('swl_rig_physics_depth') .. '##rigPhysicsDepth',
                draft.dimensions.z or 1, 0.01, 0.001, 0, '%.4f')
            zFinished=imgui.IsItemDeactivatedAfterEdit()
        end
        if xChanged then draft.dimensions.x = math.max(x,0.001); draft.autoSize = false; dimensionsChanged=true end
        if yChanged then draft.dimensions.y = math.max(y,0.001); draft.autoSize = false; dimensionsChanged=true end
        if zChanged then draft.dimensions.z = math.max(z,0.001); draft.autoSize = false; dimensionsChanged=true end
        dimensionsFinished=xFinished or yFinished or zFinished
    elseif draft.shape == 'triangle' then
        local xChanged, x = imgui.DragFloat(lang.L('swl_rig_physics_width') .. '##rigPhysicsWidth',
            draft.dimensions.x or 1, 0.01, 0.001, 0, '%.4f')
        local xFinished=imgui.IsItemDeactivatedAfterEdit()
        local yChanged, y = imgui.DragFloat(lang.L('swl_rig_physics_height') .. '##rigPhysicsHeight',
            draft.dimensions.y or 1, 0.01, 0.001, 0, '%.4f')
        local yFinished=imgui.IsItemDeactivatedAfterEdit()
        if xChanged then draft.dimensions.x = math.max(x,0.001); draft.autoSize = false; dimensionsChanged=true end
        if yChanged then draft.dimensions.y = math.max(y,0.001); draft.autoSize = false; dimensionsChanged=true end
        dimensionsFinished=xFinished or yFinished
    else
        local radiusChanged, radius = imgui.DragFloat(lang.L('swl_rig_physics_radius') .. '##rigPhysicsRadius',
            draft.dimensions.radius or 0.1, 0.01, 0.001, 0, '%.4f')
        local radiusFinished=imgui.IsItemDeactivatedAfterEdit()
        if radiusChanged then draft.dimensions.radius = math.max(radius,0.001); draft.autoSize = false; dimensionsChanged=true end
        dimensionsFinished=radiusFinished
        if draft.shape ~= 'sphere' then
            local lengthChanged, length = imgui.DragFloat(lang.L('swl_rig_physics_length') .. '##rigPhysicsLength',
                draft.dimensions.length or 1, 0.01, 0.001, 0, '%.4f')
            local lengthFinished=imgui.IsItemDeactivatedAfterEdit()
            if lengthChanged then draft.dimensions.length = math.max(length,0.001); draft.autoSize = false; dimensionsChanged=true end
            dimensionsFinished=dimensionsFinished or lengthFinished
        end
    end
    imgui.PopItemWidth()
    if dimensionsChanged then applyLiveDefinition(authoring,targets,callbacks) end
    if dimensionsFinished then finishLiveEdit(authoring,callbacks) end

    imgui.PushItemWidth(120)
    local rotationChanged, rotationZ = imgui.DragFloat(
        lang.L('swl_rig_physics_rotation_z') .. '##rigPhysicsRotationZ',
        draft.rotationZ or 0, 1, -180, 180, '%.1f')
    local rotationFinished = imgui.IsItemDeactivatedAfterEdit()
    imgui.PopItemWidth()
    if rotationChanged then
        draft.rotationZ = rotationZ
        draft.rotationEdited = true
        applyLiveDefinition(authoring,targets,callbacks)
    end
    if rotationFinished then finishLiveEdit(authoring,callbacks) end

    imgui.Text(lang.L('swl_rig_physics_offset'))
    imgui.PushItemWidth(120)
    local offsetChanged=false
    local offsetFinished=false
    for _,field in ipairs({'x','y','z'}) do
        local changed,value=imgui.DragFloat(field..'##rigPhysicsOffset'..field,
            draft.offset[field] or 0,0.01,0,0,'%.4f')
        local finished=imgui.IsItemDeactivatedAfterEdit()
        if changed then draft.offset[field]=value; offsetChanged=true end
        offsetFinished=offsetFinished or finished
    end
    imgui.PopItemWidth()
    if offsetChanged then applyLiveDefinition(authoring,targets,callbacks) end
    if offsetFinished then finishLiveEdit(authoring,callbacks) end

    local motionNames = motionOptions(lang)
    imgui.PushItemWidth(comboWidth)
    local motionChanged, motion = imgui.Combo(lang.L('swl_rig_physics_motion') .. '##rigPhysicsMotion',
        optionIndex(MOTION_MODES, draft.motion), motionNames, -1)
    imgui.PopItemWidth()
    if motionChanged and MOTION_MODES[motion] then
        model.setMotion(draft, MOTION_MODES[motion])
        if authoring.selectedId then
            applyLiveDefinition(authoring, targets, callbacks)
            finishLiveEdit(authoring, callbacks)
        end
    end
    if draft.authority == 'pose' then
        imgui.TextDisabled(lang.L('swl_rig_physics_motion_help_follow'))
    elseif draft.authority == 'external' then
        imgui.TextDisabled(lang.L('swl_rig_physics_motion_help_kinematic'))
    else
        imgui.TextDisabled(lang.L('swl_rig_physics_motion_help_dynamic'))
    end
    local sensor = imgui.Checkbox(lang.L('swl_rig_physics_sensor') .. '##rigPhysicsSensor', draft.sensor)
    if sensor ~= draft.sensor then
        draft.sensor = sensor
        if authoring.selectedId then
            applyLiveDefinition(authoring, targets, callbacks)
            finishLiveEdit(authoring, callbacks)
        end
    end
    local definition, definitionError = makeDefinition(draft, targets)
    if definition then
        local editing = authoring.selectedId ~= nil
        if not editing and imgui.Button(lang.L('swl_rig_physics_add') .. '##rigPhysicsCommit') then
            local ok, result = mutate(callbacks, 'swl_history_rig_physics_add', function()
                local collider = model.newCollider(authoring.data, definition)
                authoring.selectedId = collider.id
                authoring.draftSignature = nil
                return collider
            end)
            if ok ~= false then
                authoring.dirty = true
                if callbacks and callbacks.changed then callbacks.changed() end
            end
        end
        if editing then
            if imgui.Button(lang.L('swl_rig_physics_remove') .. '##rigPhysicsRemove') then
                finishLiveEdit(authoring, callbacks)
                local removedOk, removed = mutate(callbacks, 'swl_history_rig_physics_remove', function()
                    return model.removeCollider(authoring.data, authoring.selectedId)
                end)
                if removedOk and removed then
                    authoring.selectedId = nil
                    authoring.draftSignature = nil
                    authoring.dirty = true
                    if callbacks and callbacks.changed then callbacks.changed() end
                end
            end
            imgui.TextDisabled(lang.L('swl_rig_physics_live_update'))
        end
    else
        imgui.TextColored({r=1,g=0.35,b=0.25,a=1}, tostring(definitionError))
    end
    imgui.Separator()
    imgui.Text(string.format(lang.L('swl_rig_physics_count'), #visibleColliders))
    if callbacks and (callbacks.undo or callbacks.redo) then
        imgui.BeginDisabled(callbacks.canUndo ~= true)
        if imgui.Button(lang.L('swl_rig_physics_undo') .. '##rigPhysicsUndo') then callbacks.undo() end
        imgui.EndDisabled()
        imgui.SameLine()
        imgui.BeginDisabled(callbacks.canRedo ~= true)
        if imgui.Button(lang.L('swl_rig_physics_redo') .. '##rigPhysicsRedo') then callbacks.redo() end
        imgui.EndDisabled()
    end
end

local function length(x, y, z)
    return math.sqrt(x * x + y * y + z * z)
end

local function normalize(x, y, z)
    local size = length(x, y, z)
    if size <= 1e-8 then return nil end
    return {x=x / size, y=y / size, z=z / size}
end

local function addPoint(points, x, y, z)
    points[#points + 1] = x
    points[#points + 1] = y
    points[#points + 1] = z
end

local function addEdge(points, a, b)
    addPoint(points, a.x, a.y, a.z)
    addPoint(points, b.x, b.y, b.z)
end

local function findTarget(targets, kind, id)
    for _, target in ipairs(targetList(targets,kind)) do
        local targetId=target.id or target.boneId
        if targetId == id then return target end
    end
    return nil
end

local function boneEndpoints(bone)
    if not bone then return nil, nil end
    local head = {x=bone.x or 0, y=bone.y or 0, z=bone.z or 0}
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

local function colliderAxis(collider, targets, resolvedStartTarget, resolvedEndTarget)
    local startTarget = resolvedStartTarget or
        findTarget(targets,collider.target.kind,collider.target.id)
    local start, targetTail = targetEndpoints(startTarget)
    if not start then return nil end
    local finish = targetTail
    if collider.targetEnd then
        local endTarget = resolvedEndTarget or
            findTarget(targets,collider.targetEnd.kind,collider.targetEnd.id)
        local endHead = endTarget and select(1,targetEndpoints(endTarget)) or nil
        if endHead then finish = endHead end
    elseif startTarget.kind == 'part' and type(startTarget.matrix) == 'table' then
        -- Match runtime single-target resolution: the collider's own axis length
        -- starts at the evaluated pivot. The subset bounds are only a suggestion
        -- for authoring dimensions and are not the runtime collider endpoint.
        local dimensions = collider.dimensions or {}
        local axisLength
        if collider.shape == 'cube' or collider.shape == 'triangle' then
            axisLength = tonumber(dimensions.y)
        elseif collider.shape == 'capsule' or collider.shape == 'cylinder' then
            axisLength = tonumber(dimensions.length)
        end
        if axisLength and axisLength > 0 then
            local matrix = startTarget.matrix
            finish = {
                x=start.x + (matrix[5] or 0) * axisLength,
                y=start.y + (matrix[6] or 1) * axisLength,
                z=start.z + (matrix[7] or 0) * axisLength,
            }
        end
    elseif startTarget.kind == 'socket' and type(startTarget.axis) == 'table' then
        -- Box2D resolves a single socket target from the socket origin along
        -- the socket's local +Y axis by the collider's configured length. The
        -- target's short head/tail segment is only a selection hint, so do not
        -- use its midpoint as the capsule center.
        local dimensions = collider.dimensions or {}
        local axisLength
        if collider.shape == 'cube' or collider.shape == 'triangle' then
            axisLength = tonumber(dimensions.y)
        elseif collider.shape == 'capsule' or collider.shape == 'cylinder' then
            axisLength = tonumber(dimensions.length)
        end
        if axisLength and axisLength > 0 then
            local targetAxis = startTarget.axis
            local distance = axisLength * (tonumber(startTarget.axisScale) or 1)
            finish = {
                x=start.x + (targetAxis.x or 0) * distance,
                y=start.y + (targetAxis.y or 1) * distance,
                z=start.z + (targetAxis.z or 0) * distance,
            }
        else
            finish = {x=start.x,y=start.y,z=start.z}
        end
    end
    local dx, dy, dz = finish.x - start.x, finish.y - start.y, finish.z - start.z
    local axis = normalize(dx, dy, dz) or {x=0, y=1, z=0}
    return start, finish, axis
end

local function basis(axis)
    -- Keep the authoring dimensions stable for the XY rig: X is the transverse
    -- width, Y is the bone-axis length, and Z is the depth. Project world +Z
    -- onto the plane perpendicular to the bone, then derive the width axis.
    -- The previous cross-product reference selected Z as width for a vertical
    -- bone, making the width/depth fields appear swapped in the viewport.
    local dot = axis.z
    local forward = normalize(-axis.x * dot, -axis.y * dot, 1 - axis.z * dot)
    if not forward then
        dot = axis.y
        forward = normalize(-axis.x * dot, 1 - axis.y * dot, -axis.z * dot)
    end
    if not forward then return nil, nil end
    local right = normalize(axis.y * forward.z - axis.z * forward.y,
        axis.z * forward.x - axis.x * forward.z,
        axis.x * forward.y - axis.y * forward.x)
    if not right then return nil, nil end
    return right, forward
end

local function offsetPoint(center, right, axis, forward, x, y, z)
    return {x=center.x + right.x * x + axis.x * y + forward.x * z,
        y=center.y + right.y * x + axis.y * y + forward.y * z,
        z=center.z + right.z * x + axis.z * y + forward.z * z}
end

local function rotatePointZ(point, center, cosine, sine)
    local x, y = point.x - center.x, point.y - center.y
    return {x=center.x + x * cosine - y * sine,
        y=center.y + x * sine + y * cosine,
        z=point.z}
end

local function rotateFlatPointsZ(points, center, angle)
    if math.abs(angle) <= 1e-8 then return end
    local cosine, sine = math.cos(angle), math.sin(angle)
    for index = 1, #points, 3 do
        local x, y = points[index] - center.x, points[index + 1] - center.y
        points[index] = center.x + x * cosine - y * sine
        points[index + 1] = center.y + x * sine + y * cosine
    end
end

local function rotateVectorPointsZ(points, center, angle)
    if math.abs(angle) <= 1e-8 then return end
    local cosine, sine = math.cos(angle), math.sin(angle)
    for index, point in ipairs(points) do
        points[index] = rotatePointZ(point, center, cosine, sine)
    end
end

local function addCircle(points, center, right, axis, forward, radius, segments)
    for index=0,segments-1 do
        local angle1=index / segments * math.pi * 2
        local angle2=(index + 1) / segments * math.pi * 2
        local a=offsetPoint(center,right,axis,forward,math.cos(angle1)*radius,0,
            math.sin(angle1)*radius)
        local b=offsetPoint(center,right,axis,forward,math.cos(angle2)*radius,0,
            math.sin(angle2)*radius)
        addEdge(points,a,b)
    end
end

local function addRoundBody(points, startPoint, finishPoint, axis, radius)
    local right, forward=basis(axis)
    if not right or not forward then return end
    local segments=12
    addCircle(points,startPoint,right,axis,forward,radius,segments)
    addCircle(points,finishPoint,right,axis,forward,radius,segments)
    for index=0,segments-1 do
        local angle=index / segments * math.pi * 2
        local a=offsetPoint(startPoint,right,axis,forward,math.cos(angle)*radius,0,
            math.sin(angle)*radius)
        local b=offsetPoint(finishPoint,right,axis,forward,math.cos(angle)*radius,0,
            math.sin(angle)*radius)
        addEdge(points,a,b)
    end
end

local function addBox(points, center, axis, halfX, halfY, halfZ)
    local right, forward=basis(axis)
    if not right or not forward then return end
    local vertices={}
    for _, y in ipairs({-halfY, halfY}) do
        for _, z in ipairs({-halfZ, halfZ}) do
            for _, x in ipairs({-halfX, halfX}) do
                vertices[#vertices+1]=offsetPoint(center,right,axis,forward,x,y,z)
            end
        end
    end
    local edges={{1,2},{2,4},{4,3},{3,1},{5,6},{6,8},{8,7},{7,5},
        {1,5},{2,6},{3,7},{4,8}}
    for _, edge in ipairs(edges) do addEdge(points,vertices[edge[1]],vertices[edge[2]]) end
end

local function addSphere(points, center, radius)
    local axes={{x=1,y=0,z=0,ux=0,uy=1,uz=0,vx=0,vy=0,vz=1},
        {x=0,y=1,z=0,ux=1,uy=0,uz=0,vx=0,vy=0,vz=1},
        {x=0,y=0,z=1,ux=1,uy=0,uz=0,vx=0,vy=1,vz=0}}
    for _, circle in ipairs(axes) do
        local segments=24
        for index=0,segments-1 do
            local a1=index / segments * math.pi * 2
            local a2=(index + 1) / segments * math.pi * 2
            local a={x=center.x + (circle.ux * math.cos(a1) + circle.vx * math.sin(a1)) * radius,
                y=center.y + (circle.uy * math.cos(a1) + circle.vy * math.sin(a1)) * radius,
                z=center.z + (circle.uz * math.cos(a1) + circle.vz * math.sin(a1)) * radius}
            local b={x=center.x + (circle.ux * math.cos(a2) + circle.vx * math.sin(a2)) * radius,
                y=center.y + (circle.uy * math.cos(a2) + circle.vy * math.sin(a2)) * radius,
                z=center.z + (circle.uz * math.cos(a2) + circle.vz * math.sin(a2)) * radius}
            addEdge(points,a,b)
        end
    end
end

local function addTriangle(points, a, b, c)
    addPoint(points,a.x,a.y,a.z)
    addPoint(points,b.x,b.y,b.z)
    addPoint(points,c.x,c.y,c.z)
    addPoint(points,c.x,c.y,c.z)
    addPoint(points,b.x,b.y,b.z)
    addPoint(points,a.x,a.y,a.z)
end

local function ringPoint(center,right,axis,forward,radius,angle)
    return offsetPoint(center,right,axis,forward,math.cos(angle)*radius,0,
        math.sin(angle)*radius)
end

local function addCylinderFaces(points,startPoint,finishPoint,axis,radius,segments)
    local right,forward=basis(axis)
    if not right or not forward then return end
    local centerStart=startPoint
    local centerFinish=finishPoint
    segments=segments or 12
    for index=0,segments-1 do
        local angle1=index/segments*math.pi*2
        local angle2=(index+1)/segments*math.pi*2
        local start1=ringPoint(centerStart,right,axis,forward,radius,angle1)
        local start2=ringPoint(centerStart,right,axis,forward,radius,angle2)
        local finish1=ringPoint(centerFinish,right,axis,forward,radius,angle1)
        local finish2=ringPoint(centerFinish,right,axis,forward,radius,angle2)
        addTriangle(points,start1,finish1,finish2)
        addTriangle(points,start1,finish2,start2)
        addTriangle(points,centerStart,start2,start1)
        addTriangle(points,centerFinish,finish1,finish2)
    end
end

local function spherePoint(center,radius,theta,phi)
    local sine=math.sin(theta)
    return {x=center.x+sine*math.cos(phi)*radius,
        y=center.y+math.cos(theta)*radius,
        z=center.z+sine*math.sin(phi)*radius}
end

local function addSphereFaces(points,center,radius)
    local latSegments,lonSegments=8,12
    for latitude=0,latSegments-1 do
        local theta1=latitude/latSegments*math.pi
        local theta2=(latitude+1)/latSegments*math.pi
        for longitude=0,lonSegments-1 do
            local phi1=longitude/lonSegments*math.pi*2
            local phi2=(longitude+1)/lonSegments*math.pi*2
            local a=spherePoint(center,radius,theta1,phi1)
            local b=spherePoint(center,radius,theta2,phi1)
            local c=spherePoint(center,radius,theta2,phi2)
            local d=spherePoint(center,radius,theta1,phi2)
            addTriangle(points,a,b,c)
            addTriangle(points,a,c,d)
        end
    end
end

local function addBoxFaces(points,center,axis,halfX,halfY,halfZ)
    local right,forward=basis(axis)
    if not right or not forward then return end
    local vertices={}
    for _,y in ipairs({-halfY,halfY}) do
        for _,z in ipairs({-halfZ,halfZ}) do
            for _,x in ipairs({-halfX,halfX}) do
                vertices[#vertices+1]=offsetPoint(center,right,axis,forward,x,y,z)
            end
        end
    end
    local faces={{1,2,4,3},{5,6,8,7},{1,5,6,2},{3,4,8,7},{1,3,7,5},{2,6,8,4}}
    for _,face in ipairs(faces) do
        addTriangle(points,vertices[face[1]],vertices[face[2]],vertices[face[3]])
        addTriangle(points,vertices[face[1]],vertices[face[3]],vertices[face[4]])
    end
end

local function visualPoints(collider,targets)
    local startPoint,finishPoint,axis=colliderAxis(collider,targets)
    if not startPoint then return nil end
    local right,forward=basis(axis)
    if not right or not forward then return nil end
    local offset=collider.offset or {x=0,y=0,z=0}
    local offsetPointWorld=offsetPoint({x=0,y=0,z=0},right,axis,forward,
        offset.x or 0,offset.y or 0,offset.z or 0)
    startPoint={x=startPoint.x+offsetPointWorld.x,y=startPoint.y+offsetPointWorld.y,
        z=startPoint.z+offsetPointWorld.z}
    finishPoint={x=finishPoint.x+offsetPointWorld.x,y=finishPoint.y+offsetPointWorld.y,
        z=finishPoint.z+offsetPointWorld.z}
    local dimensions=collider.dimensions or {}
    local scale=collider.scale or {x=1,y=1,z=1}
    local radius=math.max((dimensions.radius or 0.1)*math.abs(scale.x or 1),0.001)
    local center=collider.shape=='sphere' and not collider.targetEnd and startPoint or
        {x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
            z=(startPoint.z+finishPoint.z)*0.5}
    local points={}
    if collider.shape=='sphere' then
        addSphereFaces(points,center,radius)
    elseif collider.shape=='cube' then
        local lengthValue=math.max((dimensions.y or 1)*math.abs(scale.y or 1),0.001)
        local center={x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
            z=(startPoint.z+finishPoint.z)*0.5}
        addBoxFaces(points,center,axis,
            math.max((dimensions.x or 1)*math.abs(scale.x or 1)*0.5,0.001),
            lengthValue*0.5,
            math.max((dimensions.z or 1)*math.abs(scale.z or 1)*0.5,0.001))
    elseif collider.shape=='triangle' then
        local center={x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
            z=(startPoint.z+finishPoint.z)*0.5}
        if type(dimensions.points) == 'table' and #dimensions.points == 3 then
            local triangle = {}
            for _, point in ipairs(dimensions.points) do
                triangle[#triangle + 1] = offsetPoint(center,right,axis,forward,
                    (point.x or 0) * math.abs(scale.x or 1),
                    (point.y or 0) * math.abs(scale.y or 1),
                    (point.z or 0) * math.abs(scale.z or 1))
            end
            addTriangle(points,triangle[1],triangle[2],triangle[3])
        else
            local halfWidth=math.max((dimensions.x or 1)*math.abs(scale.x or 1)*0.5,0.001)
            local halfHeight=math.max((dimensions.y or 1)*math.abs(scale.y or 1)*0.5,0.001)
            local a=offsetPoint(center,right,axis,forward,-halfWidth,-halfHeight,0)
            local b=offsetPoint(center,right,axis,forward,halfWidth,-halfHeight,0)
            local c=offsetPoint(center,right,axis,forward,0,halfHeight,0)
            addTriangle(points,a,b,c)
        end
    else
        local lengthValue=math.max((dimensions.length or 1)*math.abs(scale.y or 1),0.001)
        local center={x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
            z=(startPoint.z+finishPoint.z)*0.5}
        local halfAxis=lengthValue*0.5
        local a={x=center.x-axis.x*halfAxis,y=center.y-axis.y*halfAxis,z=center.z-axis.z*halfAxis}
        local b={x=center.x+axis.x*halfAxis,y=center.y+axis.y*halfAxis,z=center.z+axis.z*halfAxis}
        addCylinderFaces(points,a,b,axis,radius)
        if collider.shape=='capsule' then
            addSphereFaces(points,a,radius)
            addSphereFaces(points,b,radius)
        end
    end
    rotateFlatPointsZ(points,center,math.rad(quaternionAngleZDegrees(collider.rotation)))
    return points
end

function M.getViewportGeometry(authoring, targets)
    if not authoring or not authoring.data or not authoring.selectedId then return nil end
    local collider
    for _, candidate in ipairs(authoring.data.colliders) do
        if candidate.id == authoring.selectedId then collider = candidate; break end
    end
    if not collider or collider.enabled == false then return nil end
    local startPoint,finishPoint,axis=colliderAxis(collider,targets or {bones={},parts={},sockets={}})
    if not startPoint then return nil end
    local right,forward=basis(axis)
    if not right or not forward then return nil end
    local offset=collider.offset or {x=0,y=0,z=0}
    local offsetPointWorld=offsetPoint({x=0,y=0,z=0},right,axis,forward,
        offset.x or 0,offset.y or 0,offset.z or 0)
    startPoint={x=startPoint.x+offsetPointWorld.x,y=startPoint.y+offsetPointWorld.y,
        z=startPoint.z+offsetPointWorld.z}
    finishPoint={x=finishPoint.x+offsetPointWorld.x,y=finishPoint.y+offsetPointWorld.y,
        z=finishPoint.z+offsetPointWorld.z}
    local dimensions=collider.dimensions or {}
    local scale=collider.scale or {x=1,y=1,z=1}
    local center={x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
        z=(startPoint.z+finishPoint.z)*0.5}
    local geometry={collider=collider,center=center,right=right,axis=axis,points={}}
    if collider.shape == 'sphere' then
        geometry.kind='circle'
        geometry.radius=math.max((dimensions.radius or 0.1)*math.abs(scale.x or 1),0.001)
        geometry.radiusPoint=offsetPoint(center,right,axis,forward,geometry.radius,0,0)
    elseif collider.shape == 'capsule' then
        geometry.kind='capsule'
        geometry.length=math.max((dimensions.length or 1)*math.abs(scale.y or 1),0.001)
        geometry.radius=math.max((dimensions.radius or 0.1)*math.abs(scale.x or 1),0.001)
        geometry.points={
            offsetPoint(center,right,axis,forward,0,geometry.length*0.5+geometry.radius,0),
            offsetPoint(center,right,axis,forward,geometry.radius,0,0),
        }
    elseif collider.shape == 'triangle' then
        geometry.kind='triangle'
        local authored=dimensions.points
        if type(authored) ~= 'table' or #authored ~= 3 then
            local halfWidth=math.max((dimensions.x or 1)*math.abs(scale.x or 1)*0.5,0.001)
            local halfHeight=math.max((dimensions.y or 1)*math.abs(scale.y or 1)*0.5,0.001)
            authored={{x=-halfWidth,y=-halfHeight,z=0},{x=halfWidth,y=-halfHeight,z=0},
                {x=0,y=halfHeight,z=0}}
        end
        for _, point in ipairs(authored) do
            local x=(point.x or 0) * (type(dimensions.points) == 'table' and math.abs(scale.x or 1) or 1)
            local y=(point.y or 0) * (type(dimensions.points) == 'table' and math.abs(scale.y or 1) or 1)
            local z=(point.z or 0) * (type(dimensions.points) == 'table' and math.abs(scale.z or 1) or 1)
            geometry.points[#geometry.points + 1]=offsetPoint(center,right,axis,forward,x,y,z)
        end
    else
        geometry.kind='rectangle'
        local halfWidth=math.max((dimensions.x or 1)*math.abs(scale.x or 1)*0.5,0.001)
        local halfHeight=math.max((dimensions.y or 1)*math.abs(scale.y or 1)*0.5,0.001)
        geometry.points={
            offsetPoint(center,right,axis,forward,-halfWidth,-halfHeight,0),
            offsetPoint(center,right,axis,forward,halfWidth,-halfHeight,0),
            offsetPoint(center,right,axis,forward,halfWidth,halfHeight,0),
            offsetPoint(center,right,axis,forward,-halfWidth,halfHeight,0),
        }
    end
    local rotationZ=math.rad(quaternionAngleZDegrees(collider.rotation))
    rotateVectorPointsZ(geometry.points,center,rotationZ)
    if geometry.radiusPoint then
        local cosine,sine=math.cos(rotationZ),math.sin(rotationZ)
        geometry.radiusPoint=rotatePointZ(geometry.radiusPoint,center,cosine,sine)
    end
    return geometry
end

local OFFSET_GIZMO_AXES={
    x={x=1,y=0,z=0,color={1,0.15,0.15,1}},
    y={x=0,y=1,z=0,color={0.15,1,0.2,1}},
    z={x=0,y=0,z=1,color={0.2,0.45,1,1}},
}

local function selectedCollider(authoring)
    if not authoring or not authoring.data or not authoring.selectedId then return nil end
    local gizmo=authoring.offsetGizmo
    if gizmo and not authoring.visualsDirty and not gizmo.colliderDirty and
        gizmo.cachedData==authoring.data and
        gizmo.cachedId==authoring.selectedId then
        return gizmo.cachedCollider
    end
    local selected
    for _,collider in ipairs(authoring.data.colliders or {}) do
        if collider.id==authoring.selectedId and collider.enabled~=false then
            selected=collider
            break
        end
    end
    gizmo=gizmo or {axes={}}
    authoring.offsetGizmo=gizmo
    gizmo.cachedData=authoring.data
    gizmo.cachedId=authoring.selectedId
    gizmo.cachedCollider=selected
    gizmo.colliderDirty=false
    return selected
end

local function offsetGizmoGeometry(authoring,targets,transform)
    if not authoring then return nil end
    local coordinateSystem=authoring.visualCoordinateSystem=='2dw' and '2dw' or '3d'
    local collider=selectedCollider(authoring)
    if not collider then return nil end
    targets=targets or {bones={},parts={},sockets={}}
    local gizmo=authoring.offsetGizmo
    local targetCache=gizmo.targetCache
    local startList=targetList(targets,collider.target.kind)
    local endList=collider.targetEnd and targetList(targets,collider.targetEnd.kind) or nil
    if not targetCache or targetCache.targets~=targets or
        targetCache.collider~=collider or
        targetCache.startList~=startList or targetCache.endList~=endList or
        targetCache.startKind~=collider.target.kind or
        targetCache.startId~=collider.target.id or
        targetCache.endKind~=(collider.targetEnd and collider.targetEnd.kind) or
        targetCache.endId~=(collider.targetEnd and collider.targetEnd.id) then
        targetCache={targets=targets,collider=collider,startList=startList,endList=endList,
            startKind=collider.target.kind,startId=collider.target.id,
            endKind=collider.targetEnd and collider.targetEnd.kind or nil,
            endId=collider.targetEnd and collider.targetEnd.id or nil,
            startTarget=findTarget(targets,collider.target.kind,collider.target.id),
            endTarget=collider.targetEnd and
                findTarget(targets,collider.targetEnd.kind,collider.targetEnd.id) or nil}
        gizmo.targetCache=targetCache
    end
    local startPoint,finishPoint,axis=colliderAxis(collider,targets,
        targetCache.startTarget,targetCache.endTarget)
    if not startPoint then return nil end
    local right,forward=basis(axis)
    if not right or not forward then return nil end
    local offset=collider.offset or {x=0,y=0,z=0}
    local displacement=offsetPoint({x=0,y=0,z=0},right,axis,forward,
        offset.x or 0,offset.y or 0,offset.z or 0)
    startPoint={x=startPoint.x+displacement.x,y=startPoint.y+displacement.y,
        z=startPoint.z+displacement.z}
    finishPoint={x=finishPoint.x+displacement.x,y=finishPoint.y+displacement.y,
        z=finishPoint.z+displacement.z}
    local center
    if collider.shape=='sphere' and not collider.targetEnd then
        center=startPoint
    else
        center={x=(startPoint.x+finishPoint.x)*0.5,
            y=(startPoint.y+finishPoint.y)*0.5,z=(startPoint.z+finishPoint.z)*0.5}
    end
    local dimensions=collider.dimensions or {}
    local size=math.max(tonumber(dimensions.x) or 0,tonumber(dimensions.y) or 0,
        tonumber(dimensions.z) or 0,tonumber(dimensions.radius) or 0,
        tonumber(dimensions.length) or 0,0.1)
    local scale=collider.scale or {x=1,y=1,z=1}
    local sx,sy,sz=math.abs(tonumber(scale.x) or 1),math.abs(tonumber(scale.y) or 1),
        math.abs(tonumber(scale.z) or 1)
    local maxScale=math.max(sx,sy,sz)
    local length=math.max(size*maxScale*0.65,0.08)
    local position=(transform and transform.position) or {}
    local angle=(transform and transform.angle) or {}
    local objectScale=(transform and transform.scale) or {}
    local function transformVector(value)
        local x=value.x*(tonumber(objectScale.x) or 1)
        local y=value.y*(tonumber(objectScale.y) or 1)
        local z=coordinateSystem=='2dw' and 0 or value.z*(tonumber(objectScale.z) or 1)
        local rx=coordinateSystem=='2dw' and 0 or tonumber(angle.x) or 0
        local ry=coordinateSystem=='2dw' and 0 or tonumber(angle.y) or 0
        local rz=tonumber(angle.z) or 0
        if rx~=0 then local c,s=math.cos(rx),math.sin(rx); y,z=y*c-z*s,y*s+z*c end
        if ry~=0 then local c,s=math.cos(ry),math.sin(ry); x,z=x*c+z*s,-x*s+z*c end
        if rz~=0 then local c,s=math.cos(rz),math.sin(rz); x,y=x*c-y*s,x*s+y*c end
        return {x=x,y=y,z=z}
    end
    local transformed=transformVector(center)
    local worldCenter={x=transformed.x+(tonumber(position.x) or 0),
        y=transformed.y+(tonumber(position.y) or 0),
        z=coordinateSystem=='2dw' and 0 or transformed.z+(tonumber(position.z) or 0)}
    length=length*math.max(math.abs(tonumber(objectScale.x) or 1),
        math.abs(tonumber(objectScale.y) or 1),coordinateSystem=='2dw' and 1 or
            math.abs(tonumber(objectScale.z) or 1))
    return {collider=collider,center=center,worldCenter=worldCenter,right=right,
        axis=axis,forward=forward,length=length,transform=transform or {},
        coordinateSystem=coordinateSystem}
end

function M.updateOffsetGizmo(authoring,targets,visible,transform)
    if not authoring then return nil end
    local geometry=visible and offsetGizmoGeometry(authoring,targets,transform) or nil
    authoring.offsetGizmo=authoring.offsetGizmo or {axes={}}
    local gizmo=authoring.offsetGizmo
    if geometry and gizmo.coordinateSystem and
        gizmo.coordinateSystem~=geometry.coordinateSystem then
        for _,object in pairs(gizmo.axes) do
            if object then pcall(function() object:destroy() end) end
        end
        gizmo.axes={}
        gizmo.center=nil
        gizmo.length=nil
    end
    if geometry then gizmo.coordinateSystem=geometry.coordinateSystem end
    local centerChanged=geometry and (not gizmo.center or
        gizmo.center.x~=geometry.worldCenter.x or gizmo.center.y~=geometry.worldCenter.y or
        gizmo.center.z~=geometry.worldCenter.z)
    local lengthChanged=geometry and gizmo.length~=geometry.length
    for name,definition in pairs(OFFSET_GIZMO_AXES) do
        local object=gizmo.axes[name]
        local axisVisible=geometry and
            (geometry.coordinateSystem~='2dw' or name=='x' or name=='y')
        if axisVisible then
            local points=geometry.coordinateSystem=='2dw' and
                {0,0,definition.x*geometry.length,definition.y*geometry.length} or
                {0,0,0,definition.x*geometry.length,definition.y*geometry.length,
                    definition.z*geometry.length}
            if object then
                if lengthChanged then object:set(points,1) end
            else
                object=line:new(geometry.coordinateSystem,0,0,0)
                object:add(points)
                gizmo.axes[name]=object
                object:setColor(table.unpack(definition.color))
                object.alwaysRender=true
                object.alwaysOnTop=true
                object.alwaysOnTopPriority=4
            end
            if centerChanged then
                object:setPos(geometry.worldCenter.x,geometry.worldCenter.y,geometry.worldCenter.z)
            end
            object.visible=true
        elseif object then
            object.visible=false
        end
    end
    if geometry then
        gizmo.center={x=geometry.worldCenter.x,y=geometry.worldCenter.y,z=geometry.worldCenter.z}
        gizmo.length=geometry.length
    end
    gizmo.geometry=geometry
    return geometry
end

local function raySegmentDistance(ox,oy,oz,dx,dy,dz,a,b,radius)
    local vx,vy,vz=b.x-a.x,b.y-a.y,b.z-a.z
    local lengthSquared=vx*vx+vy*vy+vz*vz
    if lengthSquared<1e-12 then return nil end
    local wx,wy,wz=ox-a.x,oy-a.y,oz-a.z
    local rayAxisDot=dx*vx+dy*vy+dz*vz
    local rayOriginDot=dx*wx+dy*wy+dz*wz
    local axisOriginDot=vx*wx+vy*wy+vz*wz
    local denominator=lengthSquared-rayAxisDot*rayAxisDot
    local axisParameter=math.abs(denominator)<1e-12 and
        -axisOriginDot/lengthSquared or
        (axisOriginDot-rayAxisDot*rayOriginDot)/denominator
    axisParameter=math.max(0,math.min(1,axisParameter))
    local px,py,pz=a.x+vx*axisParameter,a.y+vy*axisParameter,a.z+vz*axisParameter
    local rayParameter=(px-ox)*dx+(py-oy)*dy+(pz-oz)*dz
    if rayParameter<0 then return nil end
    local qx,qy,qz=ox+dx*rayParameter,oy+dy*rayParameter,oz+dz*rayParameter
    local ex,ey,ez=px-qx,py-qy,pz-qz
    if ex*ex+ey*ey+ez*ez>radius*radius then return nil end
    return rayParameter
end

function M.hitTestOffsetGizmo(authoring,targets,sx,sy,transform)
    local geometry=offsetGizmoGeometry(authoring,targets,transform)
    if not geometry then return nil end
    local ox,oy,oz,dx,dy,dz
    if geometry.coordinateSystem~='2dw' then
        local ok
        ok,ox,oy,oz,dx,dy,dz=pcall(mbm.getPickRay,sx,sy)
        if not ok then return nil end
    end
    local bestName,bestDistance=nil,math.huge
    local radius=math.max(geometry.length*0.055,0.01)
    for name,axis in pairs(OFFSET_GIZMO_AXES) do
        if geometry.coordinateSystem~='2dw' or name=='x' or name=='y' then
        local startPoint={x=geometry.worldCenter.x+axis.x*geometry.length*0.25,
            y=geometry.worldCenter.y+axis.y*geometry.length*0.25,
            z=geometry.worldCenter.z+axis.z*geometry.length*0.25}
        local endpoint={x=geometry.worldCenter.x+axis.x*geometry.length,
            y=geometry.worldCenter.y+axis.y*geometry.length,
            z=geometry.worldCenter.z+axis.z*geometry.length}
        local distance
        if geometry.coordinateSystem=='2dw' then
            local okPoint,wx,wy=pcall(mbm.to2dw,sx,sy)
            if okPoint then
                local vx,vy=endpoint.x-startPoint.x,endpoint.y-startPoint.y
                local lengthSquared=vx*vx+vy*vy
                if lengthSquared>1e-12 then
                    local t=math.max(0,math.min(1,((wx-startPoint.x)*vx+
                        (wy-startPoint.y)*vy)/lengthSquared))
                    local ex,ey=wx-(startPoint.x+vx*t),wy-(startPoint.y+vy*t)
                    if ex*ex+ey*ey<=radius*radius then distance=0 end
                end
            end
        else
            distance=raySegmentDistance(ox,oy,oz,dx,dy,dz,startPoint,endpoint,radius)
        end
        if distance and distance<bestDistance then bestName,bestDistance=name,distance end
        end
    end
    if not bestName then return nil end
    return bestName,geometry
end

function M.beginOffsetViewportEdit(authoring)
    if not authoring or not authoring.selectedId or not authoring.draft then return nil end
    if not authoring.liveEdit then
        authoring.liveEdit={before=model.copy(authoring.data),
            descriptionKey='swl_history_rig_physics_update'}
    end
    return model.copy(authoring.draft.offset or {x=0,y=0,z=0})
end

local function inverseTransformVector(value,transform)
    transform=transform or {}
    local angle=transform.angle or {}
    local scale=transform.scale or {}
    local x,y,z=value.x,value.y,value.z
    local rx,ry,rz=tonumber(angle.x) or 0,tonumber(angle.y) or 0,
        tonumber(angle.z) or 0
    if rz~=0 then local c,s=math.cos(rz),math.sin(rz); x,y=x*c+y*s,-x*s+y*c end
    if ry~=0 then local c,s=math.cos(ry),math.sin(ry); x,z=x*c-z*s,x*s+z*c end
    if rx~=0 then local c,s=math.cos(rx),math.sin(rx); y,z=y*c+z*s,-y*s+z*c end
    local sx,sy,sz=tonumber(scale.x) or 1,tonumber(scale.y) or 1,tonumber(scale.z) or 1
    if math.abs(sx)<1e-8 or math.abs(sy)<1e-8 or math.abs(sz)<1e-8 then return nil end
    return {x=x/sx,y=y/sy,z=z/sz}
end

function M.updateOffsetFromViewport(authoring,targets,baseOffset,worldDelta,transform,callbacks)
    if not authoring or not authoring.draft or not baseOffset or not worldDelta then return false end
    local collider=selectedCollider(authoring)
    if not collider then return false end
    local startPoint,finishPoint,axis=colliderAxis(collider,targets or
        {bones={},parts={},sockets={}})
    if not startPoint then return false end
    local right,forward=basis(axis)
    if not right or not forward then return false end
    local localDelta=inverseTransformVector(worldDelta,transform)
    if not localDelta then return false end
    authoring.draft.offset={
        x=(baseOffset.x or 0)+localDelta.x*right.x+localDelta.y*right.y+localDelta.z*right.z,
        y=(baseOffset.y or 0)+localDelta.x*axis.x+localDelta.y*axis.y+localDelta.z*axis.z,
        z=(baseOffset.z or 0)+localDelta.x*forward.x+localDelta.y*forward.y+localDelta.z*forward.z,
    }
    return applyLiveDefinition(authoring,targets,callbacks)
end

function M.finishOffsetViewportEdit(authoring,callbacks,moved)
    if not authoring or not authoring.liveEdit then return end
    if moved then finishLiveEdit(authoring,callbacks)
    else authoring.liveEdit=nil end
end

local visualGeneration=0

local function createVisual(collider,targets,coordinateSystem)
    local points=visualPoints(collider,targets)
    if not points or #points==0 then return nil end
    if coordinateSystem == '2dw' then
        local projected={}
        for index=1,#points,3 do
            projected[#projected+1]=points[index]
            projected[#projected+1]=points[index+1]
        end
        points=projected
    end
    visualGeneration=visualGeneration+1
    local object=shape:new(coordinateSystem == '2dw' and '2dw' or '3d',0,0,0)
    local created
    if coordinateSystem == '2dw' and collider.shape == 'triangle' and #points == 6 then
        -- Keep the 2D authoring path identical to the Box2D simulator. The
        -- generic vertex overload can derive a slightly different mesh and
        -- also keeps stale cached geometry when the triangle is resized.
        created=object:create('triangle',points)
    else
        created=object:create(points,nil,'rig_physics_collider_'..visualGeneration)
    end
    if not created then
        pcall(function() object:destroy() end)
        return nil
    end
    object:setPos(0,0,0)
    object.alwaysRender=true
    return object
end

function M.destroyVisuals(authoring)
    if not authoring then return end
    for _, visual in pairs(authoring.visuals or {}) do
        if visual.object then pcall(function() visual.object:destroy() end) end
    end
    authoring.visuals={}
    local gizmo=authoring.offsetGizmo
    if gizmo and gizmo.axes then
        for _,object in pairs(gizmo.axes) do
            if object then pcall(function() object:destroy() end) end
        end
    end
    authoring.offsetGizmo={axes={}}
end

function M.rebuildVisuals(authoring, targets, options)
    if not authoring or not authoring.data then return end
    options = options or {}
    local targetKinds = options.targetKinds
    authoring.visualCoordinateSystem = options.coordinateSystem or authoring.visualCoordinateSystem or '3d'
    authoring.visualScale = nil
    authoring.visualPosition = nil
    authoring.visualAngle = nil
    for _,visual in pairs(authoring.visuals or {}) do
        if visual.object then pcall(function() visual.object:destroy() end) end
    end
    authoring.visuals={}
    if authoring.offsetGizmo then authoring.offsetGizmo.colliderDirty=true end
    for _, collider in ipairs(authoring.data.colliders) do
        if collider.enabled ~= false and colliderAllowed(collider, targetKinds) then
            local object=createVisual(collider,targets or {bones={},parts={},sockets={}},
                authoring.visualCoordinateSystem)
            if object then authoring.visuals[collider.id]={object=object,collider=collider} end
        end
    end
    if options.objectScale then M.setVisualScale(authoring,options.objectScale) end
end

function M.setVisualScale(authoring, scale)
    if not authoring or not authoring.visuals then return end
    scale = scale or {}
    local scaleX = tonumber(scale.x) or 1
    local scaleY = tonumber(scale.y) or 1
    local scaleZ = tonumber(scale.z) or 1
    local previous = authoring.visualScale
    if previous and previous.x == scaleX and previous.y == scaleY and previous.z == scaleZ then
        return
    end
    authoring.visualScale = {x=scaleX,y=scaleY,z=scaleZ}
    for _, visual in pairs(authoring.visuals) do
        if visual.object then
            if authoring.visualCoordinateSystem == '2dw' then
                visual.object:setScale(scaleX,scaleY,1)
            else
                visual.object:setScale(scaleX,scaleY,scaleZ)
            end
        end
    end
end

function M.setVisualTransform(authoring, position, angle, scale)
    if not authoring or not authoring.visuals then return end
    position = position or {}
    angle = angle or {}
    local nextPosition = {x=tonumber(position.x) or 0,y=tonumber(position.y) or 0,
        z=tonumber(position.z) or 0}
    local nextAngle = {x=tonumber(angle.x) or 0,y=tonumber(angle.y) or 0,
        z=tonumber(angle.z) or 0}
    local previousPosition,previousAngle=authoring.visualPosition,authoring.visualAngle
    local positionChanged = not previousPosition or previousPosition.x ~= nextPosition.x or
        previousPosition.y ~= nextPosition.y or previousPosition.z ~= nextPosition.z
    local angleChanged = not previousAngle or previousAngle.x ~= nextAngle.x or
        previousAngle.y ~= nextAngle.y or previousAngle.z ~= nextAngle.z
    if positionChanged or angleChanged then
        for _, visual in pairs(authoring.visuals) do
            local object=visual.object
            if object then
                if positionChanged then
                    object:setPos(nextPosition.x,nextPosition.y,nextPosition.z)
                end
                if angleChanged then
                    if authoring.visualCoordinateSystem == '2dw' then
                        object:setAngle(0,0,nextAngle.z)
                    else
                        object:setAngle(nextAngle.x,nextAngle.y,nextAngle.z)
                    end
                end
            end
        end
        authoring.visualPosition=nextPosition
        authoring.visualAngle=nextAngle
    end
    M.setVisualScale(authoring,scale)
end

function M.setVisualVisibility(authoring, visible)
    if not authoring or not authoring.visuals then return end
    for id, visual in pairs(authoring.visuals) do
        local selected=id==authoring.selectedId
        visual.object.visible=visible==true
        visual.object.alwaysOnTop=authoring.alwaysOnTop==true
        visual.object.alwaysOnTopPriority=2
        visual.object:setColor(selected and 0.1 or 1,selected and 0.85 or 0.55,
            selected and 1 or 0.1,selected and 0.48 or 0.28)
    end
    if not visible and authoring.offsetGizmo then
        for _,object in pairs(authoring.offsetGizmo.axes or {}) do object.visible=false end
    end
end

return M
