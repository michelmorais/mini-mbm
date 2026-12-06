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

local SHAPES = {'cube', 'sphere', 'capsule', 'cylinder'}
local MOTION_MODES = {'follow_pose', 'kinematic', 'dynamic'}
local PROJECTIONS = {'none', 'xy', 'xz'}

local function defaultDraft()
    return {targetIndex=1, targetEndIndex=0, useEnd=false, shape='capsule',
        dimensions={radius=0.1, length=1, x=1, y=1, z=1}, projection='none',
        motion='follow_pose', sensor=true, base=nil, id=nil}
end

local function boneIndexById(bones, id)
    for index, bone in ipairs(bones) do
        if bone.boneId == id then return index end
    end
    return nil
end

local function selectedIndex(authoring)
    if not authoring.selectedId then return 0 end
    for index, collider in ipairs(authoring.data.colliders) do
        if collider.id == authoring.selectedId then return index end
    end
    return 0
end

local function draftFromCollider(collider, bones)
    local draft = defaultDraft()
    draft.id = collider.id
    draft.base = model.copy(collider)
    draft.targetIndex = boneIndexById(bones, collider.target.id) or 1
    draft.targetEndIndex = collider.targetEnd and boneIndexById(bones, collider.targetEnd.id) or 0
    draft.useEnd = draft.targetEndIndex > 0
    draft.shape = collider.shape
    draft.dimensions = model.copy(collider.dimensions)
    draft.projection = collider.projection or 'none'
    draft.motion = collider.motion or 'follow_pose'
    draft.sensor = collider.sensor ~= false
    return draft
end

local function draftFor(authoring, bones)
    local index = selectedIndex(authoring)
    if index > 0 then return draftFromCollider(authoring.data.colliders[index], bones) end
    local draft = defaultDraft()
    draft.targetEndIndex = #bones > 1 and 2 or 0
    draft.useEnd = false
    return draft
end

local function syncDraft(authoring, bones)
    local signature = tostring(authoring.selectedId or '<new>') .. ':' .. tostring(#bones)
    if authoring.draftSignature ~= signature then
        authoring.draft = draftFor(authoring, bones)
        authoring.draftSignature = signature
    end
end

local function targetFromDraft(draft, bones, index)
    local bone = bones[index]
    if not bone or bone.boneId == nil then return nil end
    return {kind='bone', id=bone.boneId}
end

local function makeDefinition(draft, bones)
    local target = targetFromDraft(draft, bones, draft.targetIndex)
    if not target then return nil, 'rig_physics_invalid_target' end
    local definition = model.copy(draft.base or {})
    definition.id = draft.id
    definition.target = target
    definition.targetEnd = draft.useEnd and targetFromDraft(draft, bones, draft.targetEndIndex) or nil
    definition.shape = draft.shape
    definition.dimensions = model.copy(draft.dimensions)
    definition.projection = draft.projection
    definition.motion = draft.motion
    definition.sensor = draft.sensor
    definition.enabled = definition.enabled ~= false
    definition.offset = definition.offset or {x=0, y=0, z=0}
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
        lang.L('swl_rig_physics_projection_xz')}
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
        viewportEndpoint='start'}
end

function M.reset(authoring, data, meshPath)
    authoring.data = data or model.new()
    authoring.meshPath = meshPath
    authoring.selectedId = nil
    authoring.draft = nil
    authoring.draftSignature = nil
    authoring.dirty = false
    authoring.undo = {}
    authoring.redo = {}
    authoring.viewportBoneIndex = 1
    authoring.viewportEndpoint = 'start'
end

function M.selectBone(authoring, bones, index, endpoint)
    if not authoring or type(bones) ~= 'table' or not bones[index] then return false end
    syncDraft(authoring, bones)
    local target = endpoint == 'end' and 'end' or 'start'
    authoring.viewportBoneIndex = index
    authoring.viewportEndpoint = target
    if target == 'end' then
        authoring.draft.useEnd = true
        authoring.draft.targetEndIndex = index
    else
        authoring.draft.targetIndex = index
    end
    return true
end

function M.draw(authoring, bones, imgui, lang, callbacks)
    if not authoring or not authoring.data then return end
    bones = bones or {}
    imgui.TextWrapped(lang.L('swl_rig_physics_help'))
    imgui.TextDisabled(lang.L('swl_rig_physics_viewport_hint'))
    imgui.TextDisabled(string.format(lang.L('swl_rig_physics_sidecar'), authoring.meshPath or ''))
    if #bones == 0 then
        imgui.TextWrapped(lang.L('swl_rig_physics_requires_skeleton'))
        return
    end

    syncDraft(authoring, bones)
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
        authoring.selectedId = selected == 1 and nil or authoring.data.colliders[selected - 1].id
        authoring.draftSignature = nil
        syncDraft(authoring, bones)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end
    if imgui.Button(lang.L('swl_rig_physics_new') .. '##rigPhysicsNew') then
        authoring.selectedId = nil
        authoring.draftSignature = nil
        syncDraft(authoring, bones)
        authoring.viewportBoneIndex = authoring.draft.targetIndex
        authoring.viewportEndpoint = 'start'
    end

    local draft = authoring.draft
    local boneOptions = {}
    for _, bone in ipairs(bones) do boneOptions[#boneOptions + 1] = bone.name or '<unnamed>' end
    imgui.PushItemWidth(280)
    local targetChanged, target = imgui.Combo(lang.L('swl_rig_physics_target') .. '##rigPhysicsTarget',
        math.max(1, math.min(draft.targetIndex, #boneOptions)), boneOptions, -1)
    imgui.PopItemWidth()
    if targetChanged and target then
        draft.targetIndex = target
        authoring.viewportBoneIndex = target
        authoring.viewportEndpoint = 'start'
    end
    local useEnd = imgui.Checkbox(lang.L('swl_rig_physics_use_end') .. '##rigPhysicsUseEnd', draft.useEnd)
    if useEnd ~= draft.useEnd then draft.useEnd = useEnd end
    if draft.useEnd then
        imgui.PushItemWidth(280)
        local endChanged, targetEnd = imgui.Combo(lang.L('swl_rig_physics_target_end') .. '##rigPhysicsTargetEnd',
            math.max(1, math.min(draft.targetEndIndex > 0 and draft.targetEndIndex or draft.targetIndex, #boneOptions)),
            boneOptions, -1)
        imgui.PopItemWidth()
        if endChanged and targetEnd then
            draft.targetEndIndex = targetEnd
            authoring.viewportBoneIndex = targetEnd
            authoring.viewportEndpoint = 'end'
        end
    end

    local shapeNames = shapeOptions(lang)
    imgui.PushItemWidth(280)
    local shapeChanged, shape = imgui.Combo(lang.L('swl_rig_physics_shape') .. '##rigPhysicsShape',
        optionIndex(SHAPES, draft.shape), shapeNames, -1)
    imgui.PopItemWidth()
    if shapeChanged and shape then
        draft.shape = SHAPES[shape]
        if draft.shape == 'cube' then
            draft.dimensions = {x=1, y=1, z=1}
        elseif draft.shape == 'sphere' then
            draft.dimensions = {radius=0.1}
        else
            draft.dimensions = {radius=0.1, length=1}
        end
    end

    imgui.PushItemWidth(120)
    if draft.shape == 'cube' then
        local xChanged, x = imgui.InputFloat(lang.L('swl_rig_physics_width') .. '##rigPhysicsWidth',
            draft.dimensions.x or 1, 0.01, 0.1, '%.4f')
        local yChanged, y = imgui.InputFloat(lang.L('swl_rig_physics_height') .. '##rigPhysicsHeight',
            draft.dimensions.y or 1, 0.01, 0.1, '%.4f')
        local zChanged, z = imgui.InputFloat(lang.L('swl_rig_physics_depth') .. '##rigPhysicsDepth',
            draft.dimensions.z or 1, 0.01, 0.1, '%.4f')
        if xChanged then draft.dimensions.x = x end
        if yChanged then draft.dimensions.y = y end
        if zChanged then draft.dimensions.z = z end
    else
        local radiusChanged, radius = imgui.InputFloat(lang.L('swl_rig_physics_radius') .. '##rigPhysicsRadius',
            draft.dimensions.radius or 0.1, 0.01, 0.1, '%.4f')
        if radiusChanged then draft.dimensions.radius = radius end
        if draft.shape ~= 'sphere' then
            local lengthChanged, length = imgui.InputFloat(lang.L('swl_rig_physics_length') .. '##rigPhysicsLength',
                draft.dimensions.length or 1, 0.01, 0.1, '%.4f')
            if lengthChanged then draft.dimensions.length = length end
        end
    end
    imgui.PopItemWidth()

    local motionNames = motionOptions(lang)
    imgui.PushItemWidth(280)
    local motionChanged, motion = imgui.Combo(lang.L('swl_rig_physics_motion') .. '##rigPhysicsMotion',
        optionIndex(MOTION_MODES, draft.motion), motionNames, -1)
    imgui.PopItemWidth()
    if motionChanged and motion then draft.motion = MOTION_MODES[motion] end
    local projectionNames = projectionOptions(lang)
    imgui.PushItemWidth(280)
    local projectionChanged, projection = imgui.Combo(
        lang.L('swl_rig_physics_projection') .. '##rigPhysicsProjection',
        optionIndex(PROJECTIONS, draft.projection), projectionNames, -1)
    imgui.PopItemWidth()
    if projectionChanged and projection then draft.projection = PROJECTIONS[projection] end
    draft.sensor = imgui.Checkbox(lang.L('swl_rig_physics_sensor') .. '##rigPhysicsSensor', draft.sensor)

    local definition, definitionError = makeDefinition(draft, bones)
    if definition then
        local editing = authoring.selectedId ~= nil
        if imgui.Button(lang.L(editing and 'swl_rig_physics_update' or 'swl_rig_physics_add') ..
                '##rigPhysicsCommit') then
            local ok, result = mutate(callbacks, editing and 'swl_history_rig_physics_update' or
                'swl_history_rig_physics_add', function()
                    if editing then return model.updateCollider(authoring.data, authoring.selectedId, definition) end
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
            imgui.SameLine()
            if imgui.Button(lang.L('swl_rig_physics_remove') .. '##rigPhysicsRemove') then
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

return M
