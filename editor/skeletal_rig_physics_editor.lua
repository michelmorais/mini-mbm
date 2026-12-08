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

   Skeletal rig physics authoring worktree.

   This milestone edits backend-neutral collider definitions and leaves runtime bodies and
   viewport geometry for later milestones.

]]--

local M = {}
local model = require 'rig_physics_model'
local projection = require 'rig_physics_projection'

local SHAPES = {'cube', 'sphere', 'capsule', 'cylinder'}
local MOTION_MODES = {'follow_pose', 'kinematic', 'dynamic'}
local PROJECTIONS = {'none', 'xy', 'xz', 'zy'}
local GLOBAL_PROJECTIONS = {'xy', 'xz', 'zy'}
local TARGET_KINDS = {'bone', 'part', 'socket'}
local getProjectionPreview

local function targetList(targets, kind)
    if targets and targets.bones then
        local key=kind=='bone' and 'bones' or kind=='part' and 'parts' or 'sockets'
        return targets[key] or {}
    end
    return kind == 'bone' and (targets or {}) or {}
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

local function defaultDraft()
    return {targetKind='bone', targetIndex=1, targetEndIndex=0, useEnd=false, shape='capsule',
        dimensions={radius=0.1, length=1, x=1, y=1, z=1}, projection='xy',
        motion='follow_pose', sensor=true, autoSize=true, suggestedRadius=0.1,
        suggestedLength=1, offset={x=0,y=0,z=0}, base=nil, id=nil}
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
    draft.projection = collider.projection or 'none'
    draft.motion = collider.motion or 'follow_pose'
    draft.sensor = collider.sensor ~= false
    draft.autoSize = false
    draft.offset = model.copy(collider.offset or {x=0,y=0,z=0})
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
    else
        draft.dimensions = {radius=radius, length=span}
    end
end

local function draftFor(authoring, targets)
    local index = selectedIndex(authoring)
    if index > 0 then
        local draft = draftFromCollider(authoring.data.colliders[index], targets)
        draft.projection = authoring.projection or 'xy'
        return draft
    end
    local draft = defaultDraft()
    draft.projection = authoring.projection or 'xy'
    draft.targetEndIndex = #targetList(targets,'bone') > 1 and 2 or 0
    draft.useEnd = false
    return draft
end

local function syncDraft(authoring, targets)
    local signature = tostring(authoring.selectedId or '<new>') .. ':' ..
        tostring(#targetList(targets,'bone')) .. ':' .. tostring(#targetList(targets,'part')) .. ':' ..
        tostring(#targetList(targets,'socket')) .. ':' .. tostring(authoring.projection or 'xy')
    if authoring.draftSignature ~= signature then
        authoring.draft = draftFor(authoring, targets)
        authoring.draftSignature = signature
        suggestDimensions(authoring.draft, targets)
    end
end

local function targetFromDraft(draft, targets, index)
    local target = targetList(targets,draft.targetKind)[index]
    local id=target and (target.id or target.boneId) or nil
    if not target or id == nil then return nil end
    return {kind=draft.targetKind, id=id}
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
    definition.projection = draft.projection
    definition.motion = draft.motion
    definition.sensor = draft.sensor
    definition.offset = model.copy(draft.offset or {x=0,y=0,z=0})
    definition.enabled = definition.enabled ~= false
    definition.rotation = definition.rotation or {x=0, y=0, z=0, w=1}
    definition.scale = definition.scale or {x=1, y=1, z=1}
    return definition
end

local function shapeOptions(lang)
    return {lang.L('swl_rig_physics_shape_cube'), lang.L('swl_rig_physics_shape_sphere'),
        lang.L('swl_rig_physics_shape_capsule'), lang.L('swl_rig_physics_shape_cylinder')}
end

local function motionOptions(lang)
    return {lang.L('swl_rig_physics_motion_follow'), lang.L('swl_rig_physics_motion_kinematic'),
        lang.L('swl_rig_physics_motion_dynamic')}
end

local function projectionOptions(lang)
    return {lang.L('swl_rig_physics_projection_none'), lang.L('swl_rig_physics_projection_xy'),
        lang.L('swl_rig_physics_projection_xz'), lang.L('swl_rig_physics_projection_zy')}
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
        meshPath=nil, dirty=false, undo={}, redo={}, viewportBoneIndex=1,
        viewportEndpoint='start', visuals={}, visualsDirty=false, alwaysOnTop=true,
        useAuthoringPose=false, projection='xy'}
end

function M.reset(authoring, data, meshPath)
    M.destroyVisuals(authoring)
    authoring.data = data or model.new()
    authoring.projection = authoring.data.projection or 'xy'
    if authoring.projection ~= 'xy' and authoring.projection ~= 'xz' and authoring.projection ~= 'zy' then
        authoring.projection = 'xy'
    end
    local normalized = false
    for _, collider in ipairs(authoring.data.colliders) do
        if collider.projection ~= authoring.projection then
            collider.projection = authoring.projection
            normalized = true
        end
    end
    authoring.data.projection = authoring.projection
    authoring.meshPath = meshPath
    authoring.selectedId = nil
    authoring.draft = nil
    authoring.draftSignature = nil
    authoring.dirty = normalized
    authoring.undo = {}
    authoring.redo = {}
    authoring.viewportBoneIndex = 1
    authoring.viewportEndpoint = 'start'
    authoring.visuals = {}
    authoring.visualsDirty = false
    authoring.alwaysOnTop = true
    authoring.liveEdit = nil
    authoring.useAuthoringPose = false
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
    if callbacks and callbacks.changed then callbacks.changed() end
    return true
end

function M.selectBone(authoring, bones, index, endpoint)
    if not authoring or type(bones) ~= 'table' or not bones[index] then return false end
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
    targets = targets or {bones={},parts={},sockets={}}
    local totalTargets=#targetList(targets,'bone')+#targetList(targets,'part')+#targetList(targets,'socket')
    imgui.TextWrapped(lang.L('swl_rig_physics_help'))
    imgui.TextDisabled(lang.L('swl_rig_physics_viewport_hint'))
    local useAuthoringPose=imgui.Checkbox(lang.L('swl_rig_physics_use_pose')..
        '##rigPhysicsUsePose',authoring.useAuthoringPose)
    if useAuthoringPose~=authoring.useAuthoringPose then
        authoring.useAuthoringPose=useAuthoringPose
        authoring.visualsDirty=true
        if callbacks and callbacks.poseChanged then callbacks.poseChanged() end
    end
    local globalProjectionNames = {lang.L('swl_rig_physics_projection_xy'),
        lang.L('swl_rig_physics_projection_xz'), lang.L('swl_rig_physics_projection_zy')}
    imgui.PushItemWidth(280)
    local globalProjectionChanged, globalProjectionIndex = imgui.Combo(
        lang.L('swl_rig_physics_projection_global') .. '##rigPhysicsProjectionGlobal',
        optionIndex(GLOBAL_PROJECTIONS, authoring.projection or 'xy'), globalProjectionNames, -1)
    imgui.PopItemWidth()
    if globalProjectionChanged and GLOBAL_PROJECTIONS[globalProjectionIndex] then
        local value = GLOBAL_PROJECTIONS[globalProjectionIndex]
        if value ~= authoring.projection then
            local ok = mutate(callbacks, 'swl_history_rig_physics_projection', function()
                authoring.projection = value
                authoring.data.projection = value
                for _, collider in ipairs(authoring.data.colliders) do
                    collider.projection = value
                end
                if authoring.draft then authoring.draft.projection = value end
                return true
            end)
            if ok ~= false then
                authoring.dirty = true
                authoring.draftSignature = nil
                authoring.visualsDirty = true
                if callbacks and callbacks.changed then callbacks.changed() end
            end
        end
    end
    imgui.TextDisabled(lang.L('swl_rig_physics_projection_global_hint'))
    imgui.TextDisabled(string.format(lang.L('swl_rig_physics_sidecar'), authoring.meshPath or ''))
    if totalTargets == 0 then
        imgui.TextWrapped(lang.L('swl_rig_physics_requires_skeleton'))
        return
    end

    syncDraft(authoring, targets)
    local entries = {lang.L('swl_rig_physics_new')}
    for _, collider in ipairs(authoring.data.colliders) do
        entries[#entries + 1] = collider.id .. ' - ' .. collider.shape
    end
    local current = selectedIndex(authoring) + 1
    imgui.PushItemWidth(280)
    local changed, selected = imgui.Combo(lang.L('swl_rig_physics_select') .. '##rigPhysicsSelect',
        current, entries, -1)
    imgui.PopItemWidth()
    if changed and selected then
        finishLiveEdit(authoring, callbacks)
        local colliderIndex=tonumber(selected) and math.tointeger(selected-1) or nil
        local collider=colliderIndex and authoring.data.colliders[colliderIndex] or nil
        authoring.selectedId = selected == 1 and nil or collider and collider.id or nil
        authoring.draftSignature = nil
        syncDraft(authoring, targets)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end
    if imgui.Button(lang.L('swl_rig_physics_new') .. '##rigPhysicsNew') then
        finishLiveEdit(authoring, callbacks)
        authoring.selectedId = nil
        authoring.draftSignature = nil
        syncDraft(authoring, targets)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end

    local draft = authoring.draft
    local kindNames = {lang.L('swl_rig_physics_target_bone'),lang.L('swl_rig_physics_target_part'),
        lang.L('swl_rig_physics_target_socket')}
    local kindChanged, kindIndex = imgui.Combo(lang.L('swl_rig_physics_target_kind') ..
        '##rigPhysicsTargetKind',optionIndex(TARGET_KINDS,draft.targetKind),kindNames,-1)
    if kindChanged and TARGET_KINDS[kindIndex] then
        finishLiveEdit(authoring,callbacks)
        draft.targetKind=TARGET_KINDS[kindIndex]
        draft.targetIndex=1; draft.targetEndIndex=0; draft.useEnd=false; draft.autoSize=true
        draft.unresolvedTarget=false
        suggestDimensions(draft,targets)
        applyLiveDefinition(authoring,targets,callbacks)
        finishLiveEdit(authoring,callbacks)
    end
    local targetOptionsList=targetList(targets,draft.targetKind)
    local targetOptions = {}
    for _, target in ipairs(targetOptionsList) do targetOptions[#targetOptions + 1] = targetLabel(target) end
    imgui.PushItemWidth(280)
    local targetChanged, target = imgui.Combo(lang.L('swl_rig_physics_target') .. '##rigPhysicsTarget',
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
        imgui.PushItemWidth(280)
        local endChanged, targetEnd = imgui.Combo(lang.L('swl_rig_physics_target_end') .. '##rigPhysicsTargetEnd',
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

    local shapeNames = shapeOptions(lang)
    imgui.PushItemWidth(280)
    local shapeChanged, shape = imgui.Combo(lang.L('swl_rig_physics_shape') .. '##rigPhysicsShape',
        optionIndex(SHAPES, draft.shape), shapeNames, -1)
    imgui.PopItemWidth()
    if shapeChanged and SHAPES[shape] then
        draft.shape = SHAPES[shape]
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
        local zChanged, z = imgui.DragFloat(lang.L('swl_rig_physics_depth') .. '##rigPhysicsDepth',
            draft.dimensions.z or 1, 0.01, 0.001, 0, '%.4f')
        local zFinished=imgui.IsItemDeactivatedAfterEdit()
        if xChanged then draft.dimensions.x = math.max(x,0.001); draft.autoSize = false; dimensionsChanged=true end
        if yChanged then draft.dimensions.y = math.max(y,0.001); draft.autoSize = false; dimensionsChanged=true end
        if zChanged then draft.dimensions.z = math.max(z,0.001); draft.autoSize = false; dimensionsChanged=true end
        dimensionsFinished=xFinished or yFinished or zFinished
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
        if field~='z' then imgui.SameLine() end
    end
    imgui.PopItemWidth()
    if offsetChanged then applyLiveDefinition(authoring,targets,callbacks) end
    if offsetFinished then finishLiveEdit(authoring,callbacks) end

    local motionNames = motionOptions(lang)
    imgui.PushItemWidth(280)
    local motionChanged, motion = imgui.Combo(lang.L('swl_rig_physics_motion') .. '##rigPhysicsMotion',
        optionIndex(MOTION_MODES, draft.motion), motionNames, -1)
    imgui.PopItemWidth()
    if motionChanged and MOTION_MODES[motion] then draft.motion = MOTION_MODES[motion] end
    draft.projection = authoring.projection or 'xy'
    draft.sensor = imgui.Checkbox(lang.L('swl_rig_physics_sensor') .. '##rigPhysicsSensor', draft.sensor)
    authoring.alwaysOnTop = imgui.Checkbox(lang.L('swl_rig_physics_always_on_top') ..
        '##rigPhysicsAlwaysOnTop', authoring.alwaysOnTop)

    local definition, definitionError = makeDefinition(draft, targets)
    if definition and draft.projection ~= 'none' and getProjectionPreview then
        local preview=getProjectionPreview(definition,targets)
        if preview then
            imgui.TextDisabled(string.format(lang.L('swl_rig_physics_projection_preview'),
                string.upper(draft.projection),projection.format(preview)))
        end
    end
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
    imgui.Text(string.format(lang.L('swl_rig_physics_count'), #authoring.data.colliders))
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

local function colliderAxis(collider, targets)
    local startTarget = findTarget(targets,collider.target.kind,collider.target.id)
    local start, targetTail = targetEndpoints(startTarget)
    if not start then return nil end
    local finish = targetTail
    if collider.targetEnd then
        local endTarget = findTarget(targets,collider.targetEnd.kind,collider.targetEnd.id)
        local endHead = endTarget and select(1,targetEndpoints(endTarget)) or nil
        if endHead then finish = endHead end
    end
    local dx, dy, dz = finish.x - start.x, finish.y - start.y, finish.z - start.z
    local axis = normalize(dx, dy, dz) or {x=0, y=1, z=0}
    return start, finish, axis
end

local function basis(axis)
    local reference = math.abs(axis.y) > 0.9 and {x=1, y=0, z=0} or {x=0, y=1, z=0}
    local right = normalize(axis.y * reference.z - axis.z * reference.y,
        axis.z * reference.x - axis.x * reference.z,
        axis.x * reference.y - axis.y * reference.x)
    if not right then return nil, nil end
    local forward = normalize(axis.y * right.z - axis.z * right.y,
        axis.z * right.x - axis.x * right.z,
        axis.x * right.y - axis.y * right.x)
    return right, forward
end

local function offsetPoint(center, right, axis, forward, x, y, z)
    return {x=center.x + right.x * x + axis.x * y + forward.x * z,
        y=center.y + right.y * x + axis.y * y + forward.y * z,
        z=center.z + right.z * x + axis.z * y + forward.z * z}
end

getProjectionPreview=function(definition,targets)
    local startPoint,finishPoint,axis=colliderAxis(definition,targets)
    if not startPoint then return nil end
    local right,forward=basis(axis)
    if not right or not forward then return nil end
    local offset=definition.offset or {x=0,y=0,z=0}
    local offsetWorld=offsetPoint({x=0,y=0,z=0},right,axis,forward,
        offset.x or 0,offset.y or 0,offset.z or 0)
    startPoint={x=startPoint.x+offsetWorld.x,y=startPoint.y+offsetWorld.y,
        z=startPoint.z+offsetWorld.z}
    finishPoint={x=finishPoint.x+offsetWorld.x,y=finishPoint.y+offsetWorld.y,
        z=finishPoint.z+offsetWorld.z}
    return projection.fromSegment(definition,startPoint,finishPoint)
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
    local points={}
    if collider.shape=='sphere' then
        local center=collider.targetEnd and
            {x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
                z=(startPoint.z+finishPoint.z)*0.5} or startPoint
        addSphereFaces(points,center,radius)
    elseif collider.shape=='cube' then
        local lengthValue=math.max((dimensions.y or 1)*math.abs(scale.y or 1),0.001)
        local center={x=(startPoint.x+finishPoint.x)*0.5,y=(startPoint.y+finishPoint.y)*0.5,
            z=(startPoint.z+finishPoint.z)*0.5}
        addBoxFaces(points,center,axis,
            math.max((dimensions.x or 1)*math.abs(scale.x or 1)*0.5,0.001),
            lengthValue*0.5,
            math.max((dimensions.z or 1)*math.abs(scale.z or 1)*0.5,0.001))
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
    return points
end

local visualGeneration=0

local function createVisual(collider,targets)
    local points=visualPoints(collider,targets)
    if not points or #points==0 then return nil end
    visualGeneration=visualGeneration+1
    local object=shape:new('3d',0,0,0)
    if not object:create(points,nil,'rig_physics_collider_'..visualGeneration) then
        pcall(function() object:destroy() end)
        return nil
    end
    object:setPos(0,0,0)
    object.alwaysRender=true
    return object
end

function M.destroyVisuals(authoring)
    if not authoring or not authoring.visuals then return end
    for _, visual in pairs(authoring.visuals) do
        if visual.object then pcall(function() visual.object:destroy() end) end
    end
    authoring.visuals={}
end

function M.rebuildVisuals(authoring, targets)
    if not authoring or not authoring.data then return end
    M.destroyVisuals(authoring)
    authoring.visuals={}
    for _, collider in ipairs(authoring.data.colliders) do
        if collider.enabled ~= false then
            local object=createVisual(collider,targets or {bones={},parts={},sockets={}})
            if object then authoring.visuals[collider.id]={object=object,collider=collider} end
        end
    end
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
end

return M
