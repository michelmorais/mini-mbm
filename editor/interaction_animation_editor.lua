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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Interaction Animation Editor

   Editor for synchronizing mesh instances and authoring relative interaction
   events. Exported Lua files contain interaction definitions consumed by the
   C++ interaction animation plugin.
]]--

tImGui = require 'ImGui'
tUtil = require 'editor_utils'
local Animation = require 'mesh_to_sprite_animation'
local Camera = require 'interaction_animation_camera'
local Branches = require 'interaction_animation_branches'
local WeightProfiles = require 'skeletal_weight_profiles'

local actorSlots = {}

local function newActorState(baseX)
    return {
        active = false,
        kind = 'mesh',
        path = '',
        base = {x = baseX or 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0, sx = 1, sy = 1, sz = 1, visible = true},
        previewSize = 40,
        selectable = true,
        previewBase = nil,
        bundle = nil,
        object = nil,
        previewObject = nil,
        clipKey = '',
        animationAliases = {},
        runtimeClips = {},
        runtimeSingle = nil,
        runtimeSkeletalLayer = nil,
        runtimeMorph = nil,
        weightProfiles = {'default'},
        weightProfile = 'default',
        rotationIntent = nil,
        offset = {x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0},
        offsetScale = {x = 1, y = 1, z = 1},
    }
end

local S = {
    attachmentPreviewModule = require 'interaction_attachment_preview',
    actors = {},
    actorOrder = {},
    previewAttachments = {},
    previewAttachmentRuntimes = {},
    previewAttachmentApi = nil,
    attachmentPreviewRestoreError = nil,
    anchorActor = nil,
    time = 0,
    timelineDuration = 1,
    timelineDurationExplicit = false,
    continueClipsAfterTimeline = false,
    playing = false,
    events = {},
    conditions = {},
    conditionalBranchAuto = {},
    previewSelection = {open = false, timeline = 'main', path = {'main'}, conditions = {}, layout = {}},
    activeTimelinePath = {'main'},
    activeTimelineSet = {main = true},
    selectedEventTimeline = '*',
    selectedEvent = 0,
    projectPath = '',
    lastExportPath = '',
    status = '',
    eventDiagnostic = nil,
    eventDiagnosticPending = false,
    eventDiagnosticWarning = false,
    eventDiagnosticRepair = nil,
    modified = false,
    lastAppliedTime = -1,
    camera = nil,
    cameraRig = nil,
    cameraPerspective = false,
    cameraPerspectivePose = nil,
    cameraPerspectiveDirty = false,
    editorCameraFieldOfView = 110,
    cameraMove = {forward = 0, right = 0},
    cameraVisual = {body = nil, focus = nil, frustum = nil},
    cameraPreviewDirty = true,
    cameraPreviewTime = -1,
    cameraActorChoices = {ids = nil, names = nil, language = nil, dirty = true},
    cameraSnapshotChoices = {values = nil, labels = nil, language = nil, dirty = true},
    cameraOrbit = {azimuth = 0.3, elevation = 0.3, distance = 800, fx = 80, fy = 50, fz = 0},
    cameraOrbitAroundFocus = true,
    selectedActor = nil,
    selectedCamera = false,
    baseReference = nil,
    transformMode = 'move',
    gizmo = {axes = {}, rings = {}, origin = nil, length = nil, radius = nil, axesWorld = nil, drag = nil},
    initialDistanceVisual = {objects = {}, dirty = true, visible = false},
    eventHighlight = {actor = nil, remaining = 0, shape = nil, line = nil},
    bezierOverlay = {
        curve = nil,
        guides = {},
        points = {},
        pointObjects = {},
        selectedPoint = -1,
        signature = nil,
        event = nil,
        actor = nil,
    },
    originLines = {x = nil, y = nil, z = nil},
    showOrigins = true,
    xzPlane = nil,
    showXZPlane = true,
    xzPlaneSize = nil,
    xzPlaneX = nil,
    xzPlaneZ = nil,
    mouse = {left = false, right = false, x = 0, y = 0},
    cameraDrag = nil,
    windows = {
        actors = '',
        events = '',
        timeline = '',
        camera = '',
        preview = '',
    },
}

local L
local projectDuration
local transitionRange
local seekAll
local transformProgress
local clamp

local Bezier = {}

function Bezier.isTimed(event)
    return event and event.action == 'transform' and
        (event.transition == 'smooth' or event.transition == 'bezier')
end

function Bezier.ensure(event)
    if type(event) ~= 'table' or event.action ~= 'transform' then return end
    if event.transition ~= 'bezier' then return end
    event.bezier = type(event.bezier) == 'table' and event.bezier or {}
    local p1 = type(event.bezier.p1) == 'table' and event.bezier.p1 or {}
    local p2 = type(event.bezier.p2) == 'table' and event.bezier.p2 or {}
    event.bezier.p1 = p1
    event.bezier.p2 = p2
    if p1.x == nil then p1.x = (event.x or 0) / 3 end
    if p1.y == nil then p1.y = (event.y or 0) / 3 end
    if p1.z == nil then p1.z = (event.z or 0) / 3 end
    if p2.x == nil then p2.x = (event.x or 0) * 2 / 3 end
    if p2.y == nil then p2.y = (event.y or 0) * 2 / 3 end
    if p2.z == nil then p2.z = (event.z or 0) * 2 / 3 end
end

function Bezier.initialize(event, entry)
    local hadBezier = type(event.bezier) == 'table'
    Bezier.ensure(event)
    if hadBezier then return end
    if math.abs(event.x or 0) > 1e-6 or math.abs(event.y or 0) > 1e-6 or
        math.abs(event.z or 0) > 1e-6 then return end
    local width = entry and Bezier.meshWidth(entry) or 40
    event.bezier.p1.x, event.bezier.p1.y, event.bezier.p1.z = -width, 0, 0
    event.bezier.p2.x, event.bezier.p2.y, event.bezier.p2.z = -width * 2, 0, 0
    event.x, event.y, event.z = -width * 3, 0, 0
end

function Bezier.point(event, index)
    if index == 0 then return {x = 0, y = 0, z = 0} end
    if index == 3 then return {x = event.x or 0, y = event.y or 0, z = event.z or 0} end
    Bezier.ensure(event)
    local source = index == 1 and event.bezier.p1 or event.bezier.p2
    return {x = source.x or 0, y = source.y or 0, z = source.z or 0}
end

function Bezier.setPoint(event, index, point)
    if index == 0 then return end
    if index == 3 then
        event.x, event.y, event.z = point.x, point.y, point.z
        Bezier.ensure(event)
        S.bezierOverlay.signature = nil
        return
    end
    Bezier.ensure(event)
    local target = index == 1 and event.bezier.p1 or event.bezier.p2
    target.x, target.y, target.z = point.x, point.y, point.z
    S.bezierOverlay.signature = nil
end

function Bezier.position(event, parameter)
    local p1, p2, p3 = Bezier.point(event, 1), Bezier.point(event, 2), Bezier.point(event, 3)
    local inverse = 1 - parameter
    local weight1 = 3 * inverse * inverse * parameter
    local weight2 = 3 * inverse * parameter * parameter
    local weight3 = parameter * parameter * parameter
    return {
        x = weight1 * p1.x + weight2 * p2.x + weight3 * p3.x,
        y = weight1 * p1.y + weight2 * p2.y + weight3 * p3.y,
        z = weight1 * p1.z + weight2 * p2.z + weight3 * p3.z,
    }
end

function Bezier.worldPoint(entry, point, axes)
    local base = entry.previewBase or entry.base
    return {
        x = base.x + axes.x.x * point.x + axes.y.x * point.y + axes.z.x * point.z,
        y = base.y + axes.x.y * point.x + axes.y.y * point.y + axes.z.y * point.z,
        z = base.z + axes.x.z * point.x + axes.y.z * point.y + axes.z.z * point.z,
    }
end

function Bezier.add(a, b)
    return {x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}
end

L = function(key)
    return tLang.L('iae_' .. key)
end

local function refreshWindowTitles()
    S.windows.actors = L('actors')
    S.windows.events = L('events')
    S.windows.timeline = L('timeline')
    S.windows.camera = L('camera')
    S.windows.preview = L('preview_selection')
end

local function setStatus(message, warning)
    S.status = tostring(message or '')
    if warning then
        tUtil.showMessageWarn(S.status, 6)
    else
        tUtil.showMessage(S.status, 6)
    end
end

local function dpCall(fn, ...)
    local result = table.pack(pcall(fn, ...))
    if not result[1] then
        setStatus(result[2], true)
        print('[interaction_animation_editor] ' .. S.status)
    end
    return table.unpack(result, 1, result.n)
end

local function cloneTable(value)
    if type(value) ~= 'table' then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = cloneTable(item) end
    return copy
end

local function refreshActiveTimelinePath(time)
    local path, pathSet
    if S.selectedEventTimeline ~= '*' then
        path, pathSet = Branches.pathTo(S.events, S.selectedEventTimeline)
    end
    if not path then path, pathSet = Branches.pathAt(S.events, time, S.conditions) end
    S.activeTimelinePath = path
    S.activeTimelineSet = pathSet
end

local function eventIsActive(event)
    return Branches.isActive(event, S.activeTimelineSet)
end

local function eventBelongsToSelectedTimeline(event)
    return S.selectedEventTimeline == '*' or
        (event.timeline or 'main') == S.selectedEventTimeline
end

-- At time zero the editable pose is the project's base pose. At any later
-- time, manual edits are only a preview until the user captures them into an
-- event. This prevents an uncaptured edit from silently changing the origin.
local function displayBase(entry)
    return entry.previewBase or entry.base
end

local function editableBase(entry)
    if math.abs(S.time) <= 1e-6 then return entry.base end
    if not entry.previewBase then entry.previewBase = cloneTable(entry.base) end
    return entry.previewBase
end

local function directoryOf(path)
    return tostring(path or ''):gsub('\\', '/'):match('^(.*)/[^/]*$') or '.'
end

local function exportSuggestion()
    if S.lastExportPath ~= '' then return S.lastExportPath end
    if not S.projectPath or S.projectPath == '' then return 'interaction.lua' end
    local filename = tUtil.getShortName(S.projectPath) or 'interaction'
    filename = filename:gsub('%.iae%.lua$', ''):gsub('%.lua$', '')
    return directoryOf(S.projectPath) .. '/' .. filename .. '-interaction.lua'
end

local function actor(id)
    local entry = S.actors[id]
    return entry and entry.active and entry or nil
end

local function actorSlotIndex(id)
    local index = tostring(id or ''):match('^actor(%d+)$')
    return index and tonumber(index) or nil
end

local function actorName(id, entry)
    if not entry then return '' end
    return string.format(L('actor_default'), actorSlotIndex(id) or 1)
end

local function applyActorWeightProfile(entry, name, updateBaseProfile)
    if not entry or not entry.object then return false, 'default' end
    local ok, actual, index, names = WeightProfiles.applyRuntime(entry.object, name)
    if names then entry.weightProfiles = names end
    if ok and updateBaseProfile ~= false then entry.weightProfile = actual or 'default' end
    return ok, entry.weightProfile, index
end

local function isPlaceholder(entry)
    return entry and entry.kind == 'placeholder'
end

local function actorVisual(entry)
    return entry and (entry.object or entry.previewObject) or nil
end

local function rebuildActorOrder()
    S.actorOrder = {}
    for _, id in ipairs(actorSlots) do
        if S.actors[id].active then table.insert(S.actorOrder, id) end
    end
    S.cameraActorChoices.dirty = true
end

local function activeActorIds()
    return S.actorOrder
end

local function setAnchorActor(id)
    if not actor(id) then return end
    S.anchorActor = id
    S.gizmo.axesWorld = nil
    seekAll(S.time, false)
end

local function buildBaseReference()
    local reference = {actors = {}}
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        reference.actors[id] = {
            base = cloneTable(entry.base),
            clipKey = entry.clipKey,
        }
    end
    return reference
end

local function refreshBaseReferenceAtZero()
    if math.abs(S.time) > 1e-6 or #S.actorOrder == 0 then return end
    S.baseReference = buildBaseReference()
end

local hideGizmo
local newCameraRig

local function addActor()
    local index = #actorSlots + 1
    local id = 'actor' .. index
    while S.actors[id] do
        index = index + 1
        id = 'actor' .. index
    end
    table.insert(actorSlots, id)
    S.actors[id] = newActorState(index == 1 and 180 or 0)
    S.actors[id].id = id
    S.actors[id].active = true
    rebuildActorOrder()
    S.baseReference = nil
    if not S.anchorActor then setAnchorActor(id) end
    S.selectedActor = id
    S.modified = true
    return id
end

local function addCameraRig()
    if S.cameraRig then
        S.selectedCamera = true
        S.selectedActor = nil
        S.selectedEvent = 0
        S.bezierOverlay.selectedPoint = -1
        hideGizmo()
        return
    end
    S.cameraRig = newCameraRig()
    S.cameraPreviewDirty = true
    S.selectedCamera = true
    S.selectedActor = nil
    S.gizmo.drag = nil
    S.bezierOverlay.selectedPoint = -1
    S.modified = true
    hideGizmo()
end

local function destroyActorPreview(entry)
    if entry and entry.previewObject then
        entry.previewObject:destroy()
        entry.previewObject = nil
    end
end

local function setActorKind(id, kind)
    local entry = actor(id)
    if not entry or (kind ~= 'mesh' and kind ~= 'placeholder') then return end
    if entry.kind == kind then return end
    for _, preview in ipairs(S.previewAttachments) do
        if preview.sourceActor == id then
            S.attachmentPreviewModule.clear(S.previewAttachmentRuntimes[preview])
            S.previewAttachmentRuntimes[preview] = nil
        end
    end
    if entry.object then entry.object:destroy(); entry.object = nil end
    destroyActorPreview(entry)
    entry.bundle = nil
    entry.runtimeClips = {}
    entry.runtimeSingle = nil
    entry.runtimeSkeletalLayer = nil
    entry.runtimeMorph = nil
    entry.weightProfiles = {'default'}
    entry.weightProfile = 'default'
    entry.kind = kind
    if kind == 'placeholder' then
        entry.path = ''
        entry.clipKey = ''
    end
    S.baseReference = nil
    S.modified = true
end

local applyTransform

local function cameraPosition()
    local c = S.cameraOrbit
    return c.fx + c.distance * math.cos(c.elevation) * math.sin(c.azimuth),
        c.fy + c.distance * math.sin(c.elevation),
        c.fz + c.distance * math.cos(c.elevation) * math.cos(c.azimuth)
end

newCameraRig = function()
    local x, y, z = cameraPosition()
    local focus = {x = S.cameraOrbit.fx, y = S.cameraOrbit.fy, z = S.cameraOrbit.fz}
    local direction = Camera.normalize(Camera.subtract(focus, {x = x, y = y, z = z}),
        {x = 0, y = 0, z = 1})
    local forwardOffset = math.max(20, math.min(80, S.cameraOrbit.distance * 0.05))
    x, y, z = x + direction.x * forwardOffset, y + direction.y * forwardOffset,
        z + direction.z * forwardOffset
    return {
        base = {
            position = {x = x, y = y, z = z},
            focus = focus,
            up = {x = 0, y = 1, z = 0},
            fieldOfView = 110,
        },
    }
end

local function normalizeCameraRig(cameraRig)
    local fallback = newCameraRig()
    local source = type(cameraRig) == 'table' and cameraRig.base or nil
    source = type(source) == 'table' and source or fallback.base
    local function point(value, default)
        value = type(value) == 'table' and value or default
        return {
            x = tonumber(value.x) or default.x,
            y = tonumber(value.y) or default.y,
            z = tonumber(value.z) or default.z,
        }
    end
    return {
        base = {
            position = point(source.position, fallback.base.position),
            focus = point(source.focus, fallback.base.focus),
            up = point(source.up, fallback.base.up),
            fieldOfView = tonumber(source.fieldOfView) or fallback.base.fieldOfView,
        },
    }
end

local function serializedCameraRig()
    if not S.cameraRig then return nil end
    return {base = cloneTable(S.cameraRig.base)}
end

local function applyCamera()
    if S.cameraPerspective then return end
    local x, y, z = cameraPosition()
    S.camera:setPos(x, y, z)
    S.camera:setFocus(S.cameraOrbit.fx, S.cameraOrbit.fy, S.cameraOrbit.fz)
    S.camera:setUp(0, 1, 0)
    S.camera:setAngleOfView(S.editorCameraFieldOfView)
    S.initialDistanceVisual.dirty = true
end

local function applyCameraRigPose(pose)
    if not pose then return end
    S.camera:setPos(pose.position.x, pose.position.y, pose.position.z)
    S.camera:setFocus(pose.focus.x, pose.focus.y, pose.focus.z)
    S.camera:setUp(pose.up.x, pose.up.y, pose.up.z)
    S.camera:setAngleOfView(pose.fieldOfView or
        (S.cameraRig and S.cameraRig.base.fieldOfView) or S.editorCameraFieldOfView)
end

local function resetCamera()
    S.cameraOrbit.azimuth = 0.3
    S.cameraOrbit.elevation = 0.3
    S.cameraOrbit.distance = 800
    S.cameraOrbit.fx = 80
    S.cameraOrbit.fy = 50
    S.cameraOrbit.fz = 0
    applyCamera()
end

local function dot(ax, ay, az, bx, by, bz)
    return ax * bx + ay * by + az * bz
end

local normalizedDirection

local function multiplyRotation(a, b)
    local result = {}
    for row = 1, 3 do
        result[row] = {}
        for column = 1, 3 do
            result[row][column] = a[row][1] * b[1][column] +
                a[row][2] * b[2][column] + a[row][3] * b[3][column]
        end
    end
    return result
end

local function identityRotation()
    return {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
end

local function isIdentityRotation(matrix)
    return math.abs(matrix[1][1] - 1) < 0.000001 and
        math.abs(matrix[2][2] - 1) < 0.000001 and
        math.abs(matrix[3][3] - 1) < 0.000001 and
        math.abs(matrix[1][2]) < 0.000001 and math.abs(matrix[1][3]) < 0.000001 and
        math.abs(matrix[2][1]) < 0.000001 and math.abs(matrix[2][3]) < 0.000001 and
        math.abs(matrix[3][1]) < 0.000001 and math.abs(matrix[3][2]) < 0.000001
end

local function transposeRotation(matrix)
    return {
        {matrix[1][1], matrix[2][1], matrix[3][1]},
        {matrix[1][2], matrix[2][2], matrix[3][2]},
        {matrix[1][3], matrix[2][3], matrix[3][3]},
    }
end

local function axisRotation(axis, angle)
    local x, y, z = axis.x, axis.y, axis.z
    local cosine, sine = math.cos(angle), math.sin(angle)
    local complement = 1 - cosine
    return {
        {complement * x * x + cosine, complement * x * y + sine * z, complement * x * z - sine * y},
        {complement * y * x - sine * z, complement * y * y + cosine, complement * y * z + sine * x},
        {complement * z * x + sine * y, complement * z * y - sine * x, complement * z * z + cosine},
    }
end

local function eulerRotation(rx, ry, rz)
    local xRotation = axisRotation({x = 1, y = 0, z = 0}, rx)
    local yRotation = axisRotation({x = 0, y = 1, z = 0}, ry)
    local zRotation = axisRotation({x = 0, y = 0, z = 1}, rz)
    return multiplyRotation(zRotation, multiplyRotation(yRotation, multiplyRotation(xRotation, identityRotation())))
end

local function rotationDirection(matrix, row)
    return normalizedDirection(matrix[row][1], matrix[row][2], matrix[row][3])
end

local function interactionAxes()
    local entry = actor(S.anchorActor)
    if not entry then
        return {
            x = {x = 1, y = 0, z = 0},
            y = {x = 0, y = 1, z = 0},
            z = {x = 0, y = 0, z = 1},
        }
    end
    local matrix = eulerRotation(math.rad(entry.base.rx), math.rad(entry.base.ry), math.rad(entry.base.rz))
    return {
        x = rotationDirection(matrix, 1),
        y = rotationDirection(matrix, 2),
        z = rotationDirection(matrix, 3),
    }
end

local function anchorEulerRotation(rx, ry, rz)
    local axes = interactionAxes()
    local xRotation = axisRotation(axes.x, math.rad(rx or 0))
    local yRotation = axisRotation(axes.y, math.rad(ry or 0))
    local zRotation = axisRotation(axes.z, math.rad(rz or 0))
    return multiplyRotation(zRotation, multiplyRotation(yRotation, multiplyRotation(xRotation, identityRotation())))
end

local function matrixToEulerDegrees(matrix)
    local y = math.asin(math.max(-1, math.min(1, matrix[3][1])))
    local x, z
    if math.abs(matrix[3][1]) > 0.999999 then
        x = 0
        z = math.atan(matrix[1][2], matrix[2][2])
    else
        x = math.atan(-matrix[3][2], matrix[3][3])
        z = math.atan(-matrix[2][1], matrix[1][1])
    end
    return math.deg(x), math.deg(y), math.deg(z)
end

local function unwrapAngleDegrees(angle, reference)
    if reference == nil then return angle end
    local turns = math.floor((reference - angle) / 360 + 0.5)
    return angle + turns * 360
end

local function unwrapEulerDegrees(rx, ry, rz, reference)
    return unwrapAngleDegrees(rx, reference.rx),
        unwrapAngleDegrees(ry, reference.ry),
        unwrapAngleDegrees(rz, reference.rz)
end

-- Euler decomposition is only a shortest representation of a rotation. Near
-- the Y branch change, the visible base pose can legitimately report a Z
-- value on the other side of the origin even though the user dragged the Z
-- ring in the positive direction. Keep the matrix's signed shortest result
-- in that case; only unwrap when the pose explicitly indicates a turn beyond
-- 180 degrees. This preserves deliberate long rotations without converting
-- a normal +150 degree drag into a negative rotation.
local function capturedRotationAngle(raw, reference)
    if reference == nil or math.abs(reference) <= 180 then return raw end
    return unwrapAngleDegrees(raw, reference)
end

local function rotationToAnchorEuler(matrix)
    local axes = interactionAxes()
    local basis = {
        {axes.x.x, axes.y.x, axes.z.x},
        {axes.x.y, axes.y.y, axes.z.y},
        {axes.x.z, axes.y.z, axes.z.z},
    }
    local localRotation = multiplyRotation(transposeRotation(basis), multiplyRotation(matrix, basis))
    return matrixToEulerDegrees(localRotation)
end

local function rayAxisParameter(sx, sy, origin, axis)
    local ox, oy, oz, dx, dy, dz = mbm.getPickRay(sx, sy)
    local rx, ry, rz = ox - origin.x, oy - origin.y, oz - origin.z
    local a = dot(dx, dy, dz, dx, dy, dz)
    local b = dot(dx, dy, dz, axis.x, axis.y, axis.z)
    local c = dot(axis.x, axis.y, axis.z, axis.x, axis.y, axis.z)
    local d = dot(dx, dy, dz, rx, ry, rz)
    local e = dot(axis.x, axis.y, axis.z, rx, ry, rz)
    local denominator = a * c - b * b
    if math.abs(denominator) < 1e-6 then return nil end
    return (a * e - b * d) / denominator
end

local function raySphereDistance(sx, sy, center, radius)
    local ox, oy, oz, dx, dy, dz = mbm.getPickRay(sx, sy)
    local lx, ly, lz = ox - center.x, oy - center.y, oz - center.z
    local b = dot(lx, ly, lz, dx, dy, dz)
    local c = dot(lx, ly, lz, lx, ly, lz) - radius * radius
    local discriminant = b * b - c
    if discriminant < 0 then return nil end
    local distance = -b - math.sqrt(discriminant)
    return distance >= 0 and distance or -b + math.sqrt(discriminant)
end

local function rayAABBDistance(sx, sy, center, width, height, depth)
    local ox, oy, oz, dx, dy, dz = mbm.getPickRay(sx, sy)
    local minimum = {center.x - width * 0.5, center.y - height * 0.5, center.z - depth * 0.5}
    local maximum = {center.x + width * 0.5, center.y + height * 0.5, center.z + depth * 0.5}
    local origin = {ox, oy, oz}
    local direction = {dx, dy, dz}
    local nearDistance, farDistance = 0, math.huge
    for axis = 1, 3 do
        if math.abs(direction[axis]) < 1e-8 then
            if origin[axis] < minimum[axis] or origin[axis] > maximum[axis] then return nil end
        else
            local first = (minimum[axis] - origin[axis]) / direction[axis]
            local second = (maximum[axis] - origin[axis]) / direction[axis]
            if first > second then first, second = second, first end
            nearDistance = math.max(nearDistance, first)
            farDistance = math.min(farDistance, second)
            if nearDistance > farDistance then return nil end
        end
    end
    return farDistance >= 0 and nearDistance or nil
end

local function raySegmentDistance(sx, sy, a, b, radius)
    local ox, oy, oz, dx, dy, dz = mbm.getPickRay(sx, sy)
    local ax, ay, az = b.x - a.x, b.y - a.y, b.z - a.z
    local rx, ry, rz = ox - a.x, oy - a.y, oz - a.z
    local aa = dot(dx, dy, dz, dx, dy, dz)
    local ab = dot(dx, dy, dz, ax, ay, az)
    local bb = dot(ax, ay, az, ax, ay, az)
    local ar = dot(dx, dy, dz, rx, ry, rz)
    local br = dot(ax, ay, az, rx, ry, rz)
    local denominator = aa * bb - ab * ab
    local rayT, segmentT
    if math.abs(denominator) < 1e-6 then
        rayT = 0
        segmentT = bb > 1e-6 and math.max(0, math.min(1, br / bb)) or 0
    else
        rayT = (ab * br - bb * ar) / denominator
        segmentT = (aa * br - ab * ar) / denominator
        segmentT = math.max(0, math.min(1, segmentT))
        rayT = math.max(0, rayT)
    end
    local px, py, pz = ox + dx * rayT, oy + dy * rayT, oz + dz * rayT
    local qx, qy, qz = a.x + ax * segmentT, a.y + ay * segmentT, a.z + az * segmentT
    local ex, ey, ez = px - qx, py - qy, pz - qz
    return math.sqrt(ex * ex + ey * ey + ez * ez)
end

local function actorPosition(entry, refreshBounds)
    if entry.object then
        local ok, x, y, z = pcall(function() return entry.object:getAABBCenter(refreshBounds == true) end)
        if ok and x and y and z then return {x = x, y = y, z = z} end
    end
    return {
        x = displayBase(entry).x + entry.offset.x,
        y = displayBase(entry).y + entry.offset.y,
        z = displayBase(entry).z + entry.offset.z,
    }
end

local function actorMeshExtent(entry, refreshBounds)
    if not entry.object then return math.max(3, tonumber(entry.previewSize) or 40) end
    -- getAABB(true) is the current world-space size and includes the actor's
    -- scale and rotation. getSize(true) is only a geometry-size fallback.
    local ok, width, height, depth = pcall(function()
        return entry.object:getAABB(refreshBounds == true)
    end)
    local extent = ok and math.max(width or 0, height or 0, depth or 0) or 0
    if extent <= 0 then
        ok, width, height, depth = pcall(function() return entry.object:getSize(true) end)
        if ok then extent = math.max(width or 0, height or 0, depth or 0) end
    end
    return math.max(extent, 40 / 0.45)
end

function Bezier.markerSize(entry)
    return math.max(3, math.min(12, actorMeshExtent(entry, true) * 0.035))
end

function Bezier.meshWidth(entry)
    if not entry or not entry.object then return actorMeshExtent(entry or {}) end
    -- getSize(true) gives the mesh width on its local X axis, including scale.
    local ok, width = pcall(function() return entry.object:getSize(true) end)
    if ok and type(width) == 'number' and width > 0 then return width end
    ok, width = pcall(function() return entry.object:getAABB(true) end)
    if ok and type(width) == 'number' and width > 0 then return width end
    return actorMeshExtent(entry)
end

S.updateInitialDistanceVisual = function()
    local visual = S.initialDistanceVisual
    local event = S.events[S.selectedEvent]
    if visual.cameraPerspective ~= S.cameraPerspective then
        visual.cameraPerspective = S.cameraPerspective
        visual.dirty = true
    end
    if visual.event ~= event then
        visual.event = event
        visual.dirty = true
    end
    if not visual.dirty then return end
    visual.dirty = false
    local first, second = event and actor(event.actorA), event and actor(event.actorB)
    if S.cameraPerspective or not event or event.action ~= 'initial_distance' or
        not first or not second then
        for _, object in pairs(visual.objects) do object.visible = false end
        visual.visible = false
        return
    end

    local origin = {x = first.base.x, y = first.base.y, z = first.base.z}
    local secondPosition = {x = second.base.x, y = second.base.y, z = second.base.z}
    local dx, dy, dz = secondPosition.x - origin.x,
        secondPosition.y - origin.y, secondPosition.z - origin.z
    local axis = normalizedDirection(dx, dy, dz) or {x = 1, y = 0, z = 0}
    local function dimensions(entry)
        local width, height, depth
        if entry.object then
            local ok
            ok, width, height, depth = pcall(function() return entry.object:getAABB(true) end)
            if not ok or not width or not height or not depth or
                width <= 0 or height <= 0 or depth <= 0 then
                ok, width, height, depth = pcall(function() return entry.object:getSize(true) end)
            end
            if not ok then width, height, depth = nil, nil, nil end
        end
        local fallback = math.max(tonumber(entry.previewSize) or 40, 1)
        return math.max(width or fallback, 1), math.max(height or fallback, 1),
            math.max(depth or fallback, 1)
    end
    local firstWidth, firstHeight, firstDepth = dimensions(first)
    local secondWidth, secondHeight, secondDepth = dimensions(second)
    local capSize = math.max(3, math.min(16,
        math.max(firstWidth, firstHeight, firstDepth, secondWidth, secondHeight, secondDepth) * 0.08))
    local cameraRight = S.camera and S.camera:getNormal('R') or nil
    local cameraUp = S.camera and S.camera:getNormal('U') or nil
    local function projectDirection(direction)
        if not direction then return nil end
        local projection = direction.x * axis.x + direction.y * axis.y + direction.z * axis.z
        return normalizedDirection(direction.x - axis.x * projection,
            direction.y - axis.y * projection, direction.z - axis.z * projection)
    end
    local separationDirection = projectDirection(cameraRight) or projectDirection(cameraUp)
    if not separationDirection then separationDirection = normalizedDirection(axis.y, -axis.x, 0) end
    if not separationDirection then separationDirection = normalizedDirection(0, axis.z, -axis.y) end
    separationDirection = separationDirection or {x = 0, y = 0, z = 1}
    local capDirection = projectDirection(cameraUp) or projectDirection(cameraRight)
    if not capDirection then capDirection = normalizedDirection(axis.y, -axis.x, 0) end
    if not capDirection then capDirection = normalizedDirection(0, axis.z, -axis.y) end
    capDirection = capDirection or {x = 0, y = 0, z = 1}
    local lineSeparation = math.max(8, math.min(36, capSize * 2.25))

    local function pointAt(distance, lateralOffset)
        return {x = origin.x + axis.x * distance + separationDirection.x * lateralOffset,
            y = origin.y + axis.y * distance + separationDirection.y * lateralOffset,
            z = origin.z + axis.z * distance + separationDirection.z * lateralOffset}
    end
    local function updateLine(name, firstPoint, secondPoint, color)
        local points = {firstPoint.x, firstPoint.y, firstPoint.z,
            secondPoint.x, secondPoint.y, secondPoint.z}
        local object = visual.objects[name]
        if object then
            object:set(points, 1)
        else
            object = line:new('3d', 0, 0, 0)
            object:add(points)
            visual.objects[name] = object
        end
        object:setColor(table.unpack(color))
        object.alwaysOnTop = true
        object.alwaysOnTopPriority = 12
        object.alwaysRender = true
        object.visible = true
    end
    local function updateMeasurement(prefix, distance, lateralOffset, color)
        local startPoint = pointAt(0, lateralOffset)
        local endpoint = pointAt(distance, lateralOffset)
        updateLine(prefix .. '_line', startPoint, endpoint, color)
        for _, cap in ipairs({{startPoint, prefix .. '_start'}, {endpoint, prefix .. '_end'}}) do
            local point = cap[1]
            updateLine(cap[2],
                {x = point.x - capDirection.x * capSize,
                    y = point.y - capDirection.y * capSize,
                    z = point.z - capDirection.z * capSize},
                {x = point.x + capDirection.x * capSize,
                    y = point.y + capDirection.y * capSize,
                    z = point.z + capDirection.z * capSize}, color)
        end
        return endpoint
    end
    local minimum = math.max(0, tonumber(event.minDistance) or 0)
    local maximum = math.max(minimum, tonumber(event.maxDistance) or minimum)
    local minimumOffset = -lineSeparation * 0.5
    local maximumOffset = lineSeparation * 0.5
    local minimumEndpoint = updateMeasurement('minimum', minimum, minimumOffset, {1, 0.88, 0.12, 1})
    local maximumEndpoint = updateMeasurement('maximum', maximum, maximumOffset, {1, 0.46, 0.08, 1})
    visual.origin = origin
    visual.axis = axis
    visual.minimumEndpoint = minimumEndpoint
    visual.maximumEndpoint = maximumEndpoint
    visual.minimumOffset = minimumOffset
    visual.maximumOffset = maximumOffset
    visual.hitRadius = math.max(capSize * 1.8, 8)
    visual.visible = true
end

S.pickInitialDistanceHandle = function(x, y)
    local visual = S.initialDistanceVisual
    if not visual.visible then return nil end
    local best, bestDistance
    for _, handle in ipairs({
            {'minimum', visual.minimumEndpoint}, {'maximum', visual.maximumEndpoint}}) do
        local name, endpoint = handle[1], handle[2]
        local distance = raySphereDistance(x, y, endpoint, visual.hitRadius)
        if distance and (not bestDistance or distance < bestDistance) then
            best, bestDistance = name, distance
        end
    end
    return best
end

local function actorPickRadius(entry, refreshBounds)
    return actorMeshExtent(entry, refreshBounds) * 0.45
end

local function actorPickDistance(sx, sy, entry)
    local center = actorPosition(entry, true)
    local ok, width, height, depth = false, nil, nil, nil
    if entry.object then
        ok, width, height, depth = pcall(function() return entry.object:getAABB(true) end)
    end
    if ok and width and height and depth and width > 0 and height > 0 and depth > 0 then
        return rayAABBDistance(sx, sy, center, width, height, depth)
    end
    return raySphereDistance(sx, sy, center, actorPickRadius(entry, true))
end

local function eventHighlightVertices()
    local h = 0.5
    local corners = {
        {-h, -h, h}, {-h, h, h}, {h, h, h}, {h, -h, h},
        {-h, -h, -h}, {-h, h, -h}, {h, h, -h}, {h, -h, -h},
    }
    local faces = {
        {1, 2, 3}, {1, 3, 4}, {8, 7, 6}, {8, 6, 5},
        {5, 6, 2}, {5, 2, 1}, {4, 3, 7}, {4, 7, 8},
        {2, 6, 7}, {2, 7, 3}, {5, 1, 4}, {5, 4, 8},
    }
    local vertices = {}
    for _, face in ipairs(faces) do
        for _, index in ipairs(face) do
            local corner = corners[index]
            vertices[#vertices + 1] = corner[1]
            vertices[#vertices + 1] = corner[2]
            vertices[#vertices + 1] = corner[3]
        end
    end
    return vertices
end

local function cameraEvaluationContext()
    return {
        actor = actor,
        eventIsActive = eventIsActive,
        transformProgress = transformProgress,
        translationAtTime = Bezier.translationAtTime,
        interactionAxes = interactionAxes,
        anchorEulerRotation = anchorEulerRotation,
        multiplyRotation = multiplyRotation,
        eulerRotation = eulerRotation,
        identityRotation = identityRotation,
        axisRotation = axisRotation,
        anchorActor = S.anchorActor,
    }
end

local function evaluateCameraPose(time)
    if not S.cameraRig then return nil end
    return Camera.evaluate(S.cameraRig.base, S.events, time, cameraEvaluationContext())
end

local function updateCameraRigPreview()
    if not S.cameraRig then
        if S.cameraVisual.body then S.cameraVisual.body.visible = false end
        if S.cameraVisual.focus then S.cameraVisual.focus.visible = false end
        if S.cameraVisual.frustum then S.cameraVisual.frustum.visible = false end
        S.cameraPreviewDirty = false
        S.cameraPreviewTime = S.time
        S.cameraPerspectiveDirty = false
        return
    end
    if not S.cameraPreviewDirty and S.cameraPreviewTime == S.time then return end
    local pose = evaluateCameraPose(S.time)
    if not pose then return end
    S.cameraRig.preview = pose
    if S.cameraPerspective then
        -- Refresh temporary navigation from the timeline's evaluated pose.
        S.cameraPerspectivePose = pose
        S.cameraPerspectiveDirty = false
        applyCameraRigPose(S.cameraPerspectivePose)
        S.cameraPreviewDirty = false
        S.cameraPreviewTime = S.time
        return
    end
    local body = S.cameraVisual.body
    if not body then
        body = shape:new('3d', 0, 0, 0)
        if not body:create(eventHighlightVertices(), nil, 'interaction_animation_camera_body') then
            body:destroy()
            body = nil
        else
            body:setColor(0.2, 0.85, 1, 0.38)
            body.alwaysOnTop = true
            body.alwaysOnTopPriority = 12
            body.alwaysRender = true
            S.cameraVisual.body = body
        end
    end
    local focusMarker = S.cameraVisual.focus
    if not focusMarker then
        focusMarker = shape:new('3d', 0, 0, 0)
        if focusMarker:create(eventHighlightVertices(), nil, 'interaction_animation_camera_focus') then
            focusMarker:setColor(1, 0.7, 0.2, 1)
            focusMarker.alwaysOnTop = true
            focusMarker.alwaysOnTopPriority = 13
            focusMarker.alwaysRender = true
            S.cameraVisual.focus = focusMarker
        else
            focusMarker:destroy()
            focusMarker = nil
        end
    end
    local frustum = S.cameraVisual.frustum
    if not frustum then
        frustum = line:new('3d', 0, 0, 0)
        frustum.alwaysOnTop = true
        frustum.alwaysOnTopPriority = 11
        frustum.alwaysRender = true
        S.cameraVisual.frustum = frustum
    end
    if body then
        body:setPos(pose.position.x, pose.position.y, pose.position.z)
        body:setScale(12, 12, 12)
        body.visible = not S.cameraPerspective
    end
    if focusMarker then
        focusMarker:setPos(pose.focus.x, pose.focus.y, pose.focus.z)
        focusMarker:setScale(5, 5, 5)
        focusMarker.visible = not S.cameraPerspective
    end
    local view = Camera.subtract(pose.focus, pose.position)
    local forward = Camera.normalize(view, {x = 0, y = 0, z = 1})
    local right = Camera.normalize(Camera.cross(forward, pose.up), {x = 1, y = 0, z = 0})
    local up = Camera.normalize(Camera.cross(right, forward), {x = 0, y = 1, z = 0})
    local viewLength = math.max(30, math.min(180, math.sqrt(Camera.dot(view, view)) * 0.28))
    local center = Camera.add(pose.position, Camera.scale(forward, viewLength))
    local halfHeight = math.max(8, math.min(viewLength * 1.2,
        viewLength * math.tan(math.rad(clamp(pose.fieldOfView or
            S.cameraRig.base.fieldOfView or S.editorCameraFieldOfView, 1, 178) * 0.5))))
    local halfWidth = halfHeight * 0.72
    local corners = {
        Camera.add(Camera.add(center, Camera.scale(right, -halfWidth)), Camera.scale(up, -halfHeight)),
        Camera.add(Camera.add(center, Camera.scale(right, -halfWidth)), Camera.scale(up, halfHeight)),
        Camera.add(Camera.add(center, Camera.scale(right, halfWidth)), Camera.scale(up, halfHeight)),
        Camera.add(Camera.add(center, Camera.scale(right, halfWidth)), Camera.scale(up, -halfHeight)),
    }
    local points = {}
    local function segment(a, b)
        points[#points + 1] = a.x
        points[#points + 1] = a.y
        points[#points + 1] = a.z
        points[#points + 1] = b.x
        points[#points + 1] = b.y
        points[#points + 1] = b.z
    end
    segment(pose.position, pose.focus)
    for index = 1, 4 do segment(pose.position, corners[index]) end
    for index = 1, 4 do segment(corners[index], corners[index % 4 + 1]) end
    frustum:setColor(0.2, 0.85, 1, 1)
    if not S.cameraVisual.hasGeometry then
        frustum:add(points)
        S.cameraVisual.hasGeometry = true
    else
        frustum:set(points, 1)
    end
    frustum.visible = not S.cameraPerspective
    S.cameraPreviewDirty = false
    S.cameraPreviewTime = S.time
end

local function ensurePlaceholderVisual(id, entry)
    if not isPlaceholder(entry) then return nil end
    if entry.previewObject then return entry.previewObject end
    local object = shape:new('3d', 0, 0, 0)
    if not object:create(eventHighlightVertices(), nil,
        'interaction_animation_placeholder_' .. tostring(id)) then
        object:destroy()
        return nil
    end
    object:setColor(0.15, 0.75, 1.0, 0.22)
    object.alwaysOnTop = true
    object.alwaysOnTopPriority = 3
    object.alwaysRender = true
    object.visible = true
    entry.previewObject = object
    return object
end

local function hideBezierOverlay()
    local overlay = S.bezierOverlay
    if overlay.curve then overlay.curve.visible = false end
    for _, object in ipairs(overlay.guides) do object.visible = false end
    for index = 0, 3 do
        local object = overlay.pointObjects[index]
        if object then object.visible = false end
    end
    overlay.points = {}
    overlay.event = nil
    overlay.actor = nil
    overlay.signature = nil
    overlay.selectedPoint = -1
end

local function updateBezierOverlay()
    local overlay = S.bezierOverlay
    local event = S.events[S.selectedEvent]
    local entry = event and event.action == 'transform' and event.transition == 'bezier'
        and actor(event.target) or nil
    if not entry then
        hideBezierOverlay()
        return
    end
    Bezier.ensure(event)
    local axes = interactionAxes()
    local markerSize = Bezier.markerSize(entry)
    local startTime, endTime = transitionRange(event, projectDuration())
    local prefixAtStart = Bezier.otherTranslation(event.target, startTime, event)
    local prefixAtEnd = Bezier.otherTranslation(event.target, endTime, event)
    local points = {}
    points[0] = Bezier.worldPoint(entry, prefixAtStart, axes)
    points[1] = Bezier.worldPoint(entry, Bezier.add(prefixAtStart, Bezier.point(event, 1)), axes)
    points[2] = Bezier.worldPoint(entry, Bezier.add(prefixAtStart, Bezier.point(event, 2)), axes)
    points[3] = Bezier.worldPoint(entry, Bezier.add(prefixAtEnd, Bezier.point(event, 3)), axes)
    local signatureParts = {tostring(event), tostring(entry), S.bezierOverlay.selectedPoint,
        string.format('size=%.5g', markerSize)}
    for index = 0, 3 do
        local point = points[index]
        signatureParts[#signatureParts + 1] = string.format('%.9g,%.9g,%.9g', point.x, point.y, point.z)
    end
    for _, candidate in ipairs(S.events) do
        if candidate.action == 'transform' and candidate.target == event.target then
            Bezier.ensure(candidate)
            signatureParts[#signatureParts + 1] = table.concat({
                tostring(candidate.transition), tostring(candidate.time),
                tostring(candidate.transitionStart), tostring(candidate.transitionEnd),
                tostring(candidate.x), tostring(candidate.y), tostring(candidate.z),
                tostring(candidate.bezier and candidate.bezier.p1.x),
                tostring(candidate.bezier and candidate.bezier.p1.y),
                tostring(candidate.bezier and candidate.bezier.p1.z),
                tostring(candidate.bezier and candidate.bezier.p2.x),
                tostring(candidate.bezier and candidate.bezier.p2.y),
                tostring(candidate.bezier and candidate.bezier.p2.z),
            }, ',')
        end
    end
    local signature = table.concat(signatureParts, '|')
    if overlay.signature == signature then return end

    overlay.signature = signature
    overlay.event = event
    overlay.actor = event.target
    overlay.points = points
    local curvePoints = {}
    for sample = 0, 32 do
        local parameter = sample / 32
        local sampleTime = startTime + (endTime - startTime) * parameter
        local localPoint = Bezier.add(
            Bezier.otherTranslation(event.target, sampleTime, event),
            Bezier.position(event, parameter))
        local point = Bezier.worldPoint(entry, localPoint, axes)
        curvePoints[#curvePoints + 1] = point.x
        curvePoints[#curvePoints + 1] = point.y
        curvePoints[#curvePoints + 1] = point.z
    end
    local curveCreated = false
    if not overlay.curve then
        overlay.curve = line:new('3d', 0, 0, 0)
        overlay.curve.alwaysOnTop = true
        overlay.curve.alwaysOnTopPriority = 7
        overlay.curve.alwaysRender = true
        curveCreated = true
    end
    if curveCreated then overlay.curve:add(curvePoints) else overlay.curve:set(curvePoints, 1) end
    overlay.curve:setColor(1, 0.85, 0.15, 1)
    overlay.curve.visible = true

    local guideCount = 0
    for segment = 0, 2 do
        local fromPoint, toPoint = points[segment], points[segment + 1]
        for dash = 0, 7 do
            guideCount = guideCount + 1
            local first = dash / 8
            local last = first + 0.55 / 8
            local a = {
                x = fromPoint.x + (toPoint.x - fromPoint.x) * first,
                y = fromPoint.y + (toPoint.y - fromPoint.y) * first,
                z = fromPoint.z + (toPoint.z - fromPoint.z) * first,
            }
            local b = {
                x = fromPoint.x + (toPoint.x - fromPoint.x) * last,
                y = fromPoint.y + (toPoint.y - fromPoint.y) * last,
                z = fromPoint.z + (toPoint.z - fromPoint.z) * last,
            }
            local object = overlay.guides[guideCount]
            if not object then
                object = line:new('3d', 0, 0, 0)
                overlay.guides[guideCount] = object
                object.alwaysOnTop = true
                object.alwaysOnTopPriority = 6
                object.alwaysRender = true
                object:add({a.x, a.y, a.z, b.x, b.y, b.z})
            else
                object:set({a.x, a.y, a.z, b.x, b.y, b.z}, 1)
            end
            object:setColor(0.95, 0.65, 0.1, 0.75)
            object.visible = true
        end
    end
    for index = guideCount + 1, #overlay.guides do overlay.guides[index].visible = false end

    local colors = {
        [0] = {0.7, 0.7, 0.7, 1},
        [1] = {1, 0.45, 0.1, 1},
        [2] = {1, 0.45, 0.1, 1},
        [3] = {0.25, 1, 0.35, 1},
    }
    for index = 0, 3 do
        local object = overlay.pointObjects[index]
        if not object then
            object = shape:new('3d', 0, 0, 0)
            if object:create(eventHighlightVertices(), nil,
                'interaction_animation_bezier_point_' .. tostring(index)) then
                object.alwaysOnTop = true
                object.alwaysOnTopPriority = 8
                object.alwaysRender = true
                overlay.pointObjects[index] = object
            else
                object:destroy()
                object = nil
            end
        end
        if object then
            local point = points[index]
            local color = colors[index]
            object:setPos(point.x, point.y, point.z)
            local size = index == overlay.selectedPoint and markerSize * 1.35 or markerSize
            object:setScale(size, size, size)
            object:setColor(table.unpack(color))
            object.visible = true
        end
    end
end

local function pickBezierPoint(sx, sy)
    local overlay = S.bezierOverlay
    local entry = overlay.actor and actor(overlay.actor) or nil
    if not entry or not overlay.points then return nil end
    local bestIndex, bestDistance
    local radius = math.max(Bezier.markerSize(entry) * 0.85, 4)
    for index = 0, 3 do
        local point = overlay.points[index]
        local distance = point and raySphereDistance(sx, sy, point, radius) or nil
        if distance and (not bestDistance or distance < bestDistance) then
            bestIndex, bestDistance = index, distance
        end
    end
    return bestIndex
end

local function hideEventHighlight()
    local highlight = S.eventHighlight
    highlight.actor = nil
    highlight.remaining = 0
    if highlight.shape then highlight.shape.visible = false end
    if highlight.line then highlight.line.visible = false end
end

local function ensureEventHighlight()
    local highlight = S.eventHighlight
    if highlight.shape and highlight.line then return true end
    local object = shape:new('3d', 0, 0, 0)
    if not object:create(eventHighlightVertices(), nil, 'interaction_animation_event_highlight') then
        object:destroy()
        return false
    end
    object:setColor(1, 0.65, 0.05, 0.12)
    object.alwaysOnTop = true
    object.alwaysOnTopPriority = 5
    object.alwaysRender = true
    object.visible = false
    local outline = line:new('3d', 0, 0, 0)
    outline:drawBounding(object, false)
    outline:setColor(1, 0.75, 0.1)
    outline.alwaysOnTop = true
    outline.alwaysOnTopPriority = 6
    outline.alwaysRender = true
    outline.visible = false
    highlight.shape = object
    highlight.line = outline
    return true
end

local function showEventHighlight(event)
    local id = event and event.action ~= 'notify' and event.target or nil
    local entry = id and actor(id) or nil
    if not entry or not actorVisual(entry) or not ensureEventHighlight() then
        hideEventHighlight()
        return
    end
    S.eventHighlight.actor = id
    S.eventHighlight.remaining = 3
end

local function updateEventHighlight(delta)
    local highlight = S.eventHighlight
    if not highlight.actor then return end
    highlight.remaining = highlight.remaining - math.max(delta or 0, 0)
    local entry = actor(highlight.actor)
    if highlight.remaining <= 0 or not entry or not actorVisual(entry) then
        hideEventHighlight()
        return
    end
    local ok, width, height, depth = false, nil, nil, nil
    if entry.object then
        ok, width, height, depth = pcall(function() return entry.object:getAABB(true) end)
        if not ok or not width or not height or not depth then
            ok, width, height, depth = pcall(function() return entry.object:getSize(true) end)
        end
    else
        width, height, depth = actorMeshExtent(entry), actorMeshExtent(entry), actorMeshExtent(entry)
        ok = true
    end
    if not ok then
        hideEventHighlight()
        return
    end
    width, height, depth = math.max(width or 0.01, 0.01), math.max(height or 0.01, 0.01),
        math.max(depth or 0.01, 0.01)
    local center = actorPosition(entry)
    local scale = 1.10
    highlight.shape:setPos(center.x, center.y, center.z)
    highlight.shape:setScale(width * scale, height * scale, depth * scale)
    highlight.shape.visible = true
    highlight.line:setPos(center.x, center.y, center.z)
    highlight.line:setScale(width * scale, height * scale, depth * scale)
    highlight.line.visible = true
end

hideGizmo = function()
    for _, object in pairs(S.gizmo.axes) do object.visible = false end
    for _, object in pairs(S.gizmo.rings) do object.visible = false end
    S.gizmo.origin = nil
    S.gizmo.length = nil
    S.gizmo.radius = nil
    S.gizmo.axesWorld = nil
    S.gizmo.target = nil
end

normalizedDirection = function(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    if length <= 1e-8 then return nil end
    return {x = x / length, y = y / length, z = z / length}
end

local function rayPlaneHit(sx, sy, point, normal)
    local ok, ox, oy, oz, dx, dy, dz = pcall(mbm.getPickRay, sx, sy)
    if not ok then return nil end
    local denominator = normal.x * dx + normal.y * dy + normal.z * dz
    if math.abs(denominator) < 1e-6 then return nil end
    local distance = ((point.x - ox) * normal.x + (point.y - oy) * normal.y +
        (point.z - oz) * normal.z) / denominator
    if distance < 0 then return nil end
    return ox + dx * distance, oy + dy * distance, oz + dz * distance
end

local function updateGizmo()
    if S.cameraPerspective then
        hideGizmo()
        return
    end
    local overlay = S.bezierOverlay
    local bezierEntry = overlay.actor and actor(overlay.actor) or nil
    local bezierPoint = bezierEntry and overlay.points[overlay.selectedPoint] or nil
    local isBezierTarget = not S.selectedCamera and bezierEntry and bezierPoint and overlay.selectedPoint >= 0 and
        overlay.selectedPoint <= 3
    local isCameraTarget = S.selectedCamera and S.cameraRig and S.cameraRig.preview
    local entry = not isCameraTarget and
        (isBezierTarget and bezierEntry or (S.selectedActor and actor(S.selectedActor) or nil)) or nil
    if not isCameraTarget and (not entry or not actorVisual(entry)) then
        hideGizmo()
        return
    end
    local origin, length, axesWorld
    if isCameraTarget then
        local pose = S.cameraRig.preview
        origin = pose.position
        local forward = Camera.normalize(Camera.subtract(pose.focus, pose.position),
            {x = 0, y = 0, z = 1})
        local right = Camera.normalize(Camera.cross(forward, pose.up), {x = 1, y = 0, z = 0})
        local up = Camera.normalize(Camera.cross(right, forward), {x = 0, y = 1, z = 0})
        axesWorld = {x = right, y = up, z = forward}
        length = 48
    else
        origin = isBezierTarget and bezierPoint or actorPosition(entry)
        length = math.max(actorMeshExtent(entry) * 0.8, 32)
        axesWorld = interactionAxes()
    end
    local previousOrigin, previousLength = S.gizmo.origin, S.gizmo.length
    local previousAxes = S.gizmo.axesWorld
    local originChanged = not previousOrigin or previousOrigin.x ~= origin.x or
        previousOrigin.y ~= origin.y or previousOrigin.z ~= origin.z
    local lengthChanged = not previousLength or math.abs(previousLength - length) > 1e-6
    local axesChanged = not previousAxes
    if previousAxes then
        for _, name in ipairs({'x', 'y', 'z'}) do
            local oldAxis, newAxis = previousAxes[name], axesWorld[name]
            if math.abs(oldAxis.x - newAxis.x) > 1e-6 or math.abs(oldAxis.y - newAxis.y) > 1e-6 or
                    math.abs(oldAxis.z - newAxis.z) > 1e-6 then
                axesChanged = true
                break
            end
        end
    end
    local definitions = {
        x = {axis = axesWorld.x, color = {1, 0.15, 0.15, 1}},
        y = {axis = axesWorld.y, color = {0.15, 1, 0.2, 1}},
        z = {axis = axesWorld.z, color = {0.2, 0.45, 1, 1}},
    }
    for name, definition in pairs(definitions) do
        local object = S.gizmo.axes[name]
        local axis = definition.axis
        local points = {0, 0, 0, axis.x * length, axis.y * length, axis.z * length}
        if object then
            if lengthChanged or axesChanged then object:set(points, 1) end
        else
            object = line:new('3d', 0, 0, 0)
            object:add(points)
            S.gizmo.axes[name] = object
        end
        object.alwaysOnTop = true
        object.alwaysOnTopPriority = 10
        object.alwaysRender = true
        if originChanged then object:setPos(origin.x, origin.y, origin.z) end
        object:setColor(table.unpack(definition.color))
        object.visible = isBezierTarget or S.transformMode == 'move'
    end
    local radius = isCameraTarget and 32 or math.max(actorMeshExtent(entry) * 0.55, 20)
    local previousRadius = S.gizmo.radius
    local radiusChanged = not previousRadius or math.abs(previousRadius - radius) > 1e-6 or axesChanged
    local ringDefinitions = {
        x = {u = axesWorld.y, v = axesWorld.z, color = {1, 0.15, 0.15, 1}},
        y = {u = axesWorld.z, v = axesWorld.x, color = {0.15, 1, 0.2, 1}},
        z = {u = axesWorld.x, v = axesWorld.y, color = {0.2, 0.45, 1, 1}},
    }
    for name, definition in pairs(ringDefinitions) do
        local object = S.gizmo.rings[name]
        local created = false
        if not object then
            object = line:new('3d', 0, 0, 0)
            S.gizmo.rings[name] = object
            radiusChanged = true
            created = true
        end
        if created or radiusChanged then
            local points = {}
            for item = 0, 64 do
                local angle = item / 64 * math.pi * 2
                points[#points + 1] = (definition.u.x * math.cos(angle) + definition.v.x * math.sin(angle)) * radius
                points[#points + 1] = (definition.u.y * math.cos(angle) + definition.v.y * math.sin(angle)) * radius
                points[#points + 1] = (definition.u.z * math.cos(angle) + definition.v.z * math.sin(angle)) * radius
            end
            if created then object:add(points) else object:set(points, 1) end
        end
        object.alwaysOnTop = true
        object.alwaysOnTopPriority = 20
        object.alwaysRender = true
        if originChanged then object:setPos(origin.x, origin.y, origin.z) end
        object:setColor(table.unpack(definition.color))
        object.visible = not isBezierTarget and S.transformMode == 'rotate'
    end
    S.gizmo.origin = origin
    S.gizmo.length = length
    S.gizmo.radius = radius
    S.gizmo.axesWorld = axesWorld
    if isCameraTarget then
        S.gizmo.target = {kind = 'camera'}
    elseif isBezierTarget then
        S.gizmo.target = {kind = 'bezier', actor = overlay.actor, point = overlay.selectedPoint}
    else
        S.gizmo.target = {kind = 'actor', actor = S.selectedActor}
    end
end

local function pickActor(sx, sy)
    local bestId, bestDistance
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        if actorVisual(entry) and entry.selectable ~= false then
            local distance = actorPickDistance(sx, sy, entry)
            if distance and (not bestDistance or distance < bestDistance) then
                bestId, bestDistance = id, distance
            end
        end
    end
    return bestId
end

local function pickCameraRig(sx, sy)
    if not S.cameraRig or not S.cameraRig.preview then return nil end
    return raySphereDistance(sx, sy, S.cameraRig.preview.position, 16)
end

local function pickGizmoAxis(sx, sy)
    local target = S.gizmo.target
    if (S.transformMode ~= 'move' and not (target and target.kind == 'bezier')) or
        not S.gizmo.origin or not S.gizmo.length or not S.gizmo.axesWorld then return nil end
    local bestName, bestDistance
    local threshold = math.max(S.gizmo.length * 0.12, 12)
    for name, axis in pairs(S.gizmo.axesWorld) do
        local endpoint = {
            x = S.gizmo.origin.x + axis.x * S.gizmo.length,
            y = S.gizmo.origin.y + axis.y * S.gizmo.length,
            z = S.gizmo.origin.z + axis.z * S.gizmo.length,
        }
        local distance = raySegmentDistance(sx, sy, S.gizmo.origin, endpoint, threshold)
        if distance and distance <= threshold and (not bestDistance or distance < bestDistance) then
            bestName, bestDistance = name, distance
        end
    end
    return bestName
end

local function pickRotationRing(sx, sy)
    if (S.transformMode ~= 'rotate' or (S.gizmo.target and S.gizmo.target.kind == 'bezier')) or
        not S.gizmo.origin or not S.gizmo.radius or not S.gizmo.axesWorld then
        return nil
    end
    local tolerance = math.max(S.gizmo.radius * 0.12, 12)
    local best, bestError
    for name, axis in pairs(S.gizmo.axesWorld) do
        local wx, wy, wz = rayPlaneHit(sx, sy, S.gizmo.origin, axis)
        if wx then
            local vx, vy, vz = wx - S.gizmo.origin.x, wy - S.gizmo.origin.y, wz - S.gizmo.origin.z
            local radial = math.sqrt(vx * vx + vy * vy + vz * vz)
            local error = math.abs(radial - S.gizmo.radius)
            if error <= tolerance and (not bestError or error < bestError) then
                local direction = normalizedDirection(vx, vy, vz)
                if direction then
                    best = {name = name, axis = axis, direction = direction}
                    bestError = error
                end
            end
        end
    end
    return best
end

local function setOriginsVisible(visible)
    S.showOrigins = visible == true
    for _, object in pairs(S.originLines) do
        if object then object.visible = S.showOrigins end
    end
end

local function beginViewportInteraction(key, x, y)
    if tImGui.GetWantCaptureMouse() then return end
    if S.cameraPerspective then
        if key == 0 then
            S.cameraDrag = {kind = 'rig_look', startX = x, startY = y}
        elseif key == 1 then
            S.cameraDrag = {kind = 'rig_pan', startX = x, startY = y}
        end
        return
    end
    if key == 0 then
        local distanceHandle = S.pickInitialDistanceHandle(x, y)
        if distanceHandle then
            local visual = S.initialDistanceVisual
            local event = S.events[S.selectedEvent]
            local startParameter = rayAxisParameter(x, y, visual.origin, visual.axis)
            if event and startParameter then
                S.playing = false
                S.gizmo.drag = {
                    mode = 'initial_distance',
                    distanceKind = distanceHandle,
                    startDistance = distanceHandle == 'minimum' and
                        (tonumber(event.minDistance) or 0) or (tonumber(event.maxDistance) or 0),
                    startParameter = startParameter,
                    origin = cloneTable(visual.origin),
                    axis = cloneTable(visual.axis),
                }
                return
            end
        end
        local bezierPoint = pickBezierPoint(x, y)
        if bezierPoint ~= nil then
            S.bezierOverlay.selectedPoint = bezierPoint
            S.gizmo.drag = nil
            updateBezierOverlay()
            updateGizmo()
            return
        end
        local cameraDistance = pickCameraRig(x, y)
        if cameraDistance and not S.selectedCamera then
            S.selectedCamera = true
            S.selectedActor = nil
            S.selectedEvent = 0
            S.bezierOverlay.selectedPoint = -1
            S.gizmo.drag = nil
            updateGizmo()
            return
        end
        local picked = pickActor(x, y)
        if picked and picked ~= S.selectedActor and not S.selectedCamera then
            S.selectedActor = picked
            S.selectedCamera = false
            S.selectedEvent = 0
            S.bezierOverlay.selectedPoint = -1
            S.gizmo.drag = nil
            updateGizmo()
            return
        end
        local gizmoTarget = S.gizmo.target
        local isCameraTarget = gizmoTarget and gizmoTarget.kind == 'camera' and S.cameraRig
        local entry = not isCameraTarget and
            (gizmoTarget and gizmoTarget.kind == 'bezier' and actor(gizmoTarget.actor) or
                (S.selectedActor and actor(S.selectedActor) or nil)) or nil
        local ring = (S.selectedActor or isCameraTarget) and pickRotationRing(x, y) or nil
        if ring and S.gizmo.origin then
            if S.playing then S.playing = false end
            if isCameraTarget then
                S.gizmo.drag = {
                    mode = 'rotate',
                    targetKind = 'camera',
                    axisName = ring.name,
                    axis = cloneTable(ring.axis),
                    startDirection = cloneTable(ring.direction),
                    origin = cloneTable(S.gizmo.origin),
                    basePose = cloneTable(S.cameraRig.base),
                    lastAngle = 0,
                    accumulatedAngle = 0,
                    startX = x,
                    startY = y,
                    moved = false,
                }
                return
            elseif entry then
                S.gizmo.drag = {
                    mode = 'rotate',
                    actor = S.selectedActor,
                    axisName = ring.name,
                    axis = cloneTable(ring.axis),
                    startDirection = cloneTable(ring.direction),
                    origin = cloneTable(S.gizmo.origin),
                    base = cloneTable(displayBase(entry)),
                    lastAngle = 0,
                    accumulatedAngle = 0,
                    lastEuler = {
                        rx = displayBase(entry).rx,
                        ry = displayBase(entry).ry,
                        rz = displayBase(entry).rz,
                    },
                    rotationIntentBase = cloneTable(entry.rotationIntent and
                        entry.rotationIntent.angles or {x = 0, y = 0, z = 0}),
                    startX = x,
                    startY = y,
                    moved = false,
                }
                return
            end
        end
        local axisName = S.gizmo.target and pickGizmoAxis(x, y) or nil
        if axisName and S.gizmo.origin then
            local axis = S.gizmo.axesWorld[axisName]
            local parameter = rayAxisParameter(x, y, S.gizmo.origin, axis)
            if parameter then
                local target = S.gizmo.target
                if target and target.kind == 'bezier' then
                    if target.point == 0 then return end
                    local event = S.events[S.selectedEvent]
                    local point = event and Bezier.point(event, target.point) or nil
                    if not point then return end
                    if S.playing then S.playing = false end
                    S.gizmo.drag = {
                        mode = 'move',
                        targetKind = 'bezier',
                        actor = target.actor,
                        point = target.point,
                        axisName = axisName,
                        axis = cloneTable(axis),
                        startParameter = parameter,
                        startPoint = point,
                        origin = cloneTable(S.gizmo.origin),
                        startX = x,
                        startY = y,
                        moved = false,
                    }
                    return
                end
                if target and target.kind == 'camera' and S.cameraRig then
                    if S.playing then S.playing = false end
                    S.gizmo.drag = {
                        mode = 'move',
                        targetKind = 'camera',
                        axisName = axisName,
                        axis = cloneTable(axis),
                        startParameter = parameter,
                        origin = cloneTable(S.gizmo.origin),
                        basePose = cloneTable(S.cameraRig.base),
                        startX = x,
                        startY = y,
                        moved = false,
                    }
                    return
                elseif entry then
                    if S.playing then S.playing = false end
                    S.gizmo.drag = {
                        mode = 'move',
                        actor = S.selectedActor,
                        axisName = axisName,
                        axis = cloneTable(axis),
                        startParameter = parameter,
                        origin = cloneTable(S.gizmo.origin),
                        base = cloneTable(displayBase(entry)),
                        startX = x,
                        startY = y,
                        moved = false,
                    }
                    return
                end
            end
        end
        if cameraDistance and S.selectedCamera then return end
        if picked then
            S.selectedActor = picked
            S.selectedCamera = false
            S.selectedEvent = 0
            S.bezierOverlay.selectedPoint = -1
            updateGizmo()
            return
        end
        if cameraDistance then return end
        S.selectedActor = nil
        S.selectedCamera = false
        S.bezierOverlay.selectedPoint = -1
        hideGizmo()
        S.cameraDrag = {
            kind = S.cameraOrbitAroundFocus and 'orbit' or 'look',
            startX = x,
            startY = y,
        }
    elseif key == 1 then
        S.cameraDrag = {kind = 'pan', startX = x, startY = y}
    end
end

local function updateViewportInteraction(x, y)
    local drag = S.gizmo.drag
    if drag then
        if drag.mode == 'initial_distance' then
            local event = S.events[S.selectedEvent]
            local parameter = rayAxisParameter(x, y, drag.origin, drag.axis)
            if event and event.action == 'initial_distance' and parameter then
                local distance = math.max(0,
                    drag.startDistance + parameter - drag.startParameter)
                if drag.distanceKind == 'minimum' then
                    event.minDistance = math.min(distance, tonumber(event.maxDistance) or distance)
                else
                    event.maxDistance = math.max(distance, tonumber(event.minDistance) or 0)
                end
                S.initialDistanceVisual.dirty = true
                drag.moved = true
                S.modified = true
            end
            return
        end
        local entry = actor(drag.actor)
        if drag.targetKind == 'camera' and not S.cameraRig then return end
        if drag.targetKind ~= 'camera' and not entry then return end
        if drag.mode == 'move' then
            local parameter = rayAxisParameter(x, y, drag.origin, drag.axis)
            if parameter then
                local amount = parameter - drag.startParameter
                if drag.targetKind == 'bezier' then
                    local event = S.events[S.selectedEvent]
                    if event and event.action == 'transform' and event.transition == 'bezier' then
                        local axes = interactionAxes()
                        local point = {
                            x = drag.startPoint.x,
                            y = drag.startPoint.y,
                            z = drag.startPoint.z,
                        }
                        local amountX = axes.x.x * drag.axis.x + axes.x.y * drag.axis.y + axes.x.z * drag.axis.z
                        local amountY = axes.y.x * drag.axis.x + axes.y.y * drag.axis.y + axes.y.z * drag.axis.z
                        local amountZ = axes.z.x * drag.axis.x + axes.z.y * drag.axis.y + axes.z.z * drag.axis.z
                        point.x = point.x + amount * amountX
                        point.y = point.y + amount * amountY
                        point.z = point.z + amount * amountZ
                        Bezier.setPoint(event, drag.point, point)
                        S.modified = true
                        seekAll(S.time, false)
                    end
                elseif drag.targetKind == 'camera' and S.cameraRig then
                    local base = S.cameraRig.base
                    base.position = {
                        x = drag.basePose.position.x + drag.axis.x * amount,
                        y = drag.basePose.position.y + drag.axis.y * amount,
                        z = drag.basePose.position.z + drag.axis.z * amount,
                    }
                    base.focus = {
                        x = drag.basePose.focus.x + drag.axis.x * amount,
                        y = drag.basePose.focus.y + drag.axis.y * amount,
                        z = drag.basePose.focus.z + drag.axis.z * amount,
                    }
                    S.cameraPreviewDirty = true
                    drag.moved = true
                    S.modified = true
                else
                    local base = editableBase(entry)
                    base.x = drag.base.x + drag.axis.x * amount
                    base.y = drag.base.y + drag.axis.y * amount
                    base.z = drag.base.z + drag.axis.z * amount
                    applyTransform(entry)
                end
                drag.moved = true
                S.modified = true
            end
        else
            local wx, wy, wz = rayPlaneHit(x, y, drag.origin, drag.axis)
            if wx then
                local current = normalizedDirection(wx - drag.origin.x, wy - drag.origin.y, wz - drag.origin.z)
                if current then
                    local start = drag.startDirection
                    local crossX = start.y * current.z - start.z * current.y
                    local crossY = start.z * current.x - start.x * current.z
                    local crossZ = start.x * current.y - start.y * current.x
                    local sinAngle = drag.axis.x * crossX + drag.axis.y * crossY + drag.axis.z * crossZ
                    local cosAngle = math.max(-1, math.min(1,
                        start.x * current.x + start.y * current.y + start.z * current.z))
                    local angle = math.atan(sinAngle, cosAngle)
                    local deltaAngle = angle - drag.lastAngle
                    if deltaAngle > math.pi then
                        deltaAngle = deltaAngle - 2 * math.pi
                    elseif deltaAngle < -math.pi then
                        deltaAngle = deltaAngle + 2 * math.pi
                    end
                    drag.accumulatedAngle = drag.accumulatedAngle + deltaAngle
                    drag.lastAngle = angle
                    if drag.targetKind == 'camera' and S.cameraRig then
                        local view = Camera.subtract(drag.basePose.focus, drag.basePose.position)
                        local viewLength = math.sqrt(Camera.dot(view, view))
                        if viewLength <= 1e-8 then
                            view = {x = 0, y = 0, z = 1}
                        end
                        local rotatedView = Camera.rotate(drag.axis, drag.accumulatedAngle,
                            view, axisRotation)
                        local forward = Camera.normalize(rotatedView, {x = 0, y = 0, z = 1})
                        local rotatedUp = Camera.rotate(drag.axis, drag.accumulatedAngle,
                            drag.basePose.up, axisRotation)
                        rotatedUp = Camera.subtract(rotatedUp,
                            Camera.scale(forward, Camera.dot(rotatedUp, forward)))
                        local base = S.cameraRig.base
                        base.position = cloneTable(drag.basePose.position)
                        base.focus = Camera.add(base.position, rotatedView)
                        base.up = Camera.normalize(rotatedUp, {x = 0, y = 1, z = 0})
                        S.cameraPreviewDirty = true
                    else
                        local baseRotation = eulerRotation(math.rad(drag.base.rx), math.rad(drag.base.ry),
                            math.rad(drag.base.rz))
                        local rotated = multiplyRotation(baseRotation,
                            axisRotation(drag.axis, drag.accumulatedAngle))
                        local base = editableBase(entry)
                        local rx, ry, rz = matrixToEulerDegrees(rotated)
                        base.rx, base.ry, base.rz = unwrapEulerDegrees(rx, ry, rz, drag.lastEuler)
                        drag.lastEuler = {rx = base.rx, ry = base.ry, rz = base.rz}
                        local rotationIntent = entry.rotationIntent or {angles = {x = 0, y = 0, z = 0}}
                        rotationIntent.angles = rotationIntent.angles or {x = 0, y = 0, z = 0}
                        rotationIntent.angles[drag.axisName] =
                            (drag.rotationIntentBase[drag.axisName] or 0) +
                            math.deg(drag.accumulatedAngle)
                        entry.rotationIntent = rotationIntent
                        applyTransform(entry)
                    end
                    drag.moved = true
                    S.modified = true
                end
            end
        end
        updateGizmo()
        return
    end
    local cameraDrag = S.cameraDrag
    if not cameraDrag or tImGui.GetWantCaptureMouse() then return end
    local dx, dy = x - cameraDrag.startX, y - cameraDrag.startY
    if cameraDrag.kind == 'rig_look' and S.cameraRig then
        local pose = S.cameraPerspectivePose or S.cameraRig.preview
        if not pose then return end
        local offset = Camera.subtract(pose.position, pose.focus)
        local distance = math.sqrt(Camera.dot(offset, offset))
        if distance <= 1e-6 then return end
        local azimuth = math.atan(offset.x, offset.z) + dx * 0.008
        local elevation = math.asin(clamp(offset.y / distance, -1, 1))
        elevation = clamp(elevation + dy * 0.008, -1.45, 1.45)
        local cosine = math.cos(elevation)
        local rotatedOffset = {
            x = distance * cosine * math.sin(azimuth),
            y = distance * math.sin(elevation),
            z = distance * cosine * math.cos(azimuth),
        }
        pose.focus = Camera.subtract(pose.position, rotatedOffset)
        pose.up = {x = 0, y = 1, z = 0}
        S.cameraPerspectivePose = pose
        if math.abs(dx) > 1e-6 or math.abs(dy) > 1e-6 then
            S.cameraPerspectiveDirty = true
        end
        applyCameraRigPose(pose)
    elseif cameraDrag.kind == 'rig_pan' and S.cameraRig then
        local pose = S.cameraPerspectivePose or S.cameraRig.preview
        if not pose then return end
        local view = Camera.normalize(Camera.subtract(pose.focus, pose.position),
            {x = 0, y = 0, z = 1})
        local right = Camera.normalize(Camera.cross(view, pose.up), {x = 1, y = 0, z = 0})
        local up = Camera.normalize(Camera.cross(right, view), {x = 0, y = 1, z = 0})
        local offset = Camera.subtract(pose.focus, pose.position)
        local scale = math.sqrt(Camera.dot(offset, offset)) * 0.0015
        local movement = Camera.add(Camera.scale(right, -dx * scale), Camera.scale(up, dy * scale))
        pose.position = Camera.add(pose.position, movement)
        pose.focus = Camera.add(pose.focus, movement)
        S.cameraPerspectivePose = pose
        if math.abs(dx) > 1e-6 or math.abs(dy) > 1e-6 then
            S.cameraPerspectiveDirty = true
        end
        applyCameraRigPose(pose)
    elseif cameraDrag.kind == 'orbit' then
        local orbit = S.cameraOrbit
        orbit.azimuth = orbit.azimuth + dx * 0.008
        orbit.elevation = clamp(orbit.elevation + dy * 0.008, -1.45, 1.45)
    elseif cameraDrag.kind == 'look' then
        local cameraX, cameraY, cameraZ = cameraPosition()
        local orbit = S.cameraOrbit
        orbit.azimuth = orbit.azimuth + dx * 0.008
        orbit.elevation = clamp(orbit.elevation + dy * 0.008, -1.45, 1.45)
        local cosine = math.cos(orbit.elevation)
        orbit.fx = cameraX - orbit.distance * cosine * math.sin(orbit.azimuth)
        orbit.fy = cameraY - orbit.distance * math.sin(orbit.elevation)
        orbit.fz = cameraZ - orbit.distance * cosine * math.cos(orbit.azimuth)
    else
        local right = S.camera:getNormal('R')
        local scale = S.cameraOrbit.distance * 0.0015
        S.cameraOrbit.fx = S.cameraOrbit.fx - right.x * dx * scale
        S.cameraOrbit.fy = S.cameraOrbit.fy + dy * scale
        S.cameraOrbit.fz = S.cameraOrbit.fz - right.z * dx * scale
    end
    cameraDrag.startX, cameraDrag.startY = x, y
    if not S.cameraPerspective then applyCamera() end
end

local function endViewportInteraction(key)
    if key == 0 then S.gizmo.drag = nil end
    if key == 0 or key == 1 then S.cameraDrag = nil end
end

local function createOriginLines()
    local definitions = {
        x = {{-100000, 0, 0, 100000, 0, 0}, {1, 0, 0, 1}},
        y = {{0, -100000, 0, 0, 100000, 0}, {0, 1, 0, 1}},
        z = {{0, 0, -100000, 0, 0, 100000}, {0, 0, 1, 1}},
    }
    for name, definition in pairs(definitions) do
        local object = line:new('3d', 0, 0, 0)
        object:add(definition[1])
        object:setColor(table.unpack(definition[2]))
        object.alwaysOnTop = true
        object.alwaysOnTopPriority = 1
        object.alwaysRender = true
        S.originLines[name] = object
    end
    setOriginsVisible(S.showOrigins)
end

local function createXZPlane()
    local points = {
        -0.5, 0, -0.5,  0.5, 0, -0.5,  0.5, 0,  0.5,
        -0.5, 0, -0.5,  0.5, 0,  0.5, -0.5, 0,  0.5,
         0.5, 0, -0.5, -0.5, 0, -0.5,  0.5, 0,  0.5,
         0.5, 0,  0.5, -0.5, 0, -0.5, -0.5, 0,  0.5,
    }
    local object = shape:new('3d', 0, 0, 0)
    if not object:create(points, nil, 'interaction_animation_xz_plane') then
        object:destroy()
        return
    end
    object:setColor(0.24, 0.30, 0.38, 0.8)
    object.alwaysRender = true
    object.visible = S.showXZPlane
    S.xzPlane = object
end

local function updateXZPlane()
    local object = S.xzPlane
    if not object then return end
    local camera = S.cameraOrbit
    local size = math.max(400, camera.distance * 2.4)
    if not S.xzPlaneSize or math.abs(S.xzPlaneSize - size) > 0.001 then
        object:setScale(size, 1, size)
        S.xzPlaneSize = size
    end
    if S.xzPlaneX ~= camera.fx or S.xzPlaneZ ~= camera.fz then
        object:setPos(camera.fx, 0, camera.fz)
        S.xzPlaneX, S.xzPlaneZ = camera.fx, camera.fz
    end
    object.visible = S.showXZPlane
end

local function clipList(entry)
    local list = {{key = '', label = L('no_animation'), kind = 'none', name = '', duration = 0}}
    if not entry or not entry.bundle then return list end
    for _, clip in ipairs(entry.bundle.static or {}) do
        table.insert(list, {
            key = 'frame:' .. clip.name,
            label = string.format('%s - %s (%.3fs)', L('static'), clip.name, clip.duration or 0),
            kind = 'frame', name = clip.name, duration = clip.duration or 0,
            loop = clip.mode == 2 or clip.mode == 4 or clip.mode == 6,
            first = clip.first, last = clip.last, interval = clip.interval, mode = clip.mode,
        })
    end
    for _, clip in ipairs(entry.bundle.skeletal or {}) do
        table.insert(list, {
            key = 'skeletal:' .. clip.name,
            label = string.format('%s - %s (%.3fs)', L('skeletal'), clip.name, clip.duration or 0),
            kind = 'skeletal', name = clip.name, duration = clip.duration or 0,
            loop = clip.loop == true,
        })
    end
    for _, clip in ipairs(entry.bundle.morph or {}) do
        table.insert(list, {
            key = 'morph:' .. clip.name,
            label = string.format('%s - %s (%.3fs)', L('morph'), clip.name, clip.duration or 0),
            kind = 'morph', name = clip.name, duration = clip.duration or 0,
            loop = clip.loop == true,
        })
    end
    for _, clip in ipairs(entry.bundle.articulated or {}) do
        table.insert(list, {
            key = 'articulated:' .. clip.name,
            label = string.format('%s - %s (%.3fs)', L('articulated'), clip.name, clip.duration or 0),
            kind = 'articulated', name = clip.name, duration = clip.duration or 0,
            loop = clip.loop == true, priority = clip.priority or 0,
        })
    end
    return list
end

local function findClip(entry, key)
    for _, clip in ipairs(clipList(entry)) do
        if clip.key == (key or '') then return clip end
    end
    return clipList(entry)[1]
end

applyTransform = function(entry)
    local object = entry.object or ensurePlaceholderVisual(entry and entry.id, entry)
    if not object then return end
    local base, offset = displayBase(entry), entry.offset
    object:setPos(base.x + offset.x, base.y + offset.y, base.z + offset.z)
    local offsetRotation = entry.offsetRotation or identityRotation()
    if isIdentityRotation(offsetRotation) then
        object:setAngle(math.rad(base.rx), math.rad(base.ry), math.rad(base.rz))
    else
        local baseRotation = eulerRotation(math.rad(base.rx), math.rad(base.ry), math.rad(base.rz))
        local rotation = multiplyRotation(baseRotation, offsetRotation)
        local rx, ry, rz = matrixToEulerDegrees(rotation)
        object:setAngle(math.rad(rx), math.rad(ry), math.rad(rz))
    end
    local scale = entry.offsetScale or {x = 1, y = 1, z = 1}
    local visualScale = isPlaceholder(entry) and (tonumber(entry.previewSize) or 40) or 1
    object:setScale(base.sx * scale.x * visualScale, base.sy * scale.y * visualScale,
        base.sz * scale.z * visualScale)
    object.visible = base.visible ~= false
    refreshBaseReferenceAtZero()
    S.cameraPreviewDirty = true
    S.initialDistanceVisual.dirty = true
end

local function stopSingleClip(entry)
    local active = entry.runtimeSingle
    if not active or not entry.object then
        entry.runtimeSingle = nil
        return
    end
    if active.clip.kind == 'skeletal' then
        entry.object:stopSkeletalAnimation()
        entry.runtimeSkeletalLayer = nil
    elseif active.clip.kind == 'frame' then
        entry.object:setTypeAnim(mbm.PAUSED)
    end
    entry.runtimeSingle = nil
end

local function stopSkeletalLayer(entry)
    if not entry.runtimeSkeletalLayer or not entry.object then
        entry.runtimeSkeletalLayer = nil
        return
    end
    entry.object:stopSkeletalAnimationAbsoluteLayer()
    entry.runtimeSkeletalLayer = nil
end

local function stopMorphClip(entry)
    if not entry.runtimeMorph or not entry.object then
        entry.runtimeMorph = nil
        return
    end
    entry.object:stopMorphAnimation()
    entry.runtimeMorph = nil
end

local function playAsMode(clip, playAs)
    if clip and clip.kind == 'skeletal' and
        (playAs == 'absolute' or playAs == 'additive') then
        return playAs
    end
    return 'base'
end

local function stopClip(entry, clip, playAs)
    if not clip or clip.kind == 'none' or not entry.object then return end
    if clip.kind == 'articulated' then
        entry.object:disableArticulatedAnimation(clip.name)
        entry.runtimeClips[clip.key] = nil
        return
    end
    if clip.kind == 'morph' then
        if entry.runtimeMorph and entry.runtimeMorph.clip.key == clip.key then
            stopMorphClip(entry)
        end
        return
    end
    if clip.kind == 'skeletal' and playAsMode(clip, playAs) ~= 'base' then
        if entry.runtimeSkeletalLayer and entry.runtimeSkeletalLayer.clip.key == clip.key then
            stopSkeletalLayer(entry)
        end
        return
    end
    if entry.runtimeSingle and entry.runtimeSingle.clip.key == clip.key then
        stopSingleClip(entry)
    end
end

local function stopEntry(entry)
    if not entry.object then
        entry.runtimeClips = {}
        entry.runtimeSingle = nil
        entry.runtimeSkeletalLayer = nil
        entry.runtimeMorph = nil
        return
    end
    for _, active in pairs(entry.runtimeClips) do
        entry.object:disableArticulatedAnimation(active.clip.name)
    end
    entry.runtimeClips = {}
    stopSingleClip(entry)
    stopSkeletalLayer(entry)
    stopMorphClip(entry)
end

local function startClip(entry, clip, time, playing, startTime, playAs, layerWeight)
    if not entry.object or not clip or clip.kind == 'none' then return end
    local mode = playAsMode(clip, playAs)
    if clip.kind == 'articulated' then
        assert(entry.object:playArticulatedAnimation(clip.name, clip.priority or 0, 0, 1))
        entry.runtimeClips[clip.key] = {clip = clip, startTime = startTime or S.time}
    elseif clip.kind == 'skeletal' and mode ~= 'base' then
        stopSkeletalLayer(entry)
        local weight = math.max(0, math.min(1, tonumber(layerWeight) or 1))
        if mode == 'absolute' then
            assert(entry.object:playSkeletalAnimationAbsoluteLayer(clip.name, weight))
        else
            assert(entry.object:playSkeletalAnimationAdditiveLayer(clip.name, weight))
        end
        entry.runtimeSkeletalLayer = {
            clip = clip, playAs = mode, startTime = startTime or S.time,
        }
    elseif clip.kind == 'morph' then
        assert(entry.object:playMorphAnimation(clip.name))
        entry.runtimeMorph = {clip = clip, startTime = startTime or S.time}
    else
        if clip.kind == 'frame' then
            stopSingleClip(entry)
            entry.object:setAnim(clip.name)
        else
            if entry.runtimeSingle and entry.runtimeSingle.clip.kind == 'frame' then
                stopSingleClip(entry)
            end
            assert(entry.object:playSkeletalAnimation(clip.name))
        end
        entry.runtimeSingle = {clip = clip, playAs = 'base', startTime = startTime or S.time}
    end
    local targetTime = math.max(0, time or 0)
    if clip.loop and (clip.duration or 0) > 0 then
        -- Looping clips wrap their sampled time so timeline seeks keep showing
        -- each cycle instead of sticking at the final pose.
        targetTime = targetTime % clip.duration
    else
        targetTime = math.min(targetTime, clip.duration or 0)
    end
    if clip.kind == 'frame' then
        local frame = Animation.staticFrame(clip, targetTime)
        entry.object:setIndexFrame(frame)
    elseif clip.kind == 'skeletal' then
        if mode == 'base' then
            assert(entry.object:seekSkeletalAnimation(targetTime))
            if not playing then entry.object:pauseSkeletalAnimation() end
        else
            assert(entry.object:seekSkeletalAnimationAbsoluteLayer(targetTime))
            if playing then
                entry.object:resumeSkeletalAnimationLayer()
            else
                entry.object:pauseSkeletalAnimationLayer()
            end
        end
    elseif clip.kind == 'morph' then
        assert(entry.object:seekMorphAnimation(targetTime))
        if playing then
            entry.object:resumeMorphAnimation()
        else
            entry.object:pauseMorphAnimation()
        end
    else
        assert(entry.object:seekArticulatedAnimation(clip.name, targetTime))
        if playing then
            -- Selecting an event, changing a field, and loading a project all
            -- rebuild the pose through seekAll(..., false). That intentionally
            -- pauses the clip. When playback resumes, make the state explicit
            -- instead of relying only on playArticulatedAnimation() from the
            -- key-change branch above.
            assert(entry.object:resumeArticulatedAnimation(clip.name))
        else
            entry.object:pauseArticulatedAnimation(clip.name)
        end
    end
end

local function seekClip(entry, clip, time, playing, playAs)
    if not entry.object or not clip or clip.kind == 'none' then return end
    local mode = playAsMode(clip, playAs)
    local active = clip.kind == 'articulated' and entry.runtimeClips[clip.key] or
        clip.kind == 'skeletal' and mode ~= 'base' and entry.runtimeSkeletalLayer or
        clip.kind == 'morph' and entry.runtimeMorph or entry.runtimeSingle
    if not active or active.clip.key ~= clip.key then return end
    local targetTime = math.max(0, time or 0)
    if clip.loop and (clip.duration or 0) > 0 then
        targetTime = targetTime % clip.duration
    else
        targetTime = math.min(targetTime, clip.duration or 0)
    end
    if clip.kind == 'frame' then
        local frame = Animation.staticFrame(clip, targetTime)
        entry.object:setIndexFrame(frame)
    elseif clip.kind == 'skeletal' then
        if mode == 'base' then
            assert(entry.object:seekSkeletalAnimation(targetTime))
            if playing then
                entry.object:resumeSkeletalAnimation()
            else
                entry.object:pauseSkeletalAnimation()
            end
        else
            assert(entry.object:seekSkeletalAnimationAbsoluteLayer(targetTime))
            if playing then
                entry.object:resumeSkeletalAnimationLayer()
            else
                entry.object:pauseSkeletalAnimationLayer()
            end
        end
    elseif clip.kind == 'morph' then
        assert(entry.object:seekMorphAnimation(targetTime))
        if playing then
            entry.object:resumeMorphAnimation()
        else
            entry.object:pauseMorphAnimation()
        end
    elseif playing then
        assert(entry.object:resumeArticulatedAnimation(clip.name))
    else
        entry.object:pauseArticulatedAnimation(clip.name)
    end
end

local function clipPlayAs(event, clip)
    if not event or not clip or clip.kind ~= 'skeletal' then return 'base' end
    local mode = event.playAs
    if mode == 'absolute' or mode == 'additive' then return mode end
    return 'base'
end

projectDuration = function()
    return math.max(0.01, S.timelineDuration or 0)
end

local function maximumEventTime()
    local maximum = 0
    for _, event in ipairs(S.events) do
        local eventEnd = tonumber(event.time) or 0
        if event.action == 'camera' and event.operation == 'effect' then
            eventEnd = eventEnd + (tonumber(event.duration) or 0)
        end
        maximum = math.max(maximum, eventEnd)
    end
    return maximum
end

local function transitionBounds(event, maximumTime)
    -- Transform transitions belong to the project timeline. A clip may have
    -- ended already, or may continue beyond it, without limiting this event.
    return 0, maximumTime or projectDuration()
end

clamp = function(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

transitionRange = function(event, maximumTime)
    local lower, upper = transitionBounds(event, maximumTime)
    local finish = tonumber(event.transitionEnd)
    if finish == nil then finish = tonumber(event.time) or 0 end
    local start = tonumber(event.transitionStart)
    if start == nil then
        start = finish - math.max(tonumber(event.duration) or 0.2, 0.0001)
    end
    start = clamp(start, lower, upper)
    finish = clamp(finish, start, upper)
    return start, finish
end

local function normalizeTransition(event, maximumTime)
    if not Bezier.isTimed(event) then return end
    local start, finish = transitionRange(event, maximumTime)
    event.transitionStart = start
    event.transitionEnd = finish
    event.time = finish
    event.duration = nil
    Bezier.ensure(event)
end

local function conditionalTimelineName(event, condition, suffix)
    local base = tostring(condition or '')
    if base == '' then base = tostring(event.id or 'branch') end
    if base == '' then base = 'branch' end
    return base .. suffix
end

local function conditionalBranchAutoState(event)
    local state = S.conditionalBranchAuto[event]
    if state then return state end
    local conditionTrue = conditionalTimelineName(event, event.condition, '_true')
    local conditionFalse = conditionalTimelineName(event, event.condition, '_false')
    local idTrue = conditionalTimelineName(event, '', '_true')
    local idFalse = conditionalTimelineName(event, '', '_false')
    state = {
        trueBranch = event.onTrue == nil or event.onTrue == '' or
            event.onTrue == conditionTrue or event.onTrue == idTrue,
        falseBranch = event.onFalse == nil or event.onFalse == '' or
            event.onFalse == conditionFalse or event.onFalse == idFalse,
    }
    S.conditionalBranchAuto[event] = state
    return state
end

local function normalizeEventDefaults(event)
    if type(event) ~= 'table' then return end
    if event.timeline == nil or event.timeline == '' then event.timeline = 'main' end
    if event.action == 'initial_distance' then
        event.timeline = 'main'
        event.time = 0
        event.actorA = type(event.actorA) == 'string' and event.actorA or ''
        event.actorB = type(event.actorB) == 'string' and event.actorB or ''
        event.minDistance = tonumber(event.minDistance) or 0
        event.maxDistance = tonumber(event.maxDistance) or 100
        return
    end
    if event.action == 'camera' then
        if event.operation == nil then event.operation = 'transform' end
        if event.transition == nil then event.transition = 'instant' end
        if event.operation == 'transform' then
            if event.offsetSpace == nil then event.offsetSpace = 'actor' end
            if event.positionOffset == nil then event.positionOffset = {x = 0, y = 0, z = 0} end
            if event.focusOffset == nil then event.focusOffset = {x = 0, y = 0, z = 0} end
        elseif event.operation == 'restore' and event.snapshot == nil then
            event.snapshot = 'initial'
        elseif event.operation == 'effect' then
            if event.effect == nil then event.effect = 'shake' end
            if type(event.restoreOnFinish) ~= 'boolean' then event.restoreOnFinish = true end
            if event.duration == nil then
                event.duration = math.min(0.5, math.max(0.01,
                    projectDuration() - (tonumber(event.time) or 0)))
            end
            if event.amplitude == nil then event.amplitude = 10 end
            if event.frequency == nil then event.frequency = 8 end
            if event.axis == nil then event.axis = 'up' end
        end
        return
    end
    if event.action == 'conditional' then
        if event.condition == nil then event.condition = '' end
        if event.onTrue == nil then event.onTrue = '' end
        if event.onFalse == nil then event.onFalse = '' end
        return
    end
    if event.action ~= 'transform' then return end
    if event.x == nil then event.x = 0 end
    if event.y == nil then event.y = 0 end
    if event.z == nil then event.z = 0 end
    if event.rx == nil then event.rx = 0 end
    if event.ry == nil then event.ry = 0 end
    if event.rz == nil then event.rz = 0 end
    if event.sx == nil then event.sx = 1 end
    if event.sy == nil then event.sy = 1 end
    if event.sz == nil then event.sz = 1 end
    if event.transition == nil then event.transition = 'instant' end
    Bezier.ensure(event)
end

transformProgress = function(event, time)
    if event.transition == 'instant' then return 1 end
    local transitionStart, transitionEnd = transitionRange(event, projectDuration())
    if time < transitionStart then return 0 end
    if transitionEnd <= transitionStart then return time >= transitionEnd and 1 or 0 end
    local progress = clamp((time - transitionStart) / (transitionEnd - transitionStart), 0, 1)
    if event.transition == 'bezier' then return progress end
    return progress * progress * (3 - 2 * progress)
end

function Bezier.translationAtTime(event, time)
    local progress = transformProgress(event, time)
    if progress <= 0 then return {x = 0, y = 0, z = 0} end
    if event.transition == 'bezier' then return Bezier.position(event, progress) end
    return {
        x = (event.x or 0) * progress,
        y = (event.y or 0) * progress,
        z = (event.z or 0) * progress,
    }
end

function Bezier.otherTranslation(target, time, excluded)
    local result = {x = 0, y = 0, z = 0}
    for _, event in ipairs(S.events) do
        if event ~= excluded and event.action == 'transform' and event.target == target and
            eventIsActive(event) then
            local translation = Bezier.translationAtTime(event, time)
            result.x = result.x + translation.x
            result.y = result.y + translation.y
            result.z = result.z + translation.z
        end
    end
    return result
end

local function applyEvent(event, progress)
    if event.action == 'conditional' or not eventIsActive(event) then return end
    local entry = actor(event.target)
    if not entry then return end
    if event.action == 'transform' then
        progress = progress == nil and 1 or progress
        if progress <= 0 then return end
        local axes = interactionAxes()
        local translation = event.transition == 'bezier'
            and Bezier.position(event, progress)
            or {x = (event.x or 0) * progress, y = (event.y or 0) * progress,
                z = (event.z or 0) * progress}
        local x, y, z = translation.x, translation.y, translation.z
        entry.offset.x = entry.offset.x + axes.x.x * x + axes.y.x * y + axes.z.x * z
        entry.offset.y = entry.offset.y + axes.x.y * x + axes.y.y * y + axes.z.y * z
        entry.offset.z = entry.offset.z + axes.x.z * x + axes.y.z * y + axes.z.z * z
        local deltaRotation = anchorEulerRotation(
            (event.rx or 0) * progress,
            (event.ry or 0) * progress,
            (event.rz or 0) * progress)
        entry.offsetRotation = multiplyRotation(entry.offsetRotation or identityRotation(), deltaRotation)
        local scaleX = 1 + ((event.sx or 1) - 1) * progress
        local scaleY = 1 + ((event.sy or 1) - 1) * progress
        local scaleZ = 1 + ((event.sz or 1) - 1) * progress
        local scale = entry.offsetScale or {x = 1, y = 1, z = 1}
        scale.x, scale.y, scale.z = scale.x * scaleX, scale.y * scaleY, scale.z * scaleZ
        entry.offsetScale = scale
        applyTransform(entry)
    elseif event.action == 'play' then
        local clip = findClip(entry, event.clipKey)
        if clip.kind ~= 'none' then
            if clip.kind == 'skeletal' and event.weightProfile then
                local profileOk = applyActorWeightProfile(entry, event.weightProfile, false)
                if not profileOk then
                    setStatus(L('weight_profile_apply_failed'), true)
                    return
                end
            end
            local mode = clipPlayAs(event, clip)
            startClip(entry, clip, math.max(0, S.time - (event.time or 0)), S.playing,
                event.time or 0, mode, event.layerWeight)
        end
    elseif event.action == 'stop' then
        local clip = findClip(entry, event.clipKey)
        if clip.kind ~= 'none' then stopClip(entry, clip, clipPlayAs(event, clip)) end
    elseif event.action == 'stop_all' then
        stopEntry(entry)
    elseif event.action == 'visibility' then
        local object = actorVisual(entry)
        if object then object.visible = event.visible ~= false end
    end
end

local function resetOffsets()
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        entry.offset = {x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0}
        entry.offsetRotation = identityRotation()
        entry.offsetScale = {x = 1, y = 1, z = 1}
        applyTransform(entry)
    end
end

seekAll = function(time, keepPlaying)
    S.time = math.max(0, math.min(time or 0, projectDuration()))
    refreshActiveTimelinePath(S.time)
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        if entry then
            entry.previewBase = nil
            entry.rotationIntent = nil
        end
    end
    resetOffsets()
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        stopEntry(entry)
        local object = actorVisual(entry)
        if object then object.visible = displayBase(entry).visible ~= false end
        local clip = findClip(entry, entry.clipKey)
        if clip.kind ~= 'none' then
            applyActorWeightProfile(entry, entry.weightProfile)
            startClip(entry, clip, S.time, keepPlaying == true, 0)
        end
        applyTransform(entry)
    end
    for _, event in ipairs(S.events) do
        if eventIsActive(event) and event.action == 'transform' then
            applyEvent(event, transformProgress(event, S.time))
        elseif eventIsActive(event) and event.action ~= 'conditional' and
            (event.time or 0) <= S.time then
            applyEvent(event)
        end
    end
    S.lastAppliedTime = S.time
    S.cameraPreviewDirty = true
    S.initialDistanceVisual.dirty = true
    updateCameraRigPreview()
end

local function sortEvents()
    local selected = S.events[S.selectedEvent]
    Branches.sortEvents(S.events)
    local selectedIndex = 0
    for index, event in ipairs(S.events) do
        if event == selected then selectedIndex = index end
    end
    S.selectedEvent = selectedIndex > 0 and selectedIndex or math.min(S.selectedEvent, #S.events)
end

local function setTransitionEndpoint(event, endpoint)
    local minimum, maximum = transitionBounds(event, projectDuration())
    local start, finish = transitionRange(event, projectDuration())
    local current = clamp(S.time, minimum, maximum)
    if endpoint == 'start' then
        start = current
        if finish < start then finish = start end
    else
        finish = current
        if finish < start then start = finish end
    end
    event.transitionStart = start
    event.transitionEnd = finish
    event.time = finish
    event.duration = nil
    sortEvents()
    S.modified = true
    seekAll(S.time, false)
end

local function setEventTimeToTimeline(event)
    local eventTime = clamp(S.time, 0, projectDuration())
    if event.action ~= 'finish' then
        for _, candidate in ipairs(S.events) do
            if candidate ~= event and candidate.action == 'finish' and
                (candidate.timeline or 'main') == (event.timeline or 'main') and
                eventTime >= (tonumber(candidate.time) or 0) - 1e-6 then
                setStatus(L('validation_event_after_finish'), true)
                return
            end
        end
    end
    event.time = eventTime
    sortEvents()
    S.modified = true
    local finishValid, finishKey = Branches.validateFinishEvents(S.events)
    if not finishValid then setStatus(L(finishKey), true) end
    seekAll(S.time, false)
end

local function setTimelineDuration(value)
    local requested = tonumber(value) or S.timelineDuration
    local minimum = math.max(0.01, maximumEventTime())
    S.timelineDuration = math.max(minimum, requested)
    S.timelineDurationExplicit = true
end

local function loadActor(id, path)
    if not path or path == '' then return false end
    local entry = actor(id)
    if not entry or isPlaceholder(entry) then return false end
    local ok, bundle = dpCall(function()
        mbm.addPath(directoryOf(path))
        return Animation.load(path, 'auto')
    end)
    if not ok or not bundle then return false end
    for _, preview in ipairs(S.previewAttachments) do
        if preview.sourceActor == id then
            S.attachmentPreviewModule.clear(S.previewAttachmentRuntimes[preview])
            S.previewAttachmentRuntimes[preview] = nil
        end
    end
    if entry.object then entry.object:destroy() end
    entry.bundle = bundle
    entry.object = bundle.object
    entry.id = id
    entry.path = path
    entry.runtimeClips = {}
    entry.runtimeSingle = nil
    entry.runtimeSkeletalLayer = nil
    entry.runtimeMorph = nil
    entry.clipKey = entry.clipKey or ''
    entry.base.visible = entry.base.visible ~= false
    entry.object.alwaysRender = true
    entry.object.visible = entry.base.visible
    local profileOk, profileName = applyActorWeightProfile(entry, entry.weightProfile)
    if not profileOk then
        setStatus(L('weight_profile_apply_failed'), true)
        entry.weightProfile = 'default'
    else
        entry.weightProfile = profileName or 'default'
    end
    applyTransform(entry)
    setStatus(string.format(L('loaded'), actorName(id, entry), path))
    S.rebuildAttachmentPreviews(id)
    S.baseReference = nil
    S.modified = true
    return true
end

local function openActorFile(id)
    local entry = actor(id)
    local path = mbm.openFile(entry.path or '', 'msh')
    if path then loadActor(id, path); seekAll(S.time, false) end
end

local function resetPlayback()
    S.playing = false
    seekAll(0, false)
end

local function isAtOrPastActiveFinish(time)
    refreshActiveTimelinePath(time)
    for _, event in ipairs(S.events) do
        if event.action == 'finish' and eventIsActive(event) and
            (tonumber(event.time) or 0) <= time + 1e-6 then
            return true
        end
    end
    return false
end

local function playPlayback()
    S.playing = true
    if S.time >= projectDuration() - 0.0001 or isAtOrPastActiveFinish(S.time) then
        seekAll(0, true)
    else
        seekAll(S.time, true)
    end
end

local function pausePlayback()
    S.playing = false
    seekAll(S.time, false)
end

local function serializeProject()
    local events = cloneTable(S.events)
    local maximumTime = projectDuration()
    for _, event in ipairs(events) do normalizeTransition(event, maximumTime) end
    local project = {
        version = 23,
        lastExportPath = S.lastExportPath,
        language = tLang.getLanguage(),
        cameraRig = serializedCameraRig(),
        baseReference = cloneTable(S.baseReference),
        previewAttachments = cloneTable(S.previewAttachments),
        actors = {},
        actorOrder = cloneTable(S.actorOrder),
        anchorActor = S.anchorActor,
        duration = projectDuration(),
        continueClipsAfterTimeline = S.continueClipsAfterTimeline,
        time = S.time,
        events = events,
    }
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        project.actors[id] = {
            kind = entry.kind or 'mesh',
            path = entry.path,
            base = cloneTable(entry.base),
            clipKey = entry.clipKey,
            animationAliases = cloneTable(entry.animationAliases or {}),
            weightProfile = entry.weightProfile or 'default',
            previewSize = entry.previewSize,
            selectable = entry.selectable ~= false,
        }
    end
    return project
end

local function clearActorSlots()
    for _, preview in ipairs(S.previewAttachments) do
        S.attachmentPreviewModule.clear(S.previewAttachmentRuntimes[preview])
    end
    S.previewAttachments = {}
    S.previewAttachmentRuntimes = {}
    S.previewAttachmentApi = nil
    for _, id in ipairs(actorSlots) do
        local entry = S.actors[id]
        if entry.object then entry.object:destroy() end
        destroyActorPreview(entry)
    end
    actorSlots = {}
    S.actors = {}
    S.actorOrder = {}
    S.cameraActorChoices.dirty = true
    S.anchorActor = nil
    S.selectedActor = nil
    S.selectedCamera = false
    S.cameraRig = nil
    S.cameraPerspectivePose = nil
    S.cameraPerspectiveDirty = false
    S.cameraMove.forward, S.cameraMove.right = 0, 0
    if S.cameraPerspective then
        S.cameraPerspective = false
        if S.camera then applyCamera() end
    end
    S.cameraPreviewDirty = true
    S.baseReference = nil
    S.lastExportPath = ''
    S.cameraSnapshotChoices.dirty = true
    S.timelineDuration = 1
    S.timelineDurationExplicit = false
    S.continueClipsAfterTimeline = false
    S.conditions = {}
    S.conditionalBranchAuto = {}
    S.previewSelection = {open = false, timeline = 'main', path = {'main'}, conditions = {}, layout = {}}
    S.activeTimelinePath = {'main'}
    S.activeTimelineSet = {main = true}
    S.selectedEventTimeline = '*'
    S.eventDiagnostic = nil
    S.eventDiagnosticPending = false
    S.eventDiagnosticWarning = false
    S.eventDiagnosticRepair = nil
end

S.rebuildAttachmentPreviews = function(sourceActorId)
    S.attachmentPreviewRestoreError = nil
    local hasReadyPreview = false
    for _, preview in ipairs(S.previewAttachments) do
        if (sourceActorId == nil or preview.sourceActor == sourceActorId) and
                S.attachmentPreviewModule.isComplete(preview) then
            local sourceEntry = actor(preview.sourceActor)
            if not sourceEntry or sourceEntry.kind ~= 'mesh' or not sourceEntry.object then
                S.attachmentPreviewRestoreError = string.format(
                    L('attachment_actor_requires_mesh'),
                    sourceEntry and actorName(preview.sourceActor, sourceEntry) or tostring(preview.sourceActor))
                setStatus(S.attachmentPreviewRestoreError, true)
                return false
            end
            hasReadyPreview = true
        end
    end
    if not hasReadyPreview then return true end

    if not S.previewAttachmentApi then
        local apiLoaded, attachmentApi = dpCall(function() return require 'attachments' end)
        if not apiLoaded then
            S.attachmentPreviewRestoreError = L('attachment_plugin_missing')
            setStatus(S.attachmentPreviewRestoreError, true)
            return false
        end
        S.previewAttachmentApi = attachmentApi
    end

    local allAttached = true
    for _, preview in ipairs(S.previewAttachments) do
        local sourceEntry = actor(preview.sourceActor)
        if (sourceActorId == nil or preview.sourceActor == sourceActorId) and
                sourceEntry and sourceEntry.object and S.attachmentPreviewModule.isComplete(preview) then
            local runtime = S.previewAttachmentRuntimes[preview]
            if not runtime then
                runtime = {objects = {}, relations = {}}
                S.previewAttachmentRuntimes[preview] = runtime
            end
            local callOk, attached, attachError = dpCall(function()
                return S.attachmentPreviewModule.rebuild(preview, sourceEntry.object,
                    S.previewAttachmentApi, runtime, dpCall)
            end)
            if not callOk or not attached then
                allAttached = false
                S.attachmentPreviewRestoreError = tostring(attachError or L('attachment_preview_failed'))
                setStatus(S.attachmentPreviewRestoreError, true)
            end
        end
    end
    return allAttached
end

local function applyProject(project)
    if type(project) ~= 'table' then error(L('invalid_project')) end
    local projectVersion = tonumber(project.version)
    if projectVersion ~= 16 and projectVersion ~= 17 and projectVersion ~= 18 and
            projectVersion ~= 19 and projectVersion ~= 20 and projectVersion ~= 21 and
            projectVersion ~= 22 and projectVersion ~= 23 then
        error(L('invalid_project_version'))
    end
    if project.cameraRig ~= nil and type(project.cameraRig) ~= 'table' then
        error(L('invalid_project'))
    end
    if tonumber(project.duration) == nil or tonumber(project.duration) <= 0 then
        error(L('validation_duration'))
    end
    if project.language == 'en' or project.language == 'pt_br' then
        tLang.setLanguage(project.language)
        refreshWindowTitles()
    end
    S.playing = false
    clearActorSlots()
    S.cameraRig = projectVersion >= 17 and project.cameraRig and
        normalizeCameraRig(project.cameraRig) or nil
    local savedActors = project.actors or {}
    local savedOrder = project.actorOrder or {}
    local loaded = {}
    local function loadSavedActor(id, saved)
        if type(id) ~= 'string' or type(saved) ~= 'table' or loaded[id] then return end
        local index = tonumber(id:match('^actor(%d+)$')) or (#actorSlots + 1)
        table.insert(actorSlots, id)
        local entry = newActorState(index == 1 and 180 or 0)
        entry.id = id
        entry.active = true
        entry.kind = saved.kind == 'placeholder' and 'placeholder' or 'mesh'
        entry.previewSize = math.max(3, tonumber(saved.previewSize) or entry.previewSize)
        entry.base = cloneTable(saved.base or entry.base)
        entry.base.visible = entry.base.visible ~= false
        entry.selectable = saved.selectable ~= false
        entry.clipKey = saved.clipKey or ''
        entry.animationAliases = {}
        if type(saved.animationAliases) == 'table' then
            for clipKey, alias in pairs(saved.animationAliases) do
                if type(clipKey) == 'string' and clipKey ~= '' and
                        type(alias) == 'string' and alias ~= '' then
                    entry.animationAliases[clipKey] = alias
                end
            end
        end
        entry.weightProfile = saved.weightProfile or 'default'
        S.actors[id] = entry
        if entry.kind == 'mesh' and saved.path and saved.path ~= '' then loadActor(id, saved.path) end
        if entry.kind == 'placeholder' then ensurePlaceholderVisual(id, entry) end
        loaded[id] = true
    end
    for _, id in ipairs(savedOrder) do
        loadSavedActor(id, savedActors[id])
    end
    local remaining = {}
    for id, saved in pairs(savedActors) do
        if not loaded[id] then table.insert(remaining, {id = id, saved = saved}) end
    end
    table.sort(remaining, function(left, right)
        local leftNumber = tonumber(tostring(left.id):match('^actor(%d+)$')) or math.huge
        local rightNumber = tonumber(tostring(right.id):match('^actor(%d+)$')) or math.huge
        return leftNumber < rightNumber
    end)
    for _, item in ipairs(remaining) do
        loadSavedActor(item.id, item.saved)
    end
    rebuildActorOrder()
    if type(project.previewAttachments) == 'table' then
        for _, savedPreview in ipairs(project.previewAttachments) do
            if type(savedPreview) == 'table' and actor(savedPreview.sourceActor) and
                    S.attachmentPreviewModule.validateDefinition(savedPreview.definition) then
                S.previewAttachments[#S.previewAttachments + 1] = {
                    sourceActor = savedPreview.sourceActor,
                    modulePath = type(savedPreview.modulePath) == 'string' and savedPreview.modulePath or '',
                    definition = cloneTable(savedPreview.definition),
                    targetMeshes = type(savedPreview.targetMeshes) == 'table'
                        and cloneTable(savedPreview.targetMeshes) or {},
                }
            end
        end
    end
    S.timelineDurationExplicit = true
    S.timelineDuration = math.max(0.01, tonumber(project.duration) or 0)
    S.baseReference = cloneTable(project.baseReference) or buildBaseReference()
    local anchorActor = project.anchorActor
    S.anchorActor = actor(anchorActor) and anchorActor or S.actorOrder[1]
    S.events = cloneTable(project.events or {})
    S.conditions = {}
    S.conditionalBranchAuto = {}
    S.previewSelection = {open = false, timeline = 'main', path = {'main'}, conditions = {}, layout = {}}
    S.selectedEventTimeline = '*'
    for _, event in ipairs(S.events) do
        normalizeEventDefaults(event)
        if event.action == 'play' or event.action == 'stop' then
            if event.playAs == nil then event.playAs = 'base' end
            if event.layerWeight == nil then event.layerWeight = 1 end
        end
        if event.action ~= 'notify' and event.action ~= 'finish' and
            event.action ~= 'conditional' and event.action ~= 'initial_distance' and
            not actor(event.target) then
            event.target = S.actorOrder[1]
        end
        if type(event.id) ~= 'string' then event.id = '' end
    end
    S.gizmo.axesWorld = nil
    S.timelineDuration = projectDuration()
    S.continueClipsAfterTimeline = project.continueClipsAfterTimeline == true
    local maximumTime = projectDuration()
    for _, event in ipairs(S.events) do normalizeTransition(event, maximumTime) end
    sortEvents()
    S.time = tonumber(project.time) or 0
    S.lastExportPath = type(project.lastExportPath) == 'string' and project.lastExportPath or ''
    seekAll(S.time, false)
    S.rebuildAttachmentPreviews()
    S.modified = false
end

local function eventIdExists(identifier, except)
    for index, event in ipairs(S.events) do
        if index ~= except and event.id == identifier then return true end
    end
    return false
end

local function nextEventId()
    local index = #S.events + 1
    local identifier = 'event_' .. index
    while eventIdExists(identifier) do
        index = index + 1
        identifier = 'event_' .. index
    end
    return identifier
end

local function validateEventIds()
    local seen = {}
    for _, event in ipairs(S.events) do
        local identifier = event.id or ''
        if identifier ~= '' then
            if seen[identifier] then
                setStatus(string.format(L('event_id_duplicate'), identifier), true)
                return false
            end
            seen[identifier] = true
        end
    end
    return true
end

local function validateProject(forExport)
    local function fail(key, ...)
        setStatus(string.format(L(key), ...), true)
        return false
    end

    local function finite(value)
        return type(value) == 'number' and value == value and math.abs(value) < math.huge
    end

    local function checkNumber(value, key, label)
        if not finite(value) then return fail(key, label) end
        return true
    end

    for _, event in ipairs(S.events) do normalizeEventDefaults(event) end
    if not validateEventIds() then return false end
    local duration = S.timelineDuration
    if not finite(duration) or duration <= 0 then
        return fail('validation_duration')
    end
    local branchesValid, branchError = Branches.validate(S.events, duration)
    if not branchesValid then
        S.eventDiagnosticPending = true
        return fail(branchError or 'validation_branch_graph')
    end
    local initialDistanceIndex
    for index, event in ipairs(S.events) do
        if event.action == 'initial_distance' then
            if initialDistanceIndex then return fail('validation_initial_distance_unique') end
            initialDistanceIndex = index
        end
    end

    local seenActors = {}
    local actorCount = 0
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        if type(id) ~= 'string' or seenActors[id] or not entry then
            return fail('validation_actor_order', tostring(id))
        end
        seenActors[id] = true
        actorCount = actorCount + 1
        if forExport and not isPlaceholder(entry) and (not entry.path or entry.path == '') then
            return fail('validation_actor_mesh', actorName(id, entry))
        end
        for _, field in ipairs({'x', 'y', 'z', 'rx', 'ry', 'rz', 'sx', 'sy', 'sz'}) do
            if not checkNumber(entry.base[field], 'validation_actor_transform',
                actorName(id, entry) .. '.' .. field) then return false end
        end
        if isPlaceholder(entry) and entry.clipKey ~= '' then
            return fail('validation_placeholder_clip', actorName(id, entry))
        end
        if forExport and not isPlaceholder(entry) and entry.clipKey ~= '' and
            findClip(entry, entry.clipKey).kind == 'none' then
            return fail('validation_actor_clip', actorName(id, entry), entry.clipKey)
        end
    end
    for id, entry in pairs(S.actors) do
        if entry.active and not seenActors[id] then
            return fail('validation_actor_order', tostring(id))
        end
    end
    if forExport and actorCount == 0 then return fail('validation_no_actors') end

    if S.cameraRig then
        local base = S.cameraRig.base
        for _, pointName in ipairs({'position', 'focus', 'up'}) do
            local point = base[pointName]
            for _, axis in ipairs({'x', 'y', 'z'}) do
                if not checkNumber(point and point[axis], 'validation_camera_number',
                    pointName .. '.' .. axis) then return false end
            end
        end
        if not checkNumber(base.fieldOfView, 'validation_camera_number', 'fieldOfView') or
            base.fieldOfView <= 0 or base.fieldOfView >= 179 then
            return fail('validation_camera_number', 'fieldOfView')
        end
    end

    if actorCount > 0 then
        if not actor(S.anchorActor) then return fail('validation_anchor') end
    end

    local cameraSnapshots = {}
    for index, event in ipairs(S.events) do
        if event.action == 'camera' and event.operation == 'capture' then
            local label = event.id and event.id ~= '' and event.id or tostring(index)
            if not S.cameraRig then return fail('validation_camera_rig', label) end
            if type(event.snapshot) ~= 'string' or event.snapshot == '' or event.snapshot == 'initial' then
                return fail('validation_camera_snapshot', label)
            end
            if cameraSnapshots[event.snapshot] then
                return fail('validation_camera_snapshot', label)
            end
            cameraSnapshots[event.snapshot] = event
        end
    end

    local function cameraSnapshotReachable(capture, restore)
        local path = Branches.pathTo(S.events, restore.timeline or 'main')
        if not path then return false end
        local captureTimeline = capture.timeline or 'main'
        local capturePathIndex
        for index, timeline in ipairs(path) do
            if timeline == captureTimeline then capturePathIndex = index; break end
        end
        if not capturePathIndex then return false end
        if capturePathIndex == #path then
            return (capture.time or 0) < Camera.eventStartTime(restore)
        end
        local nextTimeline = path[capturePathIndex + 1]
        for _, candidate in ipairs(S.events) do
            if candidate.action == 'conditional' and
                (candidate.timeline or 'main') == captureTimeline and
                (candidate.onTrue == nextTimeline or candidate.onFalse == nextTimeline) then
                return (capture.time or 0) < (candidate.time or 0)
            end
        end
        return false
    end

    for index, event in ipairs(S.events) do
        local label = event.id and event.id ~= '' and event.id or tostring(index)
        if type(event.action) ~= 'string' or
            (event.action ~= 'transform' and event.action ~= 'play' and
                event.action ~= 'stop' and event.action ~= 'stop_all' and
                event.action ~= 'notify' and event.action ~= 'finish' and
                event.action ~= 'visibility' and
                event.action ~= 'camera' and
                event.action ~= 'conditional' and event.action ~= 'initial_distance') then
            return fail('validation_event_action', label)
        end
        local time = tonumber(event.time)
        if not checkNumber(time, 'validation_event_time', label) or time < 0 or time > duration then
            return fail('validation_event_time', label)
        end
        if event.action == 'initial_distance' then
            if (event.timeline or 'main') ~= 'main' or math.abs(time) > 1e-6 then
                return fail('validation_initial_distance_start', label)
            end
            if not actor(event.actorA) or not actor(event.actorB) or event.actorA == event.actorB then
                return fail('validation_initial_distance_actor', label)
            end
            local minimum = tonumber(event.minDistance)
            local maximum = tonumber(event.maxDistance)
            if not checkNumber(minimum, 'validation_initial_distance_range', label) or
                not checkNumber(maximum, 'validation_initial_distance_range', label) or
                minimum < 0 or maximum < minimum then
                return fail('validation_initial_distance_range', label)
            end
        end
        if event.action ~= 'notify' and event.action ~= 'finish' and event.action ~= 'conditional' and
            event.action ~= 'initial_distance' and
            event.action ~= 'camera' and not actor(event.target) then
            return fail('validation_event_target', label)
        end
        if event.action == 'play' or event.action == 'stop' then
            if isPlaceholder(actor(event.target)) then
                return fail(event.action == 'play' and 'validation_placeholder_play' or
                    'validation_placeholder_stop', label)
            end
            if type(event.clipKey) ~= 'string' or event.clipKey == '' then
                return fail('validation_event_clip', label)
            end
            if forExport and findClip(actor(event.target), event.clipKey).kind == 'none' then
                return fail('validation_event_clip', label)
            end
            local playAs = event.playAs or 'base'
            if playAs ~= 'base' and playAs ~= 'absolute' and playAs ~= 'additive' then
                return fail('validation_event_play_as', label)
            end
            if forExport and findClip(actor(event.target), event.clipKey).kind ~= 'skeletal' and
                playAs ~= 'base' then
                return fail('validation_event_play_as', label)
            end
            if event.action == 'play' and playAs ~= 'base' then
                local layerWeight = tonumber(event.layerWeight)
                if not checkNumber(layerWeight, 'validation_event_layer_weight', label) or
                    layerWeight < 0 or layerWeight > 1 then
                    return fail('validation_event_layer_weight', label)
                end
            end
        elseif event.action == 'visibility' then
            if event.visible ~= nil and type(event.visible) ~= 'boolean' then
                return fail('validation_event_visible', label)
            end
        elseif event.action == 'transform' then
            for _, field in ipairs({'x', 'y', 'z', 'rx', 'ry', 'rz', 'sx', 'sy', 'sz'}) do
                if not checkNumber(event[field], 'validation_event_number', label .. '.' .. field) then
                    return false
                end
            end
            if event.transition ~= 'instant' and event.transition ~= 'smooth' and
                event.transition ~= 'bezier' then
                return fail('validation_event_transition', label)
            end
            if Bezier.isTimed(event) then
                local start = tonumber(event.transitionStart)
                local finish = tonumber(event.transitionEnd or event.time)
                if not finite(start) or not finite(finish) or start < 0 or finish < start or finish > duration then
                    return fail('validation_event_range', label)
                end
                local lower, upper = transitionBounds(event, duration)
                if start < lower - 1e-6 or finish > upper + 1e-6 then
                    return fail('validation_event_range', label)
                end
                if event.transition == 'bezier' then
                    Bezier.ensure(event)
                    for _, pointName in ipairs({'p1', 'p2'}) do
                        local point = event.bezier[pointName]
                        for _, axis in ipairs({'x', 'y', 'z'}) do
                            if not checkNumber(point[axis], 'validation_event_bezier',
                                label .. '.bezier.' .. pointName .. '.' .. axis) then
                                return false
                            end
                        end
                    end
                end
            end
        elseif event.action == 'camera' then
            if not S.cameraRig then return fail('validation_camera_rig', label) end
            if event.operation == 'capture' then
                if type(event.snapshot) ~= 'string' or event.snapshot == '' or
                    event.snapshot == 'initial' then
                    return fail('validation_camera_snapshot', label)
                end
            elseif event.operation == 'transform' then
                if not actor(event.positionActor) or not actor(event.lookAtActor) then
                    return fail('validation_camera_actor', label)
                end
                if event.offsetSpace ~= 'actor' and event.offsetSpace ~= 'anchor' and
                    event.offsetSpace ~= 'world' then
                    return fail('validation_camera_operation', label)
                end
                if event.transition ~= 'instant' and event.transition ~= 'smooth' then
                    return fail('validation_camera_transition', label)
                end
                if Camera.isTimed(event) then
                    local start = tonumber(event.transitionStart)
                    local finish = tonumber(event.transitionEnd or event.time)
                    if not finite(start) or not finite(finish) or start < 0 or
                        finish < start or finish > duration or math.abs(time - finish) > 1e-6 then
                        return fail('validation_camera_transition', label)
                    end
                end
                for _, pointName in ipairs({'positionOffset', 'focusOffset'}) do
                    local point = event[pointName] or {x = 0, y = 0, z = 0}
                    for _, axis in ipairs({'x', 'y', 'z'}) do
                        if not checkNumber(point[axis], 'validation_camera_number',
                            label .. '.' .. pointName .. '.' .. axis) then return false end
                    end
                end
                if event.hasFieldOfView ~= false and event.fieldOfView ~= nil and
                    (not checkNumber(event.fieldOfView, 'validation_camera_number', label .. '.fieldOfView') or
                        event.fieldOfView <= 0 or event.fieldOfView >= 179) then
                    return fail('validation_camera_number', label .. '.fieldOfView')
                end
            elseif event.operation == 'restore' then
                local snapshot = event.snapshot or 'initial'
                if snapshot ~= 'initial' then
                    local capture = cameraSnapshots[snapshot]
                    if not capture or not cameraSnapshotReachable(capture, event) then
                        return fail('validation_camera_snapshot_reachability', label)
                    end
                end
                if event.transition ~= 'instant' and event.transition ~= 'smooth' then
                    return fail('validation_camera_transition', label)
                end
                if Camera.isTimed(event) then
                    local start = tonumber(event.transitionStart)
                    local finish = tonumber(event.transitionEnd or event.time)
                    if not finite(start) or not finite(finish) or start < 0 or
                        finish < start or finish > duration or math.abs(time - finish) > 1e-6 then
                        return fail('validation_camera_transition', label)
                    end
                end
            elseif event.operation == 'effect' then
                local effect = event.effect
                if effect ~= 'shake' and effect ~= 'orbit360' and effect ~= 'spin360' then
                    return fail('validation_camera_effect', label)
                end
                local effectDuration = tonumber(event.duration)
                if not checkNumber(effectDuration, 'validation_camera_effect', label) or
                    effectDuration <= 0 or time + effectDuration > duration then
                    return fail('validation_camera_effect', label)
                end
                if event.axis ~= 'up' and event.axis ~= 'forward' then
                    return fail('validation_camera_effect', label)
                end
                if effect == 'shake' then
                    if not checkNumber(tonumber(event.amplitude) or 10,
                        'validation_camera_effect', label) or
                        not checkNumber(tonumber(event.frequency) or 8,
                            'validation_camera_effect', label) or
                        (tonumber(event.amplitude) or 10) < 0 or
                        (tonumber(event.frequency) or 8) <= 0 then
                        return fail('validation_camera_effect', label)
                    end
                elseif effect == 'orbit360' and not actor(event.centerActor) then
                    return fail('validation_camera_actor', label)
                end
            else
                return fail('validation_camera_operation', label)
            end
        end
    end
    return true
end

local function selectEventContext(event)
    if event and event.action == 'camera' then
        S.selectedCamera = true
        S.selectedActor = nil
        S.gizmo.drag = nil
        hideGizmo()
        return
    end

    S.selectedCamera = false
    if not S.cameraPerspective then return end
    S.cameraPerspective = false
    S.cameraPerspectivePose = nil
    S.cameraPerspectiveDirty = false
    S.cameraMove.forward, S.cameraMove.right = 0, 0
    S.cameraDrag = nil
    S.cameraPreviewDirty = true
    applyCamera()
end

local function cameraEventInterval(event)
    if not event or event.action ~= 'camera' then return nil end
    if event.operation == 'transform' or event.operation == 'restore' then
        local startTime = Camera.eventStartTime(event)
        return startTime, tonumber(event.time) or startTime, 'transition'
    end
    if event.operation == 'effect' then
        local startTime = tonumber(event.time)
        if not startTime then return nil end
        local duration = math.max(0, tonumber(event.duration) or 0)
        return startTime, startTime + duration, 'effect'
    end
    return nil
end

local function cameraEffectReplacesPose(event)
    return event and event.operation == 'effect' and
        (event.effect == 'orbit360' or event.effect == 'spin360')
end

local function cameraConflictKind(first, firstKind, second, secondKind)
    if firstKind == 'transition' and secondKind == 'transition' then
        return 'transition'
    end
    if cameraEffectReplacesPose(first) or cameraEffectReplacesPose(second) then
        return 'effect'
    end
    return nil
end

local function cameraEventScheduleOrder(first, firstIndex, second, secondIndex)
    local firstStart = Camera.eventStartTime(first)
    local secondStart = Camera.eventStartTime(second)
    if firstStart ~= secondStart then return firstStart < secondStart end
    return firstIndex < secondIndex
end

local function cameraEventName(event, index)
    local identifier = event.id
    if not identifier or identifier == '' then identifier = 'event_' .. tostring(index) end
    local detail
    if event.operation == 'effect' then
        if event.effect == 'orbit360' then
            detail = L('camera_orbit_360')
        elseif event.effect == 'spin360' then
            detail = L('camera_spin_360')
        else
            detail = L('camera_shake')
        end
    else
        if event.operation == 'restore' then
            detail = L('camera_restore_state')
        else
            detail = L('camera_move')
        end
    end
    return string.format('%s (%s)', identifier, detail)
end

local function findCameraOverlapConflict()
    local firstConflict
    for firstIndex = 1, #S.events - 1 do
        local first = S.events[firstIndex]
        local firstStart, firstEnd, firstKind = cameraEventInterval(first)
        if firstStart and firstEnd and firstEnd > firstStart then
            for secondIndex = firstIndex + 1, #S.events do
                local second = S.events[secondIndex]
                if second.action == 'camera' and
                    (second.timeline or 'main') == (first.timeline or 'main') then
                    local secondStart, secondEnd, secondKind = cameraEventInterval(second)
                    local conflictKind = cameraConflictKind(first, firstKind, second, secondKind)
                    if conflictKind and secondStart and secondEnd then
                        local overlapStart = math.max(firstStart, secondStart)
                        local overlapEnd = math.min(firstEnd, secondEnd)
                        if overlapEnd > overlapStart + 1e-6 and
                            (not firstConflict or overlapStart < firstConflict.startTime) then
                            local selectedIndex
                            if conflictKind == 'effect' and
                                cameraEffectReplacesPose(first) ~= cameraEffectReplacesPose(second) then
                                if cameraEffectReplacesPose(first) then
                                    selectedIndex = firstIndex
                                else
                                    selectedIndex = secondIndex
                                end
                            else
                                if cameraEventScheduleOrder(first, firstIndex, second, secondIndex) then
                                    selectedIndex = secondIndex
                                else
                                    selectedIndex = firstIndex
                                end
                            end
                            firstConflict = {
                                first = first, firstIndex = firstIndex,
                                second = second, secondIndex = secondIndex,
                                selectedIndex = selectedIndex,
                                startTime = overlapStart, endTime = overlapEnd,
                                kind = conflictKind,
                            }
                        end
                    end
                end
            end
        end
    end
    return firstConflict
end

local function diagnoseEventFlows()
    S.eventDiagnosticPending = false
    S.eventDiagnosticWarning = false
    S.eventDiagnosticRepair = nil
    local function findMissingAnimationAliasEvent()
        local hasAnyAlias = false
        local firstMissingEvent, firstMissingIndex, firstMissingClip
        for index, event in ipairs(S.events) do
            if event.action == 'play' or event.action == 'stop' then
                local entry = actor(event.target)
                if entry and entry.bundle then
                    local clip = findClip(entry, event.clipKey)
                    if clip.kind ~= 'none' then
                        local alias = entry.animationAliases and entry.animationAliases[clip.key]
                        if type(alias) == 'string' and alias:match('%S') then
                            hasAnyAlias = true
                        elseif not firstMissingEvent then
                            firstMissingEvent = event
                            firstMissingIndex = index
                            firstMissingClip = clip
                        end
                    end
                end
            end
        end
        if hasAnyAlias then return firstMissingEvent, firstMissingIndex, firstMissingClip end
        return nil
    end

    local detail = Branches.diagnose(S.events, projectDuration())
    if not detail then
        local conflict = findCameraOverlapConflict()
        if conflict then
            local firstName = cameraEventName(conflict.first, conflict.firstIndex)
            local secondName = cameraEventName(conflict.second, conflict.secondIndex)
            local flow = conflict.first.timeline or 'main'
            local key = 'camera_effect_overlap'
            if conflict.kind == 'transition' then
                key = 'camera_transition_overlap'
            end
            S.eventDiagnostic = string.format(L(key), firstName, secondName, flow,
                conflict.startTime, conflict.endTime)
            S.eventDiagnosticWarning = true
            local event = S.events[conflict.selectedIndex]
            S.selectedEvent = conflict.selectedIndex
            selectEventContext(event)
            S.selectedEventTimeline = event.timeline or 'main'
            S.playing = false
            S.bezierOverlay.selectedPoint = -1
            S.bezierOverlay.signature = nil
            local eventTime = event.time or 0
            if Camera.isTimed(event) then
                eventTime = tonumber(event.transitionEnd) or eventTime
            end
            seekAll(eventTime, false)
            showEventHighlight(event)
            return conflict
        end

        local event, eventIndex, clip = findMissingAnimationAliasEvent()
        if event then
            local eventName = event.id and event.id ~= '' and event.id or
                string.format('event_%d', eventIndex)
            S.eventDiagnostic = string.format(L('diagnose_alias_event'), eventName,
                clip.label)
            S.eventDiagnosticWarning = true
            S.selectedEvent = eventIndex
            selectEventContext(event)
            S.selectedEventTimeline = event.timeline or 'main'
            S.playing = false
            S.bezierOverlay.selectedPoint = -1
            S.bezierOverlay.signature = nil
            seekAll(tonumber(event.time) or 0, false)
            showEventHighlight(event)
            return nil
        end
        S.eventDiagnostic = L('diagnose_no_issues')
        return nil
    end

    if detail.key == 'validation_parent_after_branch' or detail.key == 'validation_child_time' then
        S.eventDiagnosticRepair = detail
    end

    local event = detail.event
    local eventIndex = detail.eventIndex
    if not eventIndex and detail.timeline then
        for index, candidate in ipairs(S.events) do
            if (candidate.timeline or 'main') == detail.timeline then
                eventIndex, event = index, candidate
                break
            end
        end
    end
    if eventIndex and S.events[eventIndex] then
        event = S.events[eventIndex]
        S.selectedEvent = eventIndex
        selectEventContext(event)
        S.selectedEventTimeline = detail.timeline or event.timeline or 'main'
        S.playing = false
        S.bezierOverlay.selectedPoint = -1
        S.bezierOverlay.signature = nil
        local eventTime = tonumber(event.time) or 0
        if Bezier.isTimed(event) then
            local _, transitionEnd = transitionRange(event, projectDuration())
            eventTime = transitionEnd
        end
        seekAll(eventTime, false)
        showEventHighlight(event)
    end

    if detail.key == 'validation_child_time' and event and detail.parentEvent then
        local eventName = event.id and event.id ~= '' and event.id or
            string.format('event_%d', eventIndex or 0)
        local parentName = detail.parentEvent.id and detail.parentEvent.id ~= '' and
            detail.parentEvent.id or 'conditional'
        S.eventDiagnostic = string.format(L('diagnose_child_time'), eventName,
            detail.timeline or event.timeline or 'main',
            tonumber(detail.eventStartTime) or tonumber(event.time) or 0,
            parentName, detail.parentTimeline or 'main', tonumber(detail.parentTime) or 0)
    elseif detail.key == 'validation_parent_after_branch' and event and detail.parentEvent then
        local eventName = event.id and event.id ~= '' and event.id or
            string.format('event_%d', eventIndex or 0)
        local parentName = detail.parentEvent.id and detail.parentEvent.id ~= '' and
            detail.parentEvent.id or 'conditional'
        S.eventDiagnostic = string.format(L('diagnose_parent_time'), eventName,
            detail.timeline or event.timeline or 'main', tonumber(event.time) or 0,
            parentName, tonumber(detail.parentEvent.time) or 0)
    else
        S.eventDiagnostic = string.format(L('diagnose_generic'),
            L(detail.key or 'validation_branch_graph'))
    end
    return detail
end

S.repairEventFlowTimes = function()
    local detail = Branches.diagnose(S.events, projectDuration())
    if not detail or (detail.key ~= 'validation_parent_after_branch' and
        detail.key ~= 'validation_child_time') then
        diagnoseEventFlows()
        setStatus(L('repair_event_times_no_changes'))
        return
    end

    local previousDuration = projectDuration()
    local repaired, changedCount, repairedDuration =
        Branches.repairBranchTimes(S.events, previousDuration)
    if not repaired or changedCount == 0 then
        diagnoseEventFlows()
        setStatus(L('repair_event_times_failed'), true)
        return
    end

    if repairedDuration > previousDuration then
        S.timelineDuration = repairedDuration
        S.timelineDurationExplicit = true
    end
    S.modified = true
    S.eventDiagnosticPending = false
    sortEvents()
    seekAll(S.time, false)
    local remaining = diagnoseEventFlows()
    local message = string.format(L('repair_event_times_applied'),
        changedCount, projectDuration())
    if remaining then
        S.eventDiagnostic = message .. '\n' .. S.eventDiagnostic
        S.eventDiagnosticWarning = true
    elseif S.eventDiagnosticWarning then
        S.eventDiagnostic = message .. '\n' .. S.eventDiagnostic
    else
        S.eventDiagnostic = message
    end
    setStatus(message)
end

local function saveLua(path, name, value, returnValue)
    local output = {}
    if returnValue then table.insert(output, 'local ' .. name .. ' = {}') end
    tUtil.save(name, value, output)
    if returnValue then table.insert(output, 'return ' .. name) end
    local file = io.open(path, 'w')
    if not file then
        setStatus(L('save_failed'), true)
        return false
    end
    for _, line in ipairs(output) do file:write(line .. '\n') end
    file:close()
    return true
end

local saveLuaWithNumericLocale = saveLua
saveLua = function(...)
    return tUtil.withNumericLocale(saveLuaWithNumericLocale, ...)
end

local function saveProject(path)
    if not validateProject(false) then return end
    path = path or S.projectPath
    if not path or path == '' then path = mbm.saveFile('', 'iae.lua') end
    if not path then return end
    if saveLua(path, 'interactionProject', serializeProject(), false) then
        S.projectPath = path
        S.modified = false
        setStatus(string.format(L('saved'), path))
    end
end

local function saveProjectAs()
    if not validateProject(false) then return end
    local path = mbm.saveFile(S.projectPath or '', 'iae.lua')
    if path then saveProject(path) end
end

local function loadProject(path)
    path = path or mbm.openFile(S.projectPath or '', 'iae.lua')
    if not path then return end
    local fn, err = tUtil.loadProjectFile(path, 't', _G)
    if not fn then
        setStatus(err, true)
        return
    end
    interactionProject = nil
    local ok = dpCall(fn)
    if not ok or type(interactionProject) ~= 'table' then
        setStatus(L('invalid_project'), true)
        return
    end
    local applied = dpCall(applyProject, interactionProject)
    if applied then
        S.projectPath = path
        if S.attachmentPreviewRestoreError then
            setStatus(S.attachmentPreviewRestoreError, true)
        else
            setStatus(string.format(L('loaded_project'), path))
        end
    end
end

local function serializeRuntimeDefinition()
    local definition = serializeProject()
    definition.version = 20
    definition.language = nil
    definition.baseReference = nil
    definition.time = nil
    definition.previewAttachments = nil
    definition.lastExportPath = nil
    for actorId, actorDefinition in pairs(definition.actors) do
        local usedAnimationKeys = {}
        if type(actorDefinition.clipKey) == 'string' and actorDefinition.clipKey ~= '' then
            usedAnimationKeys[actorDefinition.clipKey] = true
        end
        for _, event in ipairs(definition.events or {}) do
            if event.target == actorId and (event.action == 'play' or event.action == 'stop') and
                    type(event.clipKey) == 'string' and event.clipKey ~= '' then
                usedAnimationKeys[event.clipKey] = true
            end
        end
        local animationAliases = {}
        for clipKey, alias in pairs(actorDefinition.animationAliases or {}) do
            if usedAnimationKeys[clipKey] and type(alias) == 'string' and alias ~= '' then
                animationAliases[clipKey] = alias
            end
        end
        actorDefinition.alias_animation = animationAliases
        actorDefinition.animationAliases = nil
        actorDefinition.path = nil
        actorDefinition.previewSize = nil
    end
    return definition
end

S.validateAttachmentPreviewSetup = function()
    for _, preview in ipairs(S.previewAttachments) do
        local sourceEntry = actor(preview.sourceActor)
        if not sourceEntry or sourceEntry.kind ~= 'mesh' or not sourceEntry.path or sourceEntry.path == '' then
            local sourceName = sourceEntry and actorName(preview.sourceActor, sourceEntry) or
                tostring(preview.sourceActor)
            setStatus(string.format(L('attachment_actor_requires_mesh'), sourceName), true)
            return false
        end
        for _, targetDefinition in ipairs(preview.definition.targets or {}) do
            local path = preview.targetMeshes and preview.targetMeshes[targetDefinition.name]
            if type(path) ~= 'string' or path == '' then
                setStatus(string.format(L('attachment_target_mesh_missing'), targetDefinition.name), true)
                return false
            end
        end
    end
    if #S.previewAttachments > 0 and not S.previewAttachmentApi then
        local apiLoaded, attachmentApi = dpCall(function() return require 'attachments' end)
        if not apiLoaded then
            setStatus(L('attachment_plugin_missing'), true)
            return false
        end
        S.previewAttachmentApi = attachmentApi
    end
    return true
end

local function saveReactionModule(path)
    local output = {'local definition = {}'}
    tUtil.save('definition', serializeRuntimeDefinition(), output)
    table.insert(output, 'return definition')
    local file = io.open(path, 'w')
    if not file then
        setStatus(L('save_failed'), true)
        return false
    end
    for _, line in ipairs(output) do file:write(line .. '\n') end
    file:close()
    return true
end

local function exportSpec(path)
    if not validateProject(true) then return end
    path = path or mbm.saveFile(exportSuggestion(), 'lua')
    if not path then return end
    if saveReactionModule(path) then
        S.lastExportPath = path
        local lastExportPathSaved = false
        if S.projectPath ~= '' then
            local projectEnvironment = {}
            local projectChunk = tUtil.loadProjectFile(S.projectPath, 't', projectEnvironment)
            if projectChunk then
                local projectLoaded = dpCall(projectChunk)
                local savedProject = projectEnvironment.interactionProject
                if projectLoaded and type(savedProject) == 'table' then
                    savedProject.version = 23
                    savedProject.lastExportPath = path
                    lastExportPathSaved = saveLua(
                        S.projectPath, 'interactionProject', savedProject, false)
                end
            end
        end
        if not lastExportPathSaved then S.modified = true end
        local status = string.format(L('exported'), path)
        if not lastExportPathSaved then status = status .. '\n' .. L('export_path_not_saved') end
        setStatus(status, not lastExportPathSaved)
    end
end

local function previewConditionsSource(conditions)
    local output = {}
    tUtil.save('previewConditions', cloneTable(conditions or S.conditions), output)
    local source = table.concat(output, '\n')
    return source:gsub('^previewConditions', 'local previewConditions', 1)
end

local function previewDriverSource(projectPath, conditionsSource)
    local cameraX, cameraY, cameraZ = cameraPosition()
    local focusX, focusY, focusZ = S.cameraOrbit.fx, S.cameraOrbit.fy, S.cameraOrbit.fz
    local cameraUpX, cameraUpY, cameraUpZ = 0, 1, 0
    local cameraFieldOfView = S.editorCameraFieldOfView
    if S.cameraPerspective and S.cameraPerspectivePose then
        local pose = S.cameraPerspectivePose
        cameraX, cameraY, cameraZ = pose.position.x, pose.position.y, pose.position.z
        focusX, focusY, focusZ = pose.focus.x, pose.focus.y, pose.focus.z
        cameraUpX, cameraUpY, cameraUpZ = pose.up.x, pose.up.y, pose.up.z
        cameraFieldOfView = pose.fieldOfView or cameraFieldOfView
    end
    local poseExampleActor = S.actorOrder[1] or ''
    return string.format([[
%s
local project = dofile(%q)
local previewAttachments = project.previewAttachments or {}
project.previewAttachments = nil
project.lastExportPath = nil
project.version = 20
local reactionRuntime = require 'interaction_animation'
local attachmentApi = #previewAttachments > 0 and require 'attachments' or nil
local actors = {}
local attachmentPreviewObjects = {}
local attachmentPreviewRelations = {}
local pendingAttachmentPreviewIndexes = {}
local interactionInstance

local function loadAttachmentTarget(path, name)
    mbm.addPath(tostring(path):gsub('\\', '/'):match('^(.*)/[^/]*$') or '.')
    local object = mesh:new('3d')
    assert(object:load(path), 'Could not load attachment preview target ' .. tostring(name) .. ': ' .. tostring(path))
    object.alwaysRender = true
    object.visible = true
    return object
end

local function sourceBonePoseIsReady(preview)
    local definition = preview.definition
    local source = actors[preview.sourceActor]
    assert(source, 'Could not resolve attachment preview actor: ' .. tostring(preview.sourceActor))
    if (definition.sourceType or 'root') ~= 'bone' then return true end
    for _, targetDefinition in ipairs(definition.targets or {}) do
        local sourceName = targetDefinition.source or definition.source
        if sourceName == definition.source then
            local boneName = targetDefinition.sourceBone
            assert(type(boneName) == 'string' and boneName ~= '',
                'Missing source bone for attachment target: ' .. tostring(targetDefinition.name))
            assert(type(source.getSkeletalBoneTransform) == 'function',
                'Attachment preview source does not support skeletal bone transforms')
            if not source:getSkeletalBoneTransform(boneName, 'world') then return false end
        end
    end
    return true
end

local function attachPreviewAttachment(previewIndex, preview)
    local definition = preview.definition
    local source = actors[preview.sourceActor]
    assert(source, 'Could not resolve attachment preview actor: ' .. tostring(preview.sourceActor))
    local bindings = {[definition.source] = source}
    local targets = {}
    for _, targetDefinition in ipairs(definition.targets or {}) do
        local path = preview.targetMeshes and preview.targetMeshes[targetDefinition.name]
        assert(type(path) == 'string' and path ~= '',
            'Missing preview mesh for attachment target: ' .. tostring(targetDefinition.name))
        local object = loadAttachmentTarget(path, targetDefinition.name)
        targets[targetDefinition.name] = object
        bindings[targetDefinition.name] = object
    end
    attachmentPreviewObjects[previewIndex] = targets
    local relations = {}
    for _, targetDefinition in ipairs(definition.targets or {}) do
        local sourceName = targetDefinition.source or definition.source
        local usesOriginalSource = sourceName == definition.source
        local specification = {
            source = bindings[sourceName],
            target = bindings[targetDefinition.name],
            sourceType = usesOriginalSource and (definition.sourceType or 'root') or 'root',
            sourceAnimation = usesOriginalSource and definition.frameAnimation or nil,
            inherit = targetDefinition.inherit,
            aimAtSource = targetDefinition.aimAtSource == true,
            aimPoint = targetDefinition.aimPoint,
            influenceEnabled = definition.influenceEnabled ~= false,
            initialState = definition.initialState,
            states = definition.states,
            aimLimits = targetDefinition.aimLimits,
            spring = targetDefinition.spring,
            blend = targetDefinition.blend,
            offset = targetDefinition.offset,
            targetPivot = targetDefinition.targetPivot,
            frameOffsets = usesOriginalSource and targetDefinition.frameOffsets or nil,
        }
        if usesOriginalSource and targetDefinition.sourceBone then
            specification.sourceBone = targetDefinition.sourceBone
        end
        if usesOriginalSource and targetDefinition.sourceSocket then
            specification.sourceSocket = targetDefinition.sourceSocket
        end
        if usesOriginalSource and targetDefinition.sourcePart then
            specification.sourcePart = targetDefinition.sourcePart
        end
        local relation, errorMessage = attachmentApi.attach(specification)
        assert(relation, errorMessage)
        relations[#relations + 1] = relation
    end
    attachmentPreviewRelations[previewIndex] = relations
end

local function attachPreviewAttachments()
    for previewIndex, preview in ipairs(previewAttachments) do
        if sourceBonePoseIsReady(preview) then
            attachPreviewAttachment(previewIndex, preview)
        else
            pendingAttachmentPreviewIndexes[#pendingAttachmentPreviewIndexes + 1] = previewIndex
        end
    end
end

local function loadActor(id, definition)
    if definition.kind == 'placeholder' then return end
    local base = definition.base or {}
    mbm.addPath(tostring(definition.path or ''):gsub('\\', '/'):match('^(.*)/[^/]*$') or '.')
    local object = mesh:new('3d')
    assert(object:load(definition.path), 'Could not load interaction mesh: ' .. tostring(definition.path))
    local requestedProfile = definition.weightProfile or 'default'
    if requestedProfile ~= 'default' and
            type(object.getTotalSkeletalWeightProfiles) == 'function' and
            type(object.getSkeletalWeightProfileName) == 'function' then
        local total = object:getTotalSkeletalWeightProfiles() or 1
        for profileIndex = 1, total do
            if object:getSkeletalWeightProfileName(profileIndex) == requestedProfile then
                assert(object:setSkeletalWeightProfile(profileIndex),
                    'Could not apply skeletal weight profile: ' .. requestedProfile)
                break
            end
        end
    end
    object.alwaysRender = true
    object:setPos(base.x or 0, base.y or 0, base.z or 0)
    object:setAngle(math.rad(base.rx or 0), math.rad(base.ry or 0), math.rad(base.rz or 0))
    object:setScale(base.sx or 1, base.sy or 1, base.sz or 1)
    object.visible = base.visible ~= false
    actors[id] = object
end

function onInitScene()
    mbm.setAmbientLight('3d', {r = 0.25, g = 0.25, b = 0.25, a = 1})
    mbm.setDirectionalLight('3d', {x = -0.8, y = -0.7, z = -0.5},
        {r = 1, g = 0.98, b = 0.9, a = 1})
    local camera = mbm.getCamera('3d')
    camera:setPos(%.17g, %.17g, %.17g)
    camera:setFocus(%.17g, %.17g, %.17g)
    camera:setUp(%.17g, %.17g, %.17g)
    camera:setAngleOfView(%.17g)
    for _, id in ipairs(project.actorOrder or {}) do
        loadActor(id, project.actors[id])
    end
    attachPreviewAttachments()
    interactionInstance = reactionRuntime.start {
        definition = project,
        conditions = previewConditions,
        actors = actors,
        callbacks = {
            onStart = function(instance)
                print('Interaction preview started')
                -- The instance is ready here. Read initial poses with getActorPose().
                -- Optional: instance:rebaseToAnchor()
            end,
            onEvent = function(_, event) print('Interaction event: ' .. tostring(event.id)) end,
            onFinish = function()
                print('Interaction preview finished')
                if #pendingAttachmentPreviewIndexes > 0 then
                    print('Attachment preview could not find an evaluated source bone pose')
                end
            end,
            onUpdate = function(instance, delta)
                -- Read the final pose after the runtime applies this frame.
                -- Numeric slots accept both "actor2" and "actor_2".
                for _, id in ipairs(project.actorOrder or {}) do
                    local pose = instance:getActorPose(id)
                    -- Example for a dynamically created object:
                    -- dynamicObjects[id]:setPos(pose.x, pose.y, pose.z)
                    -- dynamicObjects[id]:setAngle(pose.rx, pose.ry, pose.rz)
                    -- dynamicObjects[id]:setScale(pose.sx, pose.sy, pose.sz)
                    -- dynamicObjects[id].visible = pose.visible
                end
                -- Example pose selected when this preview was generated: %q
                -- local pose = instance:getActorPose(%q) -- angles are radians
            end,
        },
    }
end

function onLoop()
    for pendingIndex = #pendingAttachmentPreviewIndexes, 1, -1 do
        local previewIndex = pendingAttachmentPreviewIndexes[pendingIndex]
        local preview = previewAttachments[previewIndex]
        if sourceBonePoseIsReady(preview) then
            attachPreviewAttachment(previewIndex, preview)
            table.remove(pendingAttachmentPreviewIndexes, pendingIndex)
        end
    end
end

function onKeyDown(key)
    if key == mbm.getKeyCode('ESC') then mbm.quit() end
end
]], conditionsSource, projectPath, cameraX, cameraY, cameraZ, focusX, focusY, focusZ,
        cameraUpX, cameraUpY, cameraUpZ, cameraFieldOfView,
        poseExampleActor, poseExampleActor)
end

local previewDriverSourceWithNumericLocale = previewDriverSource
previewDriverSource = function(...)
    return tUtil.withNumericLocale(previewDriverSourceWithNumericLocale, ...)
end

local function writePreviewFiles(projectPath, driverPath, conditions)
    if not saveLua(projectPath, 'interactionProject', serializeProject(), true) then return false end
    local driver = previewDriverSource(projectPath, previewConditionsSource(conditions))
    local file, err = io.open(driverPath, 'w')
    if not file then
        setStatus(tostring(err), true)
        return false
    end
    file:write(driver)
    file:close()
    return true
end

local function startPreview(driverPath)
    local width, height = mbm.getSizeScreen()
    width, height = math.max(320, math.floor(width or 1280)), math.max(240, math.floor(height or 720))
    tUtil.newInstance(width, height, width, height, driverPath)
end

local function launchPreview(conditions)
    if not validateProject(true) then return end
    if #S.actorOrder == 0 then
        setStatus(L('run_preview_no_actors'), true)
        return
    end
    if not S.validateAttachmentPreviewSetup() then return end

    local projectPath = tUtil.getTemporaryFilePath('_iae_preview_project.lua')
    local driverPath = tUtil.getTemporaryFilePath('_iae_preview_main.lua')
    if not writePreviewFiles(projectPath, driverPath, conditions) then return end
    startPreview(driverPath)
    setStatus(L('run_preview_started'))
end

local function selectPreviewTimeline(timeline)
    local selectedTimeline = timeline
    local selection = Branches.selectionForTimeline(S.events, selectedTimeline)
    if not selection then
        selectedTimeline = 'main'
        selection = Branches.selectionForTimeline(S.events, selectedTimeline)
    end
    if not selection then return false end
    S.previewSelection.timeline = selectedTimeline
    S.previewSelection.path = selection.path
    S.previewSelection.conditions = selection.conditions
    return true
end

local function runPreview()
    if not validateProject(true) then return end
    if #S.actorOrder == 0 then
        setStatus(L('run_preview_no_actors'), true)
        return
    end
    if not S.validateAttachmentPreviewSetup() then return end
    S.previewSelection.open = true
    if not selectPreviewTimeline(S.activeTimelinePath[#S.activeTimelinePath] or 'main') then
        selectPreviewTimeline('main')
    end
end

local function showPreviewSelectionWindow()
    local selection = S.previewSelection
    if not selection.open then return end
    local screenWidth, screenHeight = mbm.getRealSizeScreen()
    local menuHeight = tImGui.GetMainMenuBarHeight()
    local left = 420
    local top = menuHeight + 20
    local right = 460
    local bottom = math.floor(screenHeight * 0.84)
    local initialWidth = math.max(240, screenWidth - left - right)
    local initialHeight = math.max(180, bottom - top)
    tImGui.SetNextWindowPos({x = left, y = top}, tImGui.Flags('ImGuiCond_Once'))
    tImGui.SetNextWindowSize({x = initialWidth, y = initialHeight},
        tImGui.Flags('ImGuiCond_Once'))
    local opened, closed = tImGui.Begin(S.windows.preview, true, 0)
    if closed then selection.open = false end
    if opened then
        tImGui.Text(L('preview_graph_help'))
        local names = Branches.timelineNames(S.events)
        local parent = {}
        local edges = {}
        for _, event in ipairs(S.events) do
            if event.action == 'conditional' then
                local source = event.timeline or 'main'
                for _, branch in ipairs({{name = event.onTrue, value = true},
                        {name = event.onFalse, value = false}}) do
                    if branch.name and branch.name ~= '' then
                        parent[branch.name] = source
                        edges[#edges + 1] = {
                            source = source, target = branch.name, value = branch.value,
                            condition = event.condition or '',
                        }
                    end
                end
            end
        end
        local function depth(name, visiting)
            if name == 'main' then return 0 end
            visiting = visiting or {}
            if visiting[name] then return 0 end
            visiting[name] = true
            local source = parent[name]
            local result = source and depth(source, visiting) + 1 or 0
            visiting[name] = nil
            return result
        end
        local grouped = {}
        for _, name in ipairs(names) do
            local level = depth(name)
            grouped[level] = grouped[level] or {}
            grouped[level][#grouped[level] + 1] = name
        end
        local available = tImGui.GetContentRegionAvail()
        local canvasWidth = math.max(260, available.x)
        local canvasHeight = math.max(180, available.y - 125)
        local origin = tImGui.GetCursorScreenPos()
        local nodeWidth, nodeHeight = 170, 32
        local columnGap, rowGap = 48, 24
        local pathSet = {}
        for _, name in ipairs(selection.path or {}) do pathSet[name] = true end
        local positions = {}
        local function clampPosition(position)
            position.x = math.max(0, math.min(math.max(0, canvasWidth - nodeWidth), position.x))
            position.y = math.max(0, math.min(math.max(0, canvasHeight - nodeHeight), position.y))
        end
        for level, levelNames in pairs(grouped) do
            table.sort(levelNames)
            for index, name in ipairs(levelNames) do
                local position = selection.layout[name]
                if not position then
                    position = {
                        x = 10 + level * (nodeWidth + columnGap),
                        y = 10 + (index - 1) * (nodeHeight + rowGap),
                    }
                    selection.layout[name] = position
                end
                clampPosition(position)
                positions[name] = {x = origin.x + position.x, y = origin.y + position.y,
                    layout = position}
            end
        end
        for _, edge in ipairs(edges) do
            local source = positions[edge.source]
            local target = positions[edge.target]
            if source and target then
                local highlighted = pathSet[edge.source] and pathSet[edge.target]
                local color = highlighted and {r = 1, g = 0.8, b = 0.2, a = 1} or
                    {r = 0.55, g = 0.6, b = 0.68, a = 1}
                local start = {x = source.x + nodeWidth, y = source.y + nodeHeight * 0.5}
                local finish = {x = target.x, y = target.y + nodeHeight * 0.5}
                tImGui.AddLine(start, finish, color, highlighted and 3 or 1)
            end
        end
        for _, name in ipairs(names) do
            local position = positions[name]
            if position then
                local selected = name == selection.timeline
                local onPath = pathSet[name]
                local color = selected and {r = 0.2, g = 0.48, b = 0.78, a = 1} or
                    onPath and {r = 0.18, g = 0.42, b = 0.38, a = 1} or
                    {r = 0.32, g = 0.34, b = 0.4, a = 1}
                tImGui.AddRectFilled({x = position.x, y = position.y},
                    {x = position.x + nodeWidth, y = position.y + nodeHeight}, color, 4)
                tImGui.AddText({x = position.x + 8, y = position.y + 8},
                    {r = 1, g = 1, b = 1, a = 1}, name)
            end
        end
        for _, name in ipairs(names) do
            local position = positions[name]
            if position then
                tImGui.SetCursorScreenPos({x = position.x, y = position.y})
                local clicked = tImGui.InvisibleButton('##iae_preview_flow_' .. name,
                    {x = nodeWidth, y = nodeHeight})
                if clicked then selectPreviewTimeline(name) end
                if tImGui.IsItemActive() then
                    local delta = tImGui.GetMouseDragDelta(0)
                    if delta.x ~= 0 or delta.y ~= 0 then
                        position.layout.x = position.layout.x + delta.x
                        position.layout.y = position.layout.y + delta.y
                        clampPosition(position.layout)
                        tImGui.ResetMouseDragDelta(0)
                    end
                end
            end
        end
        tImGui.SetCursorScreenPos({x = origin.x, y = origin.y + canvasHeight})
        tImGui.Dummy({x = canvasWidth, y = 1})
        tImGui.Text(string.format(L('preview_selected_flow'), selection.timeline))
        tImGui.TextWrapped(string.format(L('preview_selected_path'),
            table.concat(selection.path or {'main'}, ' -> ')))
        local conditionNames = {}
        for condition in pairs(selection.conditions or {}) do
            conditionNames[#conditionNames + 1] = condition
        end
        table.sort(conditionNames)
        local conditionText = {}
        for _, condition in ipairs(conditionNames) do
            conditionText[#conditionText + 1] = condition .. '=' ..
                ((selection.conditions[condition] and 'true') or 'false')
        end
        tImGui.TextWrapped(string.format(L('preview_selected_conditions'),
            #conditionText > 0 and table.concat(conditionText, ', ') or L('preview_no_conditions')))
        if tImGui.Button(L('preview_run')) then
            selection.open = false
            launchPreview(selection.conditions)
        end
        tImGui.SameLine()
        if tImGui.Button(L('preview_cancel')) then selection.open = false end
    end
    tImGui.End()
end

local function savePreviewAs()
    if not validateProject(true) then return end
    if #S.actorOrder == 0 then
        setStatus(L('run_preview_no_actors'), true)
        return
    end
    if not S.validateAttachmentPreviewSetup() then return end
    local defaultPath = S.projectPath ~= '' and
        S.projectPath:gsub('%.iae%.lua$', '-preview.lua') or 'interaction-preview.lua'
    local driverPath = mbm.saveFile(defaultPath, 'lua')
    if not driverPath then return end
    local projectPath = driverPath:gsub('%.lua$', '') .. '.iae.lua'
    if not writePreviewFiles(projectPath, driverPath) then return end
    setStatus(string.format(L('preview_saved'), driverPath, projectPath))
end

local function eventLabel(event, index)
    local timelineLabel = event.timeline and (' [' .. event.timeline .. ']') or ''
    if event.action == 'camera' then
        local operation = event.operation == 'capture' and L('camera_save_state') or
            event.operation == 'restore' and L('camera_restore_state') or
            event.operation == 'effect' and L('camera_effect') or L('camera_move')
        local detail = event.operation == 'capture' and (event.snapshot or '') or
            event.operation == 'restore' and (event.snapshot or 'initial') or
            event.operation == 'effect' and (event.effect or '') or ''
        local timeLabel = Camera.isTimed(event)
            and string.format('%.3fs -> %.3fs', event.transitionStart or event.time or 0,
                event.transitionEnd or event.time or 0)
            or string.format('%.3fs', event.time or 0)
        return string.format('%d: %s%s%s %s %s', index, timeLabel,
            event.id and event.id ~= '' and (' [' .. event.id .. ']') or '',
            timelineLabel, operation, detail)
    end
    if event.action == 'conditional' then
        local identifier = event.id and event.id ~= '' and (' [' .. event.id .. ']') or ''
        return string.format('%d: %.3fs%s%s %s -> %s', index, event.time or 0,
            identifier, timelineLabel, L('conditional_event'), event.condition or '')
    end
    if event.action == 'notify' then
        local identifier = event.id and event.id ~= '' and (' [' .. event.id .. ']') or ''
        return string.format('%d: %.3fs%s%s %s', index, event.time or 0, identifier,
            timelineLabel, L('notify_event'))
    end
    if event.action == 'finish' then
        local identifier = event.id and event.id ~= '' and (' [' .. event.id .. ']') or ''
        return string.format('%d: %.3fs%s%s %s', index, event.time or 0, identifier,
            timelineLabel, L('finish_interaction'))
    end
    if event.action == 'initial_distance' then
        local identifier = event.id and event.id ~= '' and (' [' .. event.id .. ']') or ''
        local firstEntry = actor(event.actorA)
        local secondEntry = actor(event.actorB)
        local firstName = firstEntry and actorName(event.actorA, firstEntry) or tostring(event.actorA or '')
        local secondName = secondEntry and actorName(event.actorB, secondEntry) or tostring(event.actorB or '')
        return string.format('%d: 0.000s%s%s %s (%s / %s)', index, identifier,
            timelineLabel, L('initial_distance_condition'), firstName, secondName)
    end
    local targetEntry = actor(event.target)
    local target = targetEntry and actorName(event.target, targetEntry) or string.format(L('actor_default'), 0)
    local action = event.action == 'play' and L('play_animation') or
        event.action == 'stop' and L('stop_animation') or
        event.action == 'stop_all' and L('stop_all_animation') or
        event.action == 'visibility' and L('visibility') or L('transform')
    local identifier = event.id and event.id ~= '' and (' [' .. event.id .. ']') or ''
    local timeLabel
    if event.action == 'transform' and Bezier.isTimed(event) then
        local start, finish = transitionRange(event, projectDuration())
        timeLabel = string.format('%.3fs -> %.3fs', start, finish)
    else
        timeLabel = string.format('%.3fs', event.time or 0)
    end
    return string.format('%d: %s%s%s %s %s', index, timeLabel, identifier, timelineLabel, target, action)
end

local function eventEndTime(event)
    if Bezier.isTimed(event) then
        local _, finish = transitionRange(event, projectDuration())
        return finish
    end
    if Camera.isTimed(event) then return tonumber(event.transitionEnd) or tonumber(event.time) or 0 end
    return tonumber(event.time) or 0
end

local function defaultSmoothTransition(timeline, finish, excludedEvent)
    local lastEnd = 0
    local foundPrevious = false
    for _, event in ipairs(S.events) do
        if event ~= excludedEvent and (event.timeline or 'main') == timeline then
            local eventEnd = eventEndTime(event)
            if eventEnd <= finish then
                lastEnd = math.max(lastEnd, eventEnd)
                foundPrevious = true
            end
        end
    end
    local start = foundPrevious and lastEnd or math.max(0, finish - 0.2)
    return math.min(start, finish), finish
end

local function defaultCameraTransition(timeline, finish, excludedEvent)
    local start, transitionEnd = defaultSmoothTransition(timeline, finish, excludedEvent)
    local path = Branches.pathTo(S.events, timeline)
    if path then
        for pathIndex = 2, #path do
            local parentTimeline = path[pathIndex - 1]
            local destination = path[pathIndex]
            for _, event in ipairs(S.events) do
                if event.action == 'conditional' and (event.timeline or 'main') == parentTimeline and
                    (event.onTrue == destination or event.onFalse == destination) then
                    start = math.max(start, tonumber(event.time) or 0)
                    break
                end
            end
        end
    end
    return math.min(start, finish), transitionEnd
end

local function captureTransformEvent()
    local selectedEvent = S.events[S.selectedEvent]
    local event = selectedEvent and selectedEvent.action == 'transform' and selectedEvent or nil
    local id = event and event.target or S.selectedActor or (selectedEvent and selectedEvent.target)
    local entry = id and actor(id) or nil
    if not entry then
        setStatus(L('capture_actor_missing'), true)
        return
    end
    if S.playing then S.playing = false end
    if not S.baseReference then
        S.baseReference = buildBaseReference()
    end
    local reference = S.baseReference.actors[id]
    if not reference then
        setStatus(L('base_reference_missing'), true)
        return
    end
    local selectedProgress = event and transformProgress(event, S.time) or 1
    if event and selectedProgress <= 1e-6 then
        setStatus(L('capture_transform_before_transition'), true)
        return
    end
    local origin = reference.base
    local current = displayBase(entry)
    local axes = interactionAxes()
    local dx, dy, dz = current.x - origin.x, current.y - origin.y, current.z - origin.z
    local eventRotation
    local originRotation = eulerRotation(math.rad(origin.rx), math.rad(origin.ry), math.rad(origin.rz))
    local currentRotation = eulerRotation(math.rad(current.rx), math.rad(current.ry), math.rad(current.rz))
    local baseDeltaRotation = multiplyRotation(transposeRotation(originRotation), currentRotation)
    if event then
        local prefixRotation = identityRotation()
        for index, previous in ipairs(S.events) do
            if index == S.selectedEvent then break end
            if previous.action == 'transform' and previous.target == id and
                eventIsActive(previous) then
                local progress = transformProgress(previous, S.time)
                if progress > 0 then
                    prefixRotation = multiplyRotation(prefixRotation, anchorEulerRotation(
                        (previous.rx or 0) * progress,
                        (previous.ry or 0) * progress,
                        (previous.rz or 0) * progress))
                end
            end
        end
        local selectedRotation = anchorEulerRotation(
            (event.rx or 0) * selectedProgress,
            (event.ry or 0) * selectedProgress,
            (event.rz or 0) * selectedProgress)
        eventRotation = multiplyRotation(
            multiplyRotation(transposeRotation(prefixRotation),
                multiplyRotation(baseDeltaRotation, prefixRotation)), selectedRotation)
    else
        local totalRotation = entry.offsetRotation or identityRotation()
        eventRotation = multiplyRotation(transposeRotation(totalRotation),
            multiplyRotation(baseDeltaRotation, totalRotation))
    end
    local rawRx, rawRy, rawRz = rotationToAnchorEuler(eventRotation)
    local rotationReference = {
        rx = current.rx - origin.rx,
        ry = current.ry - origin.ry,
        rz = current.rz - origin.rz,
    }
    local rotationIntent = entry.rotationIntent
    local rx = capturedRotationAngle(rawRx, rotationReference.rx)
    local ry = capturedRotationAngle(rawRy, rotationReference.ry)
    local rz = capturedRotationAngle(rawRz, rotationReference.rz)
    if rotationIntent then
        -- The gizmo's axis angles avoid Euler branch changes only when they
        -- reproduce the complete rotation after the active event prefix.
        local intendedAngles = rotationIntent.angles or {x = 0, y = 0, z = 0}
        local intendedRx = intendedAngles.x or 0
        local intendedRy = intendedAngles.y or 0
        local intendedRz = intendedAngles.z or 0
        if event then
            intendedRx = intendedRx + (event.rx or 0) * selectedProgress
            intendedRy = intendedRy + (event.ry or 0) * selectedProgress
            intendedRz = intendedRz + (event.rz or 0) * selectedProgress
        end
        local intendedRotation = anchorEulerRotation(intendedRx, intendedRy, intendedRz)
        local intentMatchesPose = true
        for row = 1, 3 do
            for column = 1, 3 do
                if math.abs(eventRotation[row][column] - intendedRotation[row][column]) > 1e-5 then
                    intentMatchesPose = false
                    break
                end
            end
            if not intentMatchesPose then break end
        end
        if intentMatchesPose then
            rx = intendedRx / selectedProgress
            ry = intendedRy / selectedProgress
            rz = intendedRz / selectedProgress
        else
            rx = rx / selectedProgress
            ry = ry / selectedProgress
            rz = rz / selectedProgress
        end
    elseif event then
        rx = rx / selectedProgress
        ry = ry / selectedProgress
        rz = rz / selectedProgress
    end
    local isNewEvent = not event
    if isNewEvent then
        local eventTimeline = S.selectedEventTimeline ~= '*' and S.selectedEventTimeline or
            (S.activeTimelinePath[#S.activeTimelinePath] or 'main')
        local eventTime = S.time
        local transitionStart, transitionEnd = defaultSmoothTransition(eventTimeline, eventTime)
        event = {
            id = nextEventId(),
            timeline = eventTimeline,
            time = eventTime,
            target = id,
            action = 'transform',
            transition = 'smooth',
            transitionStart = transitionStart,
            transitionEnd = transitionEnd,
            clipKey = '',
        }
        table.insert(S.events, event)
        S.selectedEvent = #S.events
        sortEvents()
    end
    if Bezier.isTimed(event) then
        local start, finish = transitionRange(event, projectDuration())
        event.transitionStart = start
        event.transitionEnd = finish
        event.time = finish
        event.duration = nil
    else
        event.time = S.time
    end
    event.target = id
    event.action = 'transform'
    local capturedX = dot(dx, dy, dz, axes.x.x, axes.x.y, axes.x.z)
    local capturedY = dot(dx, dy, dz, axes.y.x, axes.y.y, axes.y.z)
    local capturedZ = dot(dx, dy, dz, axes.z.x, axes.z.y, axes.z.z)
    local function scaleRatio(currentValue, originValue)
        if math.abs(originValue) < 1e-6 then return 1 end
        return currentValue / originValue
    end
    local capturedScaleX = scaleRatio(current.sx, origin.sx)
    local capturedScaleY = scaleRatio(current.sy, origin.sy)
    local capturedScaleZ = scaleRatio(current.sz, origin.sz)
    if not isNewEvent then
        local selectedProgress = transformProgress(event, S.time)
        event.x = (event.x or 0) * selectedProgress + capturedX
        event.y = (event.y or 0) * selectedProgress + capturedY
        event.z = (event.z or 0) * selectedProgress + capturedZ
        if selectedProgress > 1e-6 then
            local currentScaleX = 1 + ((event.sx or 1) - 1) * selectedProgress
            local currentScaleY = 1 + ((event.sy or 1) - 1) * selectedProgress
            local currentScaleZ = 1 + ((event.sz or 1) - 1) * selectedProgress
            event.sx = 1 + (capturedScaleX * currentScaleX - 1) / selectedProgress
            event.sy = 1 + (capturedScaleY * currentScaleY - 1) / selectedProgress
            event.sz = 1 + (capturedScaleZ * currentScaleZ - 1) / selectedProgress
        else
            event.sx, event.sy, event.sz = capturedScaleX, capturedScaleY, capturedScaleZ
        end
    else
        event.x = capturedX
        event.y = capturedY
        event.z = capturedZ
        event.sx, event.sy, event.sz = capturedScaleX, capturedScaleY, capturedScaleZ
    end
    event.rx = rx
    event.ry = ry
    event.rz = rz
    event.clipKey = ''
    entry.previewBase = nil
    S.modified = true
    seekAll(S.time, false)
    setStatus(string.format(L('captured'), actorName(id, entry), S.time))
end

local function transformCaptureNeedsAttention(event)
    local id = event and event.action == 'transform' and event.target or
        S.selectedActor or (event and event.target)
    local entry = id and actor(id) or nil
    return entry and entry.previewBase ~= nil or false
end

local function addCameraEventAtTime(
    time, timeline, cameraPoseOverride, referenceActorId, transitionStartOverride)
    if not S.cameraRig then
        setStatus(L('camera_rig_missing'), true)
        return
    end
    local eventTime = clamp(time or S.time, 0, projectDuration())
    local eventTimeline = timeline or (S.selectedEventTimeline ~= '*' and S.selectedEventTimeline or
        (S.activeTimelinePath[#S.activeTimelinePath] or 'main'))
    local actorId = actor(referenceActorId) and referenceActorId or
        (actor(S.actorOrder[1]) and S.actorOrder[1] or '')
    local entry = actor(actorId)
    local cameraPose = cameraPoseOverride or evaluateCameraPose(eventTime) or S.cameraRig.base
    local positionOffset = {x = 0, y = 0, z = 0}
    local focusOffset = {x = 0, y = 0, z = 0}
    if entry then
        local actorPose, basis = Camera.actorPoseAt(
            actorId, eventTime, S.events, cameraEvaluationContext())
        local base = displayBase(entry)
        actorPose = actorPose or {x = base.x, y = base.y, z = base.z}
        basis = basis or eulerRotation(math.rad(base.rx), math.rad(base.ry), math.rad(base.rz))
        local positionDelta = {
            x = cameraPose.position.x - actorPose.x,
            y = cameraPose.position.y - actorPose.y,
            z = cameraPose.position.z - actorPose.z,
        }
        local focusDelta = {
            x = cameraPose.focus.x - actorPose.x,
            y = cameraPose.focus.y - actorPose.y,
            z = cameraPose.focus.z - actorPose.z,
        }
        positionOffset = Camera.inverseRotate(basis, positionDelta)
        focusOffset = Camera.inverseRotate(basis, focusDelta)
    end
    local transitionStart, transitionEnd = defaultCameraTransition(eventTimeline, eventTime)
    if transitionStartOverride then
        transitionStart = clamp(transitionStartOverride, 0, transitionEnd)
    end
    local event = {
        id = nextEventId(), timeline = eventTimeline, time = eventTime,
        action = 'camera', operation = 'transform',
        positionActor = actorId, lookAtActor = actorId, offsetSpace = 'actor',
        positionOffset = positionOffset, focusOffset = focusOffset,
        fieldOfView = cameraPose.fieldOfView or S.cameraRig.base.fieldOfView,
        transition = 'smooth', transitionStart = transitionStart,
        transitionEnd = transitionEnd,
    }
    table.insert(S.events, event)
    S.selectedEvent = #S.events
    sortEvents()
    S.modified = true
    seekAll(eventTime, false)
end

local function finishEventInTimeline(timeline)
    for _, event in ipairs(S.events) do
        if event.action == 'finish' and (event.timeline or 'main') == timeline then return event end
    end
    return nil
end

local function validateFinishEventEdits()
    local valid, key = Branches.validateFinishEvents(S.events)
    if not valid then setStatus(L(key), true) end
    return valid
end

local function addEventAtTime(time, target, timeline, transitionStartOverride)
    if S.selectedCamera then
        local eventTime = clamp(time or S.time, 0, projectDuration())
        local eventTimeline = timeline or (S.selectedEventTimeline ~= '*' and S.selectedEventTimeline or
            (S.activeTimelinePath[#S.activeTimelinePath] or 'main'))
        local finishEvent = finishEventInTimeline(eventTimeline)
        if finishEvent and eventTime >= (tonumber(finishEvent.time) or 0) - 1e-6 then
            setStatus(L('validation_event_after_finish'), true)
            return
        end
        addCameraEventAtTime(time, timeline, nil, target, transitionStartOverride)
        return
    end
    local eventTime = clamp(time or S.time, 0, projectDuration())
    local eventTimeline = timeline or (S.selectedEventTimeline ~= '*' and S.selectedEventTimeline or
        (S.activeTimelinePath[#S.activeTimelinePath] or 'main'))
    local finishEvent = finishEventInTimeline(eventTimeline)
    if finishEvent and eventTime >= (tonumber(finishEvent.time) or 0) - 1e-6 then
        setStatus(L('validation_event_after_finish'), true)
        return
    end
    local transitionStart, transitionEnd = defaultSmoothTransition(eventTimeline, eventTime)
    if transitionStartOverride then
        transitionStart = clamp(transitionStartOverride, 0, transitionEnd)
    end
    local event = {
        id = nextEventId(),
        timeline = eventTimeline,
        time = eventTime,
        target = actor(target) and target or S.selectedActor or S.actorOrder[1],
        action = 'transform',
        x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0, sx = 1, sy = 1, sz = 1,
        transition = 'smooth',
        transitionStart = transitionStart,
        transitionEnd = transitionEnd,
        clipKey = '',
    }
    table.insert(S.events, event)
    S.selectedEvent = #S.events
    sortEvents()
    S.modified = true
    seekAll(event.time, false)
    showEventHighlight(event)
end

local function addEvent()
    local selectedEvent = S.events[S.selectedEvent]
    local eventTime = S.time
    local target = actor(S.selectedActor) and S.selectedActor or S.actorOrder[1]
    local timeline = S.selectedEventTimeline ~= '*' and S.selectedEventTimeline or
        (S.activeTimelinePath[#S.activeTimelinePath] or 'main')
    local transitionStartOverride
    if selectedEvent then
        eventTime = eventEndTime(selectedEvent)
        if selectedEvent.action == 'camera' and selectedEvent.operation == 'effect' then
            eventTime = eventTime + (tonumber(selectedEvent.duration) or 0)
        end
        transitionStartOverride = eventTime + 0.001
        eventTime = transitionStartOverride + 0.2
        timeline = selectedEvent.timeline or 'main'

        local selectedTarget = actor(selectedEvent.target) and selectedEvent.target or nil
        if not selectedTarget and S.selectedCamera then
            selectedTarget = actor(selectedEvent.positionActor) and selectedEvent.positionActor or
                (actor(selectedEvent.lookAtActor) and selectedEvent.lookAtActor or nil)
        end
        target = selectedTarget or target
    else
        local timelineHasEvents = false
        for _, candidate in ipairs(S.events) do
            if (candidate.timeline or 'main') == timeline then
                timelineHasEvents = true
                break
            end
        end
        if not timelineHasEvents and timeline ~= 'main' then
            local path = Branches.pathTo(S.events, timeline)
            local parentTimeline = path and #path > 1 and path[#path - 1] or nil
            local parentEndTime
            if parentTimeline then
                for _, candidate in ipairs(S.events) do
                    if (candidate.timeline or 'main') == parentTimeline then
                        local candidateEndTime = eventEndTime(candidate)
                        if parentEndTime == nil or candidateEndTime > parentEndTime then
                            parentEndTime = candidateEndTime
                        end
                    end
                end
            end
            if parentEndTime ~= nil then
                transitionStartOverride = parentEndTime + 0.001
                eventTime = transitionStartOverride + 0.2
            end
        end
    end

    local finishEvent = finishEventInTimeline(timeline)
    if finishEvent and eventTime >= (tonumber(finishEvent.time) or 0) - 1e-6 then
        addEventAtTime(eventTime, target, timeline, transitionStartOverride)
        return
    end
    if eventTime > projectDuration() then
        S.timelineDuration = eventTime
    end
    addEventAtTime(eventTime, target, timeline, transitionStartOverride)
end

S.addInitialDistanceCondition = function()
    for index, existing in ipairs(S.events) do
        if existing.action == 'initial_distance' then
            table.remove(S.events, index)
            S.selectedEvent = 0
            S.selectedEventTimeline = '*'
            S.playing = false
            seekAll(0, false)
            S.initialDistanceVisual.dirty = true
            S.modified = true
            setStatus(L('initial_distance_removed'))
            return
        end
    end
    if #S.actorOrder < 2 then
        setStatus(L('initial_distance_needs_two_actors'), true)
        return
    end
    S.playing = false
    seekAll(0, false)
    local firstId, secondId = S.actorOrder[1], S.actorOrder[2]
    local first, second = actor(firstId), actor(secondId)
    local firstBase, secondBase = first.base, second.base
    local dx = (secondBase.x or 0) - (firstBase.x or 0)
    local dy = (secondBase.y or 0) - (firstBase.y or 0)
    local dz = (secondBase.z or 0) - (firstBase.z or 0)
    local initialDistance = math.sqrt(dx * dx + dy * dy + dz * dz)
    local axis = initialDistance > 1e-8 and
        {x = dx / initialDistance, y = dy / initialDistance, z = dz / initialDistance} or
        {x = 1, y = 0, z = 0}
    local function projectedRadius(entry)
        local width, height, depth
        if entry.object then
            local ok
            ok, width, height, depth = pcall(function() return entry.object:getAABB(true) end)
            if not ok or not width or not height or not depth or
                width <= 0 or height <= 0 or depth <= 0 then
                ok, width, height, depth = pcall(function() return entry.object:getSize(true) end)
            end
            if not ok then width, height, depth = nil, nil, nil end
        end
        local fallback = math.max(tonumber(entry.previewSize) or 40, 1)
        width, height, depth = math.max(width or fallback, 1),
            math.max(height or fallback, 1), math.max(depth or fallback, 1)
        return 0.5 * (math.abs(axis.x) * width + math.abs(axis.y) * height +
            math.abs(axis.z) * depth)
    end
    local boundaryDistance = projectedRadius(first) + projectedRadius(second)
    local minimumDistance = math.max(0, initialDistance - boundaryDistance)
    local eventId = 'initial_distance_event'
    if eventIdExists(eventId) then
        local suffix = 2
        repeat
            eventId = 'initial_distance_event_' .. suffix
            suffix = suffix + 1
        until not eventIdExists(eventId)
    end
    local event = {
        id = eventId,
        timeline = 'main',
        time = 0,
        action = 'initial_distance',
        actorA = firstId,
        actorB = secondId,
        minDistance = minimumDistance,
        maxDistance = initialDistance + boundaryDistance,
    }
    table.insert(S.events, 1, event)
    S.selectedEventTimeline = '*'
    S.selectedEvent = 1
    S.playing = false
    sortEvents()
    S.selectedEvent = 1
    selectEventContext(event)
    S.modified = true
    S.initialDistanceVisual.dirty = true
    seekAll(0, false)
    setStatus(L('initial_distance_added'))
end

local function addEventContextMenu(event, index, pending)
    if not tImGui.BeginPopupContextItem('iae_event_context_' .. tostring(index)) then return end
    local target = event.action ~= 'notify' and event.target or S.selectedActor or S.actorOrder[1]
    if event.action == 'transform' and Bezier.isTimed(event) then
        local start, finish = transitionRange(event, projectDuration())
        if tImGui.MenuItem(string.format(L('create_event_transition_start'), start)) then
            pending.time = start
            pending.target = target
            pending.timeline = event.timeline
            pending.camera = event.action == 'camera'
        end
        if tImGui.MenuItem(string.format(L('create_event_transition_end'), finish)) then
            pending.time = finish
            pending.target = target
            pending.timeline = event.timeline
            pending.camera = event.action == 'camera'
        end
    elseif tImGui.MenuItem(L('create_event_same_time')) then
        pending.time = event.time or 0
        pending.target = target
        pending.timeline = event.timeline
        pending.camera = event.action == 'camera'
    end
    tImGui.EndPopup()
end

local function removeSelectedEvent()
    if S.selectedEvent < 1 or S.selectedEvent > #S.events then return end
    if S.events[S.selectedEvent].action == 'camera' then
        S.cameraSnapshotChoices.dirty = true
    end
    table.remove(S.events, S.selectedEvent)
    S.selectedEvent = math.min(S.selectedEvent, #S.events)
    if S.events[S.selectedEvent] then selectEventContext(S.events[S.selectedEvent]) end
    S.modified = true
    seekAll(S.time, false)
    showEventHighlight(S.events[S.selectedEvent])
end

local function updatePlayback(delta)
    if not S.playing then return end
    local previousTime = S.time
    local nextTime = math.min(projectDuration(), S.time + math.max(delta or 0, 0))
    refreshActiveTimelinePath(nextTime)
    local finishTime
    for _, event in ipairs(S.events) do
        local eventTime = tonumber(event.time) or 0
        if event.action == 'finish' and eventIsActive(event) and
            eventTime >= previousTime - 1e-6 and eventTime <= nextTime + 1e-6 and
            (not finishTime or eventTime < finishTime) then
            finishTime = eventTime
        end
    end
    local reachedTimelineEnd = finishTime ~= nil
    S.time = finishTime or nextTime
    if S.time >= projectDuration() - 0.0001 then
        S.time = projectDuration()
        reachedTimelineEnd = true
    end
    refreshActiveTimelinePath(S.time)
    for _, event in ipairs(S.events) do
        local eventTime = event.time or 0
        if eventIsActive(event) and
            (event.action == 'play' or event.action == 'stop' or event.action == 'stop_all' or
                event.action == 'visibility') and
            eventTime > previousTime and eventTime <= S.time then
            applyEvent(event)
        end
    end
    resetOffsets()
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        local single = entry.runtimeSingle
        if single then
            local localTime = S.time - single.startTime
            if single.clip.kind == 'frame' and reachedTimelineEnd then
                -- Frame seeking pauses the animation. Apply the final frame first,
                -- then restore the asset playback mode when the project allows the
                -- clip to continue past the master timeline.
                seekClip(entry, single.clip, localTime, false)
                if S.continueClipsAfterTimeline and (single.clip.mode or 0) ~= 0 then
                    entry.object:setTypeAnim(single.clip.mode)
                end
            elseif not reachedTimelineEnd or not S.continueClipsAfterTimeline then
                seekClip(entry, single.clip, localTime, true)
            end
        end
        for _, active in pairs(entry.runtimeClips) do
            local localTime = S.time - active.startTime
            if not reachedTimelineEnd or not S.continueClipsAfterTimeline then
                seekClip(entry, active.clip, localTime, not reachedTimelineEnd or S.continueClipsAfterTimeline)
            end
        end
        local layer = entry.runtimeSkeletalLayer
        if layer then
            local localTime = S.time - layer.startTime
            if not reachedTimelineEnd or not S.continueClipsAfterTimeline then
                seekClip(entry, layer.clip, localTime,
                    not reachedTimelineEnd or S.continueClipsAfterTimeline, layer.playAs)
            end
        end
        local morph = entry.runtimeMorph
        if morph then
            local localTime = S.time - morph.startTime
            if not reachedTimelineEnd or not S.continueClipsAfterTimeline then
                seekClip(entry, morph.clip, localTime,
                    not reachedTimelineEnd or S.continueClipsAfterTimeline)
            end
        end
    end
    -- Apply interaction transforms after clip sampling. Some renderable
    -- animation operations update the selected frame/player state, so the
    -- final object transform must be the last write in the playback pass.
    for _, event in ipairs(S.events) do
        if eventIsActive(event) and event.action == 'transform' then
            applyEvent(event, transformProgress(event, S.time))
        end
    end
    for _, id in ipairs(S.actorOrder) do
        applyTransform(actor(id))
    end
    S.cameraPreviewDirty = true
    updateCameraRigPreview()
    if reachedTimelineEnd then S.playing = false end
    if not S.playing and not S.continueClipsAfterTimeline then seekAll(S.time, false) end
end

S.importAttachmentPreview = function(id)
    local path = mbm.openFile(S.projectPath or '', '*-attachment.lua')
    if not path then return end
    local loaded, exported = dpCall(function() return dofile(path) end)
    if not loaded then return end
    local valid, errorMessage = S.attachmentPreviewModule.validateExport(exported)
    if not valid then
        setStatus(string.format(L('attachment_export_invalid'), tostring(errorMessage)), true)
        return
    end
    local apiLoaded, attachmentApi = dpCall(function() return require 'attachments' end)
    if not apiLoaded then return end
    S.previewAttachmentApi = attachmentApi
    local preview = {
        sourceActor = id,
        modulePath = path,
        definition = cloneTable(exported.definition),
        targetMeshes = {},
    }
    for _, targetDefinition in ipairs(preview.definition.targets) do
        preview.targetMeshes[targetDefinition.name] = ''
    end
    S.previewAttachments[#S.previewAttachments + 1] = preview
    S.previewAttachmentRuntimes[preview] = {objects = {}, relations = {}}
    S.modified = true
    setStatus(L('attachment_export_imported'))
end

S.editAnimationAlias = function(entry, clipKey, widgetId)
    if not entry or type(clipKey) ~= 'string' or clipKey == '' then return end
    if type(entry.animationAliases) ~= 'table' then entry.animationAliases = {} end
    local currentAlias = entry.animationAliases[clipKey] or ''
    tImGui.SetNextItemWidth(210)
    local changed, nextAlias = tImGui.InputText(
        L('animation_alias') .. '##iae_animation_alias_' .. tostring(widgetId), currentAlias)
    tImGui.SameLine()
    tImGui.HelpMarker(L('animation_alias_help'))
    if changed then
        nextAlias = nextAlias:gsub('[%z\1-\31\127]', ''):match('^%s*(.-)%s*$')
        if nextAlias == '' then
            entry.animationAliases[clipKey] = nil
        else
            entry.animationAliases[clipKey] = nextAlias
        end
        S.modified = true
    end
end

S.showActorAttachmentPreviews = function(id, entry)
    tImGui.Separator()
    tImGui.Text(L('preview_attachments'))
    if entry.object then
        if tImGui.Button(L('import_attachment') .. '##iae_import_attachment_' .. id) then
            S.importAttachmentPreview(id)
        end
    else
        tImGui.TextWrapped(L('attachment_source_requires_mesh'))
    end
    local removeIndex
    for previewIndex, preview in ipairs(S.previewAttachments) do
        if preview.sourceActor == id then
            tImGui.Text(string.format(L('attachment_export'),
                tUtil.getShortName(preview.modulePath) or preview.modulePath))
            for targetIndex, targetDefinition in ipairs(preview.definition.targets) do
                tImGui.Text(string.format(L('attachment_target_binding'), targetDefinition.name))
                local targetPath = preview.targetMeshes[targetDefinition.name] or ''
                local targetLabel = targetPath ~= '' and tUtil.getShortName(targetPath) or
                    L('attachment_choose_target_mesh')
                if tImGui.Button(targetLabel .. '##iae_attachment_mesh_' .. id .. '_' ..
                        previewIndex .. '_' .. targetIndex) then
                    local path = mbm.openFile(targetPath ~= '' and targetPath or entry.path or '', '*.msh')
                    if path then
                        preview.targetMeshes[targetDefinition.name] = path
                        S.modified = true
                        if S.attachmentPreviewModule.isComplete(preview) and entry.object then
                            if S.rebuildAttachmentPreviews(id) then
                                setStatus(L('attachment_preview_ready'))
                            end
                        end
                    end
                end
            end
            tImGui.SameLine()
            if tImGui.Button(L('remove_attachment') .. '##iae_remove_attachment_' .. previewIndex) then
                removeIndex = previewIndex
            end
            if not S.attachmentPreviewModule.isComplete(preview) then
                tImGui.TextWrapped(L('attachment_targets_need_meshes'))
            end
        end
    end
    if removeIndex then
        local preview = table.remove(S.previewAttachments, removeIndex)
        S.attachmentPreviewModule.clear(S.previewAttachmentRuntimes[preview])
        S.previewAttachmentRuntimes[preview] = nil
        S.modified = true
    end
end

local function actorPanel(id)
    local entry = actor(id)
    if not entry then return end
    if tImGui.TreeNode(actorName(id, entry) .. '##' .. id) then
        local typeIndex = isPlaceholder(entry) and 2 or 1
        tImGui.SetNextItemWidth(230)
        local typeChanged, nextType = tImGui.Combo(L('actor_type') .. '##' .. id, typeIndex,
            {L('mesh_actor'), L('placeholder_actor')})
        if typeChanged then
            setActorKind(id, nextType == 2 and 'placeholder' or 'mesh')
            if isPlaceholder(entry) then ensurePlaceholderVisual(id, entry) end
            seekAll(S.time, false)
        end
        local wasAnchor = S.anchorActor == id
        local anchorChecked = tImGui.Checkbox(L('anchor') .. '##' .. id, wasAnchor)
        if anchorChecked and not wasAnchor then
            setAnchorActor(id)
            S.modified = true
        end
        local selectable = tImGui.Checkbox(L('selectable') .. '##' .. id, entry.selectable ~= false)
        if selectable ~= (entry.selectable ~= false) then
            entry.selectable = selectable
            if not selectable and S.selectedActor == id then
                S.selectedActor = nil
                hideGizmo()
            end
            S.modified = true
        end
        if isPlaceholder(entry) then
            tImGui.Text(L('placeholder_note'))
            tImGui.SetNextItemWidth(105)
            local sizeChanged, size = tImGui.InputFloat(L('placeholder_size') .. '##' .. id,
                entry.previewSize, 1)
            if sizeChanged then
                entry.previewSize = math.max(3, size)
                applyTransform(entry)
                S.modified = true
            end
        else
            local meshName = entry.path ~= '' and tUtil.getShortName(entry.path) or L('not_loaded')
            tImGui.Text(string.format(L('mesh_file'), meshName))
            if tImGui.Button(L('browse') .. '##' .. id) then openActorFile(id) end
        end
        if entry.bundle then
            local clips = clipList(entry)
            local names, current = {}, 1
            for index, clip in ipairs(clips) do
                names[index] = clip.label
                if clip.key == entry.clipKey then current = index end
            end
            tImGui.SetNextItemWidth(230)
            local clipChanged, clipIndex = tImGui.Combo(L('actor_animation') .. '##' .. id, current, names)
            if clipChanged then
                entry.clipKey = clips[clipIndex].key
                S.modified = true
                seekAll(S.time, false)
            end
            local selectedActorClip = clips[clipIndex]
            if selectedActorClip then
                S.editAnimationAlias(entry, selectedActorClip.key, 'actor_' .. id)
            end
            local clip = findClip(entry, entry.clipKey)
            tImGui.Text(string.format(L('duration'), clip.duration or 0))
            if #entry.weightProfiles > 1 then
                local profileIndex = 1
                for index, name in ipairs(entry.weightProfiles) do
                    if name == entry.weightProfile then profileIndex = index end
                end
                tImGui.SetNextItemWidth(230)
                local profileChanged, nextProfile = tImGui.Combo(
                    L('weight_profile') .. '##' .. id, profileIndex, entry.weightProfiles)
                if profileChanged then
                    local ok = applyActorWeightProfile(entry, entry.weightProfiles[nextProfile])
                    if ok then
                        S.modified = true
                        seekAll(S.time, false)
                    else
                        setStatus(L('weight_profile_apply_failed'), true)
                    end
                end
            end
        end
        S.showActorAttachmentPreviews(id, entry)
        local base = displayBase(entry)
        for _, field in ipairs({
            {'x', 'X'}, {'y', 'Y'}, {'z', 'Z'},
            {'rx', 'ROT X'}, {'ry', 'ROT Y'}, {'rz', 'ROT Z'},
        }) do
            tImGui.SetNextItemWidth(105)
            local changed, value = tImGui.InputFloat(field[2] .. '##base_' .. field[1] .. id,
                base[field[1]])
            if changed then
                if field[1] == 'rx' or field[1] == 'ry' or field[1] == 'rz' then
                    entry.rotationIntent = nil
                end
                local edited = editableBase(entry)
                edited[field[1]] = value
                applyTransform(entry)
                S.modified = true
            end
        end
        tImGui.TreePop()
    end
end

local CameraUi = {
    vectorFields = {'position', 'focus', 'up'},
    vectorAxes = {'x', 'y', 'z'},
    operations = {'capture', 'transform', 'restore', 'effect'},
    transitions = {'instant', 'smooth'},
    spaces = {'actor', 'anchor', 'world'},
    effects = {'shake', 'orbit360', 'spin360'},
    axes = {'up', 'forward'},
    labels = {language = nil},
}

local function cameraUiLabels()
    local language = tLang.getLanguage()
    if CameraUi.labels.language == language then return CameraUi.labels end
    CameraUi.labels = {
        language = language,
        operations = {L('camera_save_state'), L('camera_move'),
            L('camera_restore_state'), L('camera_effect')},
        transitions = {L('instant'), L('smooth')},
        spaces = {L('camera_space_actor'), L('camera_space_anchor'), L('camera_space_world')},
        effects = {L('camera_shake'), L('camera_orbit_360'), L('camera_spin_360')},
        axes = {L('camera_axis_up'), L('camera_axis_forward')},
        positionActor = L('camera_position_actor'),
        focusActor = L('camera_focus_actor'),
        positionOffset = L('camera_position_offset'),
        focusOffset = L('camera_focus_offset'),
    }
    return CameraUi.labels
end

local function markCameraEventChanged()
    S.modified = true
    S.cameraPreviewDirty = true
    S.cameraSnapshotChoices.dirty = true
    if not S.timelineDurationExplicit then
        S.timelineDuration = math.max(S.timelineDuration, maximumEventTime())
    end
    seekAll(S.time, false)
end

local function cameraEventProgress(event, time)
    if event.transition ~= 'smooth' then
        return time >= (tonumber(event.time) or 0) and 1 or 0
    end
    local start = tonumber(event.transitionStart) or tonumber(event.time) or 0
    local finish = tonumber(event.transitionEnd) or tonumber(event.time) or start
    if time < start then return 0 end
    if finish <= start then return time >= finish and 1 or 0 end
    local value = clamp((time - start) / (finish - start), 0, 1)
    return value * value * (3 - 2 * value)
end

local function cameraPoseAtEventStart(event)
    local eventIndex
    for index, candidate in ipairs(S.events) do
        if candidate == event then eventIndex = index; break end
    end
    if not eventIndex then return nil end
    local startTime = Camera.eventStartTime(event)
    local previousCameraEvents = {}
    for index, candidate in ipairs(S.events) do
        if candidate.action == 'camera' then
            local candidateStart = Camera.eventStartTime(candidate)
            if candidateStart < startTime or
                (candidateStart == startTime and index < eventIndex) then
                previousCameraEvents[#previousCameraEvents + 1] = candidate
            end
        end
    end
    return Camera.evaluate(S.cameraRig.base, previousCameraEvents,
        startTime, cameraEvaluationContext())
end

local function captureCameraTransformEvent(event)
    if not event or event.action ~= 'camera' or event.operation ~= 'transform' then
        setStatus(L('camera_capture_select_transform'), true)
        return
    end
    local pose = S.cameraPerspectivePose or S.cameraRig.preview
    if not pose then
        setStatus(L('camera_rig_missing'), true)
        return
    end
    local context = cameraEvaluationContext()
    local positionActorPose, positionActorRotation = Camera.actorPoseAt(
        event.positionActor, S.time, S.events, context)
    local focusActorPose = Camera.actorPoseAt(
        event.lookAtActor, S.time, S.events, context)
    if not positionActorPose or not focusActorPose then
        setStatus(L('camera_capture_actor_missing'), true)
        return
    end

    local startPose = cameraPoseAtEventStart(event)
    if not startPose then
        setStatus(L('camera_rig_missing'), true)
        return
    end
    local progress = cameraEventProgress(event, S.time)
    local targetPosition = cloneTable(pose.position)
    local targetFocus = cloneTable(pose.focus)
    if progress > 1e-6 then
        targetPosition = Camera.add(startPose.position,
            Camera.scale(Camera.subtract(pose.position, startPose.position), 1 / progress))
        targetFocus = Camera.add(startPose.focus,
            Camera.scale(Camera.subtract(pose.focus, startPose.focus), 1 / progress))
    end

    local basis = identityRotation()
    if event.offsetSpace == 'actor' then
        basis = positionActorRotation or basis
    elseif event.offsetSpace == 'anchor' then
        local _, anchorRotation = Camera.actorPoseAt(
            S.anchorActor, S.time, S.events, context)
        basis = anchorRotation or basis
    end
    event.positionOffset = Camera.inverseRotate(basis,
        Camera.subtract(targetPosition, positionActorPose))
    event.focusOffset = Camera.inverseRotate(basis,
        Camera.subtract(targetFocus, focusActorPose))
    S.cameraPerspectiveDirty = false
    markCameraEventChanged()
    setStatus(string.format(L('camera_transform_captured'), event.id or '', S.time))
end

local function cameraActorChoices()
    local choices = S.cameraActorChoices
    local language = tLang.getLanguage()
    if choices.dirty or choices.language ~= language then
        choices.ids = S.actorOrder
        choices.names = {}
        choices.indexById = {}
        for index, id in ipairs(S.actorOrder) do
            choices.names[index] = actorName(id, actor(id))
            choices.indexById[id] = index
        end
        choices.language = language
        choices.dirty = false
    end
    return choices.ids or S.actorOrder, choices.names or {}, choices.indexById or {}
end

local function cameraSnapshotChoices()
    local choices = S.cameraSnapshotChoices
    local language = tLang.getLanguage()
    if choices.dirty or choices.language ~= language then
        choices.values = {'initial'}
        choices.labels = {L('camera_initial_snapshot')}
        choices.indexByValue = {initial = 1}
        for _, event in ipairs(S.events) do
            if event.action == 'camera' and event.operation == 'capture' and
                event.snapshot and event.snapshot ~= '' then
                choices.values[#choices.values + 1] = event.snapshot
                choices.labels[#choices.labels + 1] = event.snapshot
                choices.indexByValue[event.snapshot] = #choices.values
            end
        end
        choices.language = language
        choices.dirty = false
    end
    return choices.values, choices.labels, choices.indexByValue
end

local function cameraActorField(event, field, label, tooltipKey)
    local ids, names, indexById = cameraActorChoices()
    local current = indexById[event[field]] or 1
    if #ids == 0 then tImGui.Text(L('add_actor_hint')); return end
    tImGui.SetNextItemWidth(230)
    local changed, nextIndex = tImGui.Combo(label, current, names)
    if tImGui.IsItemHovered(0) then
        tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 440, y = 360})
        tImGui.BeginTooltip()
        tImGui.TextWrapped(L(tooltipKey))
        tImGui.EndTooltip()
    end
    if changed then event[field] = ids[nextIndex]; markCameraEventChanged() end
end

local function cameraPointFields(event, field, label)
    event[field] = type(event[field]) == 'table' and event[field] or {x = 0, y = 0, z = 0}
    tImGui.Text(label)
    for _, axis in ipairs(CameraUi.vectorAxes) do
        tImGui.SetNextItemWidth(105)
        local changed, value = tImGui.InputFloat(
            string.upper(axis) .. '##iae_' .. field .. '_' .. axis, event[field][axis] or 0)
        if changed then
            event[field][axis] = value
            markCameraEventChanged()
        end
        if axis ~= 'z' then tImGui.SameLine() end
    end
end

local function cameraRigPanel()
    tImGui.Separator()
    tImGui.Text(L('selected_camera'))
    local base = S.cameraRig.base
    for _, field in ipairs(CameraUi.vectorFields) do
        tImGui.Text(L('camera_' .. field))
        local point = base[field]
        for _, axis in ipairs(CameraUi.vectorAxes) do
            tImGui.SetNextItemWidth(105)
            local changed, value = tImGui.InputFloat(
                string.upper(axis) .. '##iae_camera_' .. field .. '_' .. axis, point[axis])
            if changed then
                point[axis] = value
                S.cameraPreviewDirty = true
                S.modified = true
            end
            if axis ~= 'z' then tImGui.SameLine() end
        end
    end
    tImGui.SetNextItemWidth(150)
    local changed, value = tImGui.InputFloat(L('camera_fov'), base.fieldOfView)
    if changed then
        base.fieldOfView = clamp(value, 1, 178)
        S.cameraPreviewDirty = true
        S.modified = true
    end
    tImGui.TextWrapped(L('camera_rig_note'))
    if S.cameraPerspective then
        if #S.actorOrder > 0 then
            if tImGui.Button(L('camera_add_current_view_event'), {x = 330, y = 0}) then
                addCameraEventAtTime(S.time, nil,
                    S.cameraPerspectivePose or S.cameraRig.preview or S.cameraRig.base)
            end
            if tImGui.IsItemHovered(0) then
                tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 440, y = 360})
                tImGui.BeginTooltip()
                tImGui.TextWrapped(L('camera_add_current_view_event_help'))
                tImGui.EndTooltip()
            end
            local selectedEvent = S.events[S.selectedEvent]
            if selectedEvent and selectedEvent.action == 'camera' and
                selectedEvent.operation == 'transform' then
                local needsCapture = S.cameraPerspectiveDirty
                if needsCapture then
                    tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 1, b = 1, a = 1})
                    tImGui.PushStyleColor('ImGuiCol_Button', {r = 0.85, g = 0.45, b = 0.05, a = 1})
                    tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {r = 1, g = 0.60, b = 0.10, a = 1})
                end
                if tImGui.Button(L('camera_capture_transform'), {x = 250, y = 0}) then
                    captureCameraTransformEvent(selectedEvent)
                end
                if needsCapture then tImGui.PopStyleColor(3) end
                if tImGui.IsItemHovered(0) then
                    tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 440, y = 360})
                    tImGui.BeginTooltip()
                    tImGui.TextWrapped(L('camera_capture_transform_help'))
                    tImGui.EndTooltip()
                end
            else
                tImGui.TextWrapped(L('camera_capture_select_transform'))
            end
        else
            tImGui.TextWrapped(L('add_actor_hint'))
        end
        tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 1, b = 1, a = 1})
        tImGui.PushStyleColor('ImGuiCol_Button', {r = 0.82, g = 0.31, b = 0.04, a = 1})
        tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {r = 0.98, g = 0.42, b = 0.06, a = 1})
        tImGui.PushStyleColor('ImGuiCol_ButtonActive', {r = 0.66, g = 0.20, b = 0.02, a = 1})
    end
    local viewLabelKey = S.cameraPerspective and 'iae_camera_return_view' or 'iae_camera_view_rig'
    local viewLabel = tLang.L(viewLabelKey)
    if viewLabel == viewLabelKey then
        -- A debug launcher can resolve a language module from an older checkout.
        local portuguese = tLang.getLanguage() == 'pt_br'
        if S.cameraPerspective then
            viewLabel = portuguese and 'Voltar para a camera do editor' or 'Return to editor camera'
        else
            viewLabel = portuguese and 'Ver pela perspectiva da camera' or 'View through camera rig'
        end
    end
    local togglePerspective = tImGui.Button(viewLabel .. '##iae_camera_perspective')
    if S.cameraPerspective then tImGui.PopStyleColor(4) end
    if togglePerspective then
        S.cameraPerspective = not S.cameraPerspective
        S.cameraMove.forward, S.cameraMove.right = 0, 0
        S.gizmo.drag = nil
        S.cameraDrag = nil
        S.cameraPreviewDirty = true
        if S.cameraPerspective then
            S.cameraPerspectivePose = cloneTable(S.cameraRig.preview or S.cameraRig.base)
            S.cameraPerspectiveDirty = false
            hideGizmo()
            if S.cameraVisual.body then S.cameraVisual.body.visible = false end
            if S.cameraVisual.focus then S.cameraVisual.focus.visible = false end
            if S.cameraVisual.frustum then S.cameraVisual.frustum.visible = false end
            applyCameraRigPose(S.cameraPerspectivePose)
        else
            S.cameraPerspectivePose = nil
            S.cameraPerspectiveDirty = false
            applyCamera()
        end
    end
end

local function showActors()
    tUtil.setInitialWindowPositionLeft(S.windows.actors, 0, 20, 400, 420, 600)
    local opened = tImGui.Begin(S.windows.actors, true, 0)
    if opened then
        tImGui.Text(L('actors'))
        if tImGui.Button(L('add_actor')) then
            addActor()
        end
        if not S.cameraRig then
            tImGui.SameLine()
            if tImGui.Button(L('add_camera_rig')) then addCameraRig() end
        else
            local selected = tImGui.Selectable(
                L('camera_rig') .. '##iae_camera_rig', S.selectedCamera)
            if selected then
                S.selectedCamera = true
                S.selectedActor = nil
                S.selectedEvent = 0
                S.bezierOverlay.selectedPoint = -1
                S.gizmo.drag = nil
                hideGizmo()
            end
        end
        if #S.actorOrder == 0 then tImGui.TextWrapped(L('add_actor_hint')) end
        tImGui.Separator()
        for _, id in ipairs(S.actorOrder) do actorPanel(id) end
        if #S.actorOrder > 0 then
            tImGui.Separator()
            tImGui.TextWrapped(L('base_reference_auto'))
        end
        tImGui.TextWrapped(L('anchor_space_note'))
        if not S.cameraPerspective then
            local modeIndex = tImGui.RadioButton(L('move'), S.transformMode == 'move' and 1 or 2, 1)
            tImGui.SameLine()
            modeIndex = tImGui.RadioButton(L('rotate'), modeIndex, 2)
            if S.transformMode ~= (modeIndex == 2 and 'rotate' or 'move') then
                S.transformMode = modeIndex == 2 and 'rotate' or 'move'
                S.gizmo.drag = nil
            end
        end
        if S.selectedCamera and S.cameraRig then
            cameraRigPanel()
        elseif S.selectedActor and actor(S.selectedActor) then
            local selected = actor(S.selectedActor)
            tImGui.Separator()
            tImGui.Text(string.format('%s: %s', L('selected_actor'), actorName(S.selectedActor, selected)))
            local base = displayBase(selected)
            tImGui.SetNextItemWidth(105)
            local changed, value = tImGui.InputFloat('POS X##iae_selected_pos_x', base.x)
            if changed then local edited = editableBase(selected); edited.x = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat('POS Y##iae_selected_pos_y', base.y)
            if changed then local edited = editableBase(selected); edited.y = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat('POS Z##iae_selected_pos_z', base.z)
            if changed then local edited = editableBase(selected); edited.z = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat('ROT X##iae_selected_rot_x', base.rx)
            if changed then selected.rotationIntent = nil; local edited = editableBase(selected); edited.rx = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat('ROT Y##iae_selected_rot_y', base.ry)
            if changed then selected.rotationIntent = nil; local edited = editableBase(selected); edited.ry = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat('ROT Z##iae_selected_rot_z', base.rz)
            if changed then selected.rotationIntent = nil; local edited = editableBase(selected); edited.rz = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat(L('scale_x') .. '##iae_selected_scale_x', base.sx, 0.05)
            if changed then local edited = editableBase(selected); edited.sx = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat(L('scale_y') .. '##iae_selected_scale_y', base.sy, 0.05)
            if changed then local edited = editableBase(selected); edited.sy = value; applyTransform(selected); S.modified = true end
            tImGui.SetNextItemWidth(105)
            changed, value = tImGui.InputFloat(L('scale_z') .. '##iae_selected_scale_z', base.sz, 0.05)
            if changed then local edited = editableBase(selected); edited.sz = value; applyTransform(selected); S.modified = true end
            tImGui.TextWrapped(S.transformMode == 'move' and L('move_gizmo_help') or L('rotate_gizmo_help'))
            if math.abs(S.time) > 1e-6 then tImGui.TextWrapped(L('preview_transform_note')) end
        else
            tImGui.Text(L('select_actor_hint'))
        end
    end
    tImGui.End()
end

local function showCameraPanel()
    local screenWidth, screenHeight = mbm.getRealSizeScreen()
    local menuHeight = tImGui.GetMainMenuBarHeight()
    tUtil.setInitialWindowPositionLeft(S.windows.camera, 0, screenHeight - 380, 400, 420, 360)
    local opened = tImGui.Begin(S.windows.camera, true, 0)
    if opened then
        tImGui.Text(L('camera'))
        if S.cameraPerspective then
            tImGui.TextWrapped(L('camera_perspective_controls'))
        else
            if tUtil.drawOrbitGizmo(S.cameraOrbit, {size = 110}) then applyCamera() end
            tImGui.TextWrapped(L('camera_keyboard_controls'))
            if tImGui.Button(L('reset_camera')) then resetCamera() end
            local c = S.cameraOrbit
            local orbitAroundFocus = tImGui.Checkbox(
                L('camera_orbit_around_focus'), S.cameraOrbitAroundFocus)
            if orbitAroundFocus ~= S.cameraOrbitAroundFocus then
                S.cameraOrbitAroundFocus = orbitAroundFocus
            end
            if tImGui.IsItemHovered(0) then
                tImGui.BeginTooltip()
                tImGui.PushTextWrapPos(360)
                tImGui.Text(L('camera_orbit_around_focus_help'))
                tImGui.PopTextWrapPos()
                tImGui.EndTooltip()
            end
            local changed, value = tImGui.InputFloat(L('camera_distance'), c.distance)
            if changed then c.distance = math.max(80, value); applyCamera() end
            changed, value = tImGui.InputFloat('Focus X', c.fx)
            if changed then c.fx = value; applyCamera() end
            changed, value = tImGui.InputFloat('Focus Y', c.fy)
            if changed then c.fy = value; applyCamera() end
            changed, value = tImGui.InputFloat('Focus Z', c.fz)
            if changed then c.fz = value; applyCamera() end
        end
        local showOrigins = tImGui.Checkbox(L('show_origins'), S.showOrigins)
        if showOrigins ~= S.showOrigins then setOriginsVisible(showOrigins) end
        local showXZPlane = tImGui.Checkbox(L('show_xz_plane'), S.showXZPlane)
        if showXZPlane ~= S.showXZPlane then S.showXZPlane = showXZPlane end
    end
    tImGui.End()
end

local function showCameraEventEditor(event)
    local labels = cameraUiLabels()
    local operationIndex = 1
    for index, operation in ipairs(CameraUi.operations) do
        if event.operation == operation then operationIndex = index end
    end
    tImGui.SetNextItemWidth(230)
    local operationChanged, nextOperation = tImGui.Combo(
        L('camera_operation'), operationIndex, labels.operations)
    if operationChanged then
        event.operation = CameraUi.operations[nextOperation]
        event.time = S.time
        event.transition = 'instant'
        event.transitionStart = nil
        event.transitionEnd = nil
        if event.operation == 'capture' then
            event.snapshot = event.snapshot or ('camera_snapshot_' .. tostring(#S.events + 1))
        elseif event.operation == 'transform' then
            local actorId = S.actorOrder[1] or ''
            event.positionActor = event.positionActor or actorId
            event.lookAtActor = event.lookAtActor or actorId
            event.offsetSpace = event.offsetSpace or 'actor'
            event.positionOffset = event.positionOffset or {x = 0, y = 0, z = 0}
            event.focusOffset = event.focusOffset or {x = 0, y = 0, z = 0}
            event.fieldOfView = event.fieldOfView or S.cameraRig.base.fieldOfView
            event.hasFieldOfView = event.hasFieldOfView ~= false
            event.transition = 'smooth'
            event.transitionStart, event.transitionEnd = defaultCameraTransition(
                event.timeline or 'main', event.time, event)
        elseif event.operation == 'restore' then
            event.snapshot = event.snapshot or 'initial'
            event.transition = 'smooth'
            event.transitionStart, event.transitionEnd = defaultCameraTransition(
                event.timeline or 'main', event.time, event)
        else
            event.effect = event.effect or 'shake'
            event.duration = event.duration or
                math.min(0.5, math.max(0.01, projectDuration() - (event.time or S.time)))
            if type(event.restoreOnFinish) ~= 'boolean' then event.restoreOnFinish = true end
            event.amplitude = event.amplitude or 10
            event.frequency = event.frequency or 8
            event.axis = event.axis or 'up'
            event.centerActor = event.centerActor or S.actorOrder[1] or ''
        end
        S.modified = true
        S.cameraSnapshotChoices.dirty = true
        sortEvents()
        if not S.timelineDurationExplicit then
            S.timelineDuration = math.max(S.timelineDuration, maximumEventTime())
        end
        seekAll(S.time, false)
    end

    if event.operation == 'transform' or event.operation == 'restore' then
        local transitionIndex = event.transition == 'smooth' and 2 or 1
        tImGui.SetNextItemWidth(230)
        local transitionChanged, nextTransition = tImGui.Combo(
            L('transition'), transitionIndex, labels.transitions)
        if transitionChanged then
            event.transition = nextTransition == 2 and 'smooth' or 'instant'
            if event.transition == 'smooth' then
                event.transitionStart, event.transitionEnd = defaultCameraTransition(
                    event.timeline or 'main', event.time or S.time, event)
                event.time = event.transitionEnd
            else
                event.time = event.transitionEnd or event.time or S.time
                event.transitionStart = nil
                event.transitionEnd = nil
            end
            sortEvents()
            markCameraEventChanged()
        end
        if Camera.isTimed(event) then
            local start = tonumber(event.transitionStart) or event.time or S.time
            local finish = tonumber(event.transitionEnd) or event.time or S.time
            tImGui.SetNextItemWidth(250)
            local rangeChanged, range = tImGui.SliderFloat2(
                L(event.operation == 'transform' and 'camera_move_interval' or
                    'camera_restore_interval'), {start, finish}, 0, projectDuration())
            if rangeChanged then
                start = clamp(range[1], 0, projectDuration())
                finish = clamp(range[2], start, projectDuration())
                event.transitionStart = start
                event.transitionEnd = finish
                event.time = finish
                sortEvents()
                markCameraEventChanged()
            end
            tImGui.SameLine()
            tImGui.HelpMarker(L(event.operation == 'transform' and
                'camera_move_interval_help' or 'camera_restore_interval_help'))
            if event.operation == 'transform' or event.operation == 'restore' then
                local startLabel = event.operation == 'transform'
                    and 'camera_set_move_start' or 'camera_set_return_start'
                if tImGui.Button(L(startLabel), {x = 145, y = 0}) then
                    setTransitionEndpoint(event, 'start')
                end
                tImGui.SameLine()
                if tImGui.Button(L('camera_set_arrival'), {x = 105, y = 0}) then
                    setTransitionEndpoint(event, 'end')
                end
            end
        else
            tImGui.SetNextItemWidth(105)
            local changed, value = tImGui.InputFloat(L('event_time'), event.time or 0, 0.05)
            if changed then
                event.time = clamp(value, 0, projectDuration())
                sortEvents()
                markCameraEventChanged()
            end
            if tImGui.Button(L('set_event_time_current'), {x = 210, y = 0}) then
                event.time = S.time
                sortEvents()
                markCameraEventChanged()
            end
        end
    else
        tImGui.SetNextItemWidth(105)
        local changed, value = tImGui.InputFloat(L('event_time'), event.time or 0, 0.05)
        if changed then
            event.time = clamp(value, 0, projectDuration())
            sortEvents()
            markCameraEventChanged()
        end
        if tImGui.Button(L('set_event_time_current'), {x = 210, y = 0}) then
            event.time = S.time
            sortEvents()
            markCameraEventChanged()
        end
    end

    if event.operation == 'capture' then
        tImGui.TextWrapped(L('camera_save_state_help'))
        tImGui.SetNextItemWidth(230)
        local changed, value = tImGui.InputText(L('camera_snapshot'), event.snapshot or '')
        if changed then
            event.snapshot = value:gsub('[%z\1-\31\127]', '')
            markCameraEventChanged()
        end
        return
    end

    if event.operation == 'restore' then
        tImGui.TextWrapped(L('camera_restore_state_help'))
        local values, snapshotLabels, indexByValue = cameraSnapshotChoices()
        local current = indexByValue[event.snapshot or 'initial'] or 1
        tImGui.SetNextItemWidth(230)
        local changed, index = tImGui.Combo(L('camera_snapshot'), current, snapshotLabels)
        if changed then event.snapshot = values[index]; markCameraEventChanged() end
        return
    end

    if event.operation == 'transform' then
        tImGui.TextWrapped(L('camera_move_help'))
        cameraActorField(event, 'positionActor', labels.positionActor,
            'camera_position_actor_tooltip')
        cameraActorField(event, 'lookAtActor', labels.focusActor,
            'camera_focus_actor_tooltip')
        local spaceIndex = event.offsetSpace == 'anchor' and 2 or event.offsetSpace == 'world' and 3 or 1
        tImGui.SetNextItemWidth(230)
        local spaceChanged, nextSpace = tImGui.Combo(
            L('camera_offset_space'), spaceIndex, labels.spaces)
        if tImGui.IsItemHovered(0) then
            tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 440, y = 360})
            tImGui.BeginTooltip()
            tImGui.TextWrapped(L('camera_offset_space_tooltip'))
            tImGui.EndTooltip()
        end
        if spaceChanged then event.offsetSpace = CameraUi.spaces[nextSpace]; markCameraEventChanged() end
        cameraPointFields(event, 'positionOffset', labels.positionOffset)
        cameraPointFields(event, 'focusOffset', labels.focusOffset)
        local hasFov = event.hasFieldOfView ~= false
        local nextHasFov = tImGui.Checkbox(L('camera_change_fov'), hasFov)
        if nextHasFov ~= hasFov then
            event.hasFieldOfView = nextHasFov
            if nextHasFov then event.fieldOfView = event.fieldOfView or S.cameraRig.base.fieldOfView end
            markCameraEventChanged()
        end
        if event.hasFieldOfView ~= false then
            tImGui.SetNextItemWidth(150)
            local changed, value = tImGui.InputFloat(
                L('camera_fov'), event.fieldOfView or S.cameraRig.base.fieldOfView)
            if changed then
                event.fieldOfView = clamp(value, 1, 178)
                markCameraEventChanged()
            end
        else
            event.fieldOfView = nil
        end
        return
    end

    if event.operation == 'effect' then
        local effectIndex = event.effect == 'orbit360' and 2 or event.effect == 'spin360' and 3 or 1
        tImGui.SetNextItemWidth(230)
        local effectChanged, nextEffect = tImGui.Combo(
            L('camera_effect_type'), effectIndex, labels.effects)
        if effectChanged then event.effect = CameraUi.effects[nextEffect]; markCameraEventChanged() end
        tImGui.SetNextItemWidth(150)
        local changed, value = tImGui.InputFloat(
            L('camera_effect_duration'), event.duration or 0.5, 0.05)
        if changed then
            event.duration = clamp(value, 0.01, math.max(0.01, projectDuration() - (event.time or 0)))
            markCameraEventChanged()
        end
        local restoreOnFinish = event.restoreOnFinish ~= false
        local nextRestoreOnFinish = tImGui.Checkbox(
            L('camera_effect_restore_on_finish'), restoreOnFinish)
        if tImGui.IsItemHovered(0) then
            tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 440, y = 360})
            tImGui.BeginTooltip()
            tImGui.TextWrapped(L('camera_effect_restore_on_finish_tooltip'))
            tImGui.EndTooltip()
        end
        if nextRestoreOnFinish ~= restoreOnFinish then
            event.restoreOnFinish = nextRestoreOnFinish
            markCameraEventChanged()
        end
        if event.effect == 'shake' then
            tImGui.SetNextItemWidth(150)
            changed, value = tImGui.InputFloat(L('camera_shake_amplitude'), event.amplitude or 10)
            if changed then event.amplitude = math.max(0, value); markCameraEventChanged() end
            tImGui.SetNextItemWidth(150)
            changed, value = tImGui.InputFloat(L('camera_shake_frequency'), event.frequency or 8)
            if changed then event.frequency = math.max(0.01, value); markCameraEventChanged() end
        else
            if event.effect == 'orbit360' then
                local ids, names, indexById = cameraActorChoices()
                local current = indexById[event.centerActor] or 1
                if #ids > 0 then
                    tImGui.SetNextItemWidth(230)
                    local centerChanged, centerIndex = tImGui.Combo(
                        L('camera_center_actor'), current, names)
                    if centerChanged then event.centerActor = ids[centerIndex]; markCameraEventChanged() end
                end
            end
            local axisIndex = event.axis == 'forward' and 2 or 1
            tImGui.SetNextItemWidth(230)
            local axisChanged, nextAxis = tImGui.Combo(
                L('camera_effect_axis'), axisIndex, labels.axes)
            if axisChanged then event.axis = CameraUi.axes[nextAxis]; markCameraEventChanged() end
        end
    end
end

local function showEvents()
    local screenWidth, screenHeight = mbm.getRealSizeScreen()
    local menuHeight = tImGui.GetMainMenuBarHeight()
    local width, height = 460, screenHeight - menuHeight - 40
    tImGui.SetNextWindowPos({x = screenWidth - width, y = menuHeight + 20},
        tImGui.Flags('ImGuiCond_Once'))
    tImGui.SetNextWindowSize({x = width, y = height}, tImGui.Flags('ImGuiCond_Once'))
    local opened = tImGui.Begin(S.windows.events, true, 0)
    if opened then
        tImGui.Text(L('events'))
        local flowValues = {'*'}
        local flowLabels = {L('all_flows')}
        for _, timeline in ipairs(Branches.timelineNames(S.events)) do
            table.insert(flowValues, timeline)
            table.insert(flowLabels, timeline)
        end
        local flowIndex = 1
        for index, timeline in ipairs(flowValues) do
            if timeline == S.selectedEventTimeline then flowIndex = index end
        end
        tImGui.SetNextItemWidth(260)
        local flowChanged, nextFlow = tImGui.Combo(L('flow'), flowIndex, flowLabels)
        if flowChanged then
            S.selectedEventTimeline = flowValues[nextFlow]
            S.selectedEvent = 0
            S.playing = false
            seekAll(S.time, false)
        end
        local activePath = table.concat(S.activeTimelinePath, ' -> ')
        tImGui.Text(string.format(L('active_flow_path'), activePath))
        tImGui.Text(string.format(L('flow_selected'),
            S.selectedEventTimeline == '*' and L('all_flows') or S.selectedEventTimeline))
        if S.selectedEventTimeline ~= '*' then
            tImGui.TextWrapped(L('flow_preview_override'))
        end
        if tImGui.Button(L(S.selectedCamera and 'add_camera_event' or 'add_event')) then addEvent() end
        tImGui.SameLine()
        if tImGui.Button(L('remove_event')) then removeSelectedEvent() end
        tImGui.SameLine()
        local initialDistanceButton = 'initial_distance_condition'
        for _, candidate in ipairs(S.events) do
            if candidate.action == 'initial_distance' then
                initialDistanceButton = 'remove_initial_distance_condition'
                break
            end
        end
        if tImGui.Button(L(initialDistanceButton)) then S.addInitialDistanceCondition() end
        local pendingEvent = {}
        for index, event in ipairs(S.events) do
            if eventBelongsToSelectedTimeline(event) then
                if tImGui.Selectable(eventLabel(event, index), index == S.selectedEvent) then
                    S.selectedEvent = index
                    S.initialDistanceVisual.dirty = true
                    selectEventContext(event)
                    if S.selectedEventTimeline == '*' then
                        S.selectedEventTimeline = event.timeline or 'main'
                    end
                    S.bezierOverlay.selectedPoint = -1
                    S.bezierOverlay.signature = nil
                    S.playing = false
                    local eventTime = event.time or 0
                    if Bezier.isTimed(event) then
                        local _, transitionEnd = transitionRange(event, projectDuration())
                        eventTime = transitionEnd
                    end
                    seekAll(eventTime, false)
                    showEventHighlight(event)
                end
                addEventContextMenu(event, index, pendingEvent)
            end
        end
        if pendingEvent.time ~= nil then
            selectEventContext({action = pendingEvent.camera and 'camera' or 'transform'})
            addEventAtTime(pendingEvent.time, pendingEvent.target, pendingEvent.timeline)
        end
        local event = S.events[S.selectedEvent]
        if event then
            tImGui.Separator()
            tImGui.SetNextItemWidth(180)
            local idChanged, identifier = tImGui.InputText(L('event_id'), event.id or '')
            if idChanged then
                event.id = identifier:gsub('[%z\1-\31\127]', '')
                S.modified = true
                validateEventIds()
            end
            if event.action == 'initial_distance' then
                tImGui.Text(L('initial_distance_at_start'))
                tImGui.TextWrapped(L('initial_distance_drag_help'))
            else
                local timelineNames = Branches.timelineNames(S.events)
                local timelineNamesIndex = 1
                for index, name in ipairs(timelineNames) do
                    if name == (event.timeline or 'main') then timelineNamesIndex = index end
                end
                tImGui.SetNextItemWidth(210)
                local timelineChanged, nextTimeline = tImGui.Combo(
                    L('event_timeline'), timelineNamesIndex, timelineNames)
                if timelineChanged then
                    event.timeline = timelineNames[nextTimeline]
                    S.selectedEventTimeline = event.timeline
                    S.modified = true
                    validateFinishEventEdits()
                    seekAll(S.time, false)
                end
            end
            if event.action == 'initial_distance' then
                -- This precondition always runs at time zero on the main timeline.
            elseif event.action == 'camera' then
                -- Camera events edit their timing with their operation-specific controls below.
            elseif Bezier.isTimed(event) then
                local _, finish = transitionRange(event, projectDuration())
                tImGui.Text(string.format(L('transition_end_value'), finish))
                tImGui.SameLine()
                tImGui.HelpMarker(L('transition_end_help'))
            else
                tImGui.SetNextItemWidth(105)
                local c, value = tImGui.InputFloat(L('event_time'), event.time or 0, 0.05)
                tImGui.SameLine()
                tImGui.HelpMarker(L('event_time_help'))
                if c then event.time = clamp(value, 0, projectDuration()) end
                if c then
                    sortEvents()
                    S.modified = true
                    validateFinishEventEdits()
                    seekAll(S.time, false)
                end
                if tImGui.Button(L('set_event_time_current'), {x = 210, y = 0}) then
                    setEventTimeToTimeline(event)
                end
            end
            if event.action ~= 'notify' and event.action ~= 'finish' and event.action ~= 'conditional' and
                event.action ~= 'initial_distance' and
                event.action ~= 'camera' then
                local targetIds, targetNames, targetIndex = activeActorIds(), {}, 1
                for index, id in ipairs(targetIds) do
                    targetNames[index] = actorName(id, actor(id))
                    if event.target == id then targetIndex = index end
                end
                if #targetIds > 0 then
                    tImGui.SetNextItemWidth(210)
                    local targetChanged, nextTarget = tImGui.Combo(L('event_target'), targetIndex, targetNames)
                    if targetChanged then
                        event.target = targetIds[nextTarget]
                        event.weightProfile = nil
                        S.modified = true
                        showEventHighlight(event)
                    end
                end
            end
            if event.action ~= 'camera' and event.action ~= 'initial_distance' then
                tImGui.SetNextItemWidth(210)
                local actionIndex = event.action == 'play' and 2 or
                    event.action == 'stop' and 3 or event.action == 'stop_all' and 4 or
                    event.action == 'notify' and 5 or event.action == 'visibility' and 6 or
                    event.action == 'conditional' and 7 or event.action == 'finish' and 8 or 1
                local actionChanged, nextActionIndex = tImGui.Combo(
                    L('event_action'), actionIndex,
                    {L('transform'), L('play'), L('stop_animation'), L('stop_all_animation'),
                        L('notify_event'), L('visibility'), L('conditional_event'),
                        L('finish_interaction')})
                if actionChanged then
                event.action = nextActionIndex == 2 and 'play' or
                    nextActionIndex == 3 and 'stop' or
                    nextActionIndex == 4 and 'stop_all' or
                    nextActionIndex == 5 and 'notify' or
                    nextActionIndex == 6 and 'visibility' or
                    nextActionIndex == 7 and 'conditional' or
                    nextActionIndex == 8 and 'finish' or 'transform'
                if event.action == 'notify' then
                    event.target = nil
                    event.clipKey = ''
                    event.weightProfile = nil
                    event.transition = 'instant'
                    event.transitionStart = nil
                    event.transitionEnd = nil
                    event.duration = nil
                    event.bezier = nil
                elseif event.action == 'conditional' then
                    event.target = nil
                    event.clipKey = ''
                    event.playAs = nil
                    event.layerWeight = nil
                    event.weightProfile = nil
                    event.condition = event.condition or ''
                    local autoState = conditionalBranchAutoState(event)
                    if not event.onTrue or event.onTrue == '' then
                        event.onTrue = conditionalTimelineName(event, event.condition, '_true')
                        autoState.trueBranch = true
                    end
                    if not event.onFalse or event.onFalse == '' then
                        event.onFalse = conditionalTimelineName(event, event.condition, '_false')
                        autoState.falseBranch = true
                    end
                    event.transition = 'instant'
                    event.transitionStart = nil
                    event.transitionEnd = nil
                    event.duration = nil
                    event.bezier = nil
                elseif event.action == 'finish' then
                    event.target = nil
                    event.clipKey = ''
                    event.playAs = nil
                    event.layerWeight = nil
                    event.weightProfile = nil
                    event.condition = nil
                    event.onTrue = nil
                    event.onFalse = nil
                    event.visible = nil
                    event.transition = 'instant'
                    event.transitionStart = nil
                    event.transitionEnd = nil
                    event.duration = nil
                    event.bezier = nil
                elseif event.action == 'visibility' then
                    event.target = actor(event.target) and event.target or S.selectedActor or S.actorOrder[1]
                    event.visible = event.visible ~= false
                    event.clipKey = ''
                    event.weightProfile = nil
                    event.transition = 'instant'
                    event.transitionStart = nil
                    event.transitionEnd = nil
                    event.duration = nil
                    event.bezier = nil
                elseif event.action == 'stop_all' then
                    event.target = actor(event.target) and event.target or S.selectedActor or S.actorOrder[1]
                    event.clipKey = ''
                    event.playAs = nil
                    event.layerWeight = nil
                    event.weightProfile = nil
                    event.transition = 'instant'
                    event.transitionStart = nil
                    event.transitionEnd = nil
                    event.duration = nil
                    event.bezier = nil
                elseif not actor(event.target) then
                    event.target = S.selectedActor or S.actorOrder[1]
                end
                if event.action == 'play' or event.action == 'stop' then
                    event.playAs = event.playAs or 'base'
                    event.layerWeight = event.layerWeight or 1
                    if event.action == 'stop' then event.weightProfile = nil end
                else
                    event.playAs = nil
                    event.layerWeight = nil
                    event.weightProfile = nil
                end
                validateFinishEventEdits()
                S.modified = true
                seekAll(S.time, false)
                    showEventHighlight(event)
                end
            end
            if event.action == 'initial_distance' then
                tImGui.TextWrapped(L('initial_distance_help'))
                local actorIds = activeActorIds()
                local actorNames = {}
                local firstIndex, secondIds, secondNames, secondIndex = 1, {}, {}, 1
                for index, id in ipairs(actorIds) do
                    actorNames[index] = actorName(id, actor(id))
                    if event.actorA == id then firstIndex = index end
                end
                if #actorIds > 0 then
                    tImGui.SetNextItemWidth(230)
                    local firstChanged, nextFirst = tImGui.Combo(
                        L('initial_distance_actor_a'), firstIndex, actorNames)
                    if firstChanged then
                        event.actorA = actorIds[nextFirst]
                        if event.actorB == event.actorA then
                            for _, id in ipairs(actorIds) do
                                if id ~= event.actorA then event.actorB = id; break end
                            end
                        end
                        S.initialDistanceVisual.dirty = true
                        S.modified = true
                    end
                end
                for _, id in ipairs(actorIds) do
                    if id ~= event.actorA then
                        secondIds[#secondIds + 1] = id
                        secondNames[#secondNames + 1] = actorName(id, actor(id))
                        if event.actorB == id then secondIndex = #secondIds end
                    end
                end
                if #secondIds > 0 then
                    tImGui.SetNextItemWidth(230)
                    local secondChanged, nextSecond = tImGui.Combo(
                        L('initial_distance_actor_b'), secondIndex, secondNames)
                    if secondChanged then
                        event.actorB = secondIds[nextSecond]
                        S.initialDistanceVisual.dirty = true
                        S.modified = true
                    end
                else
                    tImGui.TextWrapped(L('initial_distance_needs_two_actors'))
                end
                tImGui.SetNextItemWidth(170)
                local minimumChanged, minimumValue = tImGui.InputFloat(
                    L('initial_distance_min'), event.minDistance or 0, 0.1, 0.1)
                if minimumChanged then
                    event.minDistance = math.max(0, minimumValue)
                    event.maxDistance = math.max(tonumber(event.maxDistance) or 0,
                        event.minDistance)
                    S.initialDistanceVisual.dirty = true
                    S.modified = true
                end
                tImGui.SetNextItemWidth(170)
                local maximumChanged, maximumValue = tImGui.InputFloat(
                    L('initial_distance_max'), event.maxDistance or 100, 0.1, 0.1)
                if maximumChanged then
                    event.maxDistance = math.max(event.minDistance or 0, maximumValue)
                    S.initialDistanceVisual.dirty = true
                    S.modified = true
                end
            elseif event.action == 'camera' then
                showCameraEventEditor(event)
            elseif event.action == 'conditional' then
                tImGui.SetNextItemWidth(210)
                local conditionChanged, conditionName = tImGui.InputText(
                    L('condition') .. '##iae_condition_name', event.condition or '')
                if conditionChanged then
                    local nextCondition = conditionName:gsub('[%z\1-\31\127]', '')
                    local autoState = conditionalBranchAutoState(event)
                    local previousCondition = event.condition or ''
                    local previousTrue = event.onTrue or ''
                    local previousFalse = event.onFalse or ''
                    local nextTrue = previousTrue
                    local nextFalse = previousFalse

                    local function renameAutomaticTimeline(previousTimeline, nextTimeline)
                        if previousTimeline == '' or nextTimeline == '' or
                            previousTimeline == nextTimeline then
                            return
                        end
                        for _, candidate in ipairs(S.events) do
                            if (candidate.timeline or 'main') == previousTimeline then
                                candidate.timeline = nextTimeline
                            end
                        end
                        if S.selectedEventTimeline == previousTimeline then
                            S.selectedEventTimeline = nextTimeline
                        end
                        for index, activeTimeline in ipairs(S.activeTimelinePath) do
                            if activeTimeline == previousTimeline then
                                S.activeTimelinePath[index] = nextTimeline
                            end
                        end
                        if S.activeTimelineSet[previousTimeline] then
                            S.activeTimelineSet[nextTimeline] = true
                            S.activeTimelineSet[previousTimeline] = nil
                        end
                        local selection = S.previewSelection
                        if selection.timeline == previousTimeline then
                            selection.timeline = nextTimeline
                        end
                        for index, selectedTimeline in ipairs(selection.path) do
                            if selectedTimeline == previousTimeline then
                                selection.path[index] = nextTimeline
                            end
                        end
                        local layout = selection.layout
                        if layout[previousTimeline] then
                            layout[nextTimeline] = layout[nextTimeline] or layout[previousTimeline]
                            layout[previousTimeline] = nil
                        end
                    end

                    if autoState.trueBranch then
                        nextTrue = conditionalTimelineName(event, nextCondition, '_true')
                        renameAutomaticTimeline(previousTrue, nextTrue)
                    end
                    if autoState.falseBranch then
                        nextFalse = conditionalTimelineName(event, nextCondition, '_false')
                        renameAutomaticTimeline(previousFalse, nextFalse)
                    end
                    if previousCondition ~= nextCondition and previousCondition ~= '' and
                        nextCondition ~= '' then
                        if S.conditions[nextCondition] == nil and S.conditions[previousCondition] ~= nil then
                            S.conditions[nextCondition] = S.conditions[previousCondition]
                        end
                        local previewConditions = S.previewSelection.conditions
                        if previewConditions[nextCondition] == nil and
                            previewConditions[previousCondition] ~= nil then
                            previewConditions[nextCondition] = previewConditions[previousCondition]
                        end
                    end
                    event.condition = nextCondition
                    event.onTrue = nextTrue
                    event.onFalse = nextFalse
                    S.modified = true
                    seekAll(S.time, false)
                end
                if event.condition and event.condition ~= '' then
                    local conditionValue = S.conditions[event.condition] == true
                    local conditionChangedValue = tImGui.Checkbox(
                        L('condition_value') .. '##iae_condition_value', conditionValue)
                    if conditionChangedValue ~= conditionValue then
                        S.conditions[event.condition] = conditionChangedValue
                        S.modified = true
                        seekAll(S.time, false)
                    end
                end
                tImGui.SetNextItemWidth(210)
                local trueChanged, trueTimeline = tImGui.InputText(
                    L('condition_true_timeline') .. '##iae_condition_true', event.onTrue or '')
                if trueChanged then
                    local nextTimeline = trueTimeline:gsub('[%z\1-\31\127]', '')
                    local autoState = conditionalBranchAutoState(event)
                    if nextTimeline ~= (event.onTrue or '') then autoState.trueBranch = false end
                    event.onTrue = nextTimeline
                    S.modified = true
                    seekAll(S.time, false)
                end
                tImGui.SetNextItemWidth(210)
                local falseChanged, falseTimeline = tImGui.InputText(
                    L('condition_false_timeline') .. '##iae_condition_false', event.onFalse or '')
                if falseChanged then
                    local nextTimeline = falseTimeline:gsub('[%z\1-\31\127]', '')
                    local autoState = conditionalBranchAutoState(event)
                    if nextTimeline ~= (event.onFalse or '') then autoState.falseBranch = false end
                    event.onFalse = nextTimeline
                    S.modified = true
                    seekAll(S.time, false)
                end
            elseif event.action == 'finish' then
                tImGui.TextWrapped(L('finish_interaction_help'))
            elseif event.action == 'play' or event.action == 'stop' then
                local target = actor(event.target)
                local clips, names, current = clipList(target), {}, 1
                for index, clip in ipairs(clips) do names[index] = clip.label; if clip.key == event.clipKey then current = index end end
                tImGui.SetNextItemWidth(230)
                local clipChanged, clipIndex = tImGui.Combo(L('event_animation'), current, names)
                if clipChanged then
                    event.clipKey = clips[clipIndex].key
                    if clips[clipIndex].kind ~= 'skeletal' then
                        event.playAs = 'base'
                        event.layerWeight = nil
                        event.weightProfile = nil
                    else
                        event.layerWeight = event.layerWeight or 1
                    end
                    S.modified = true
                    seekAll(S.time, false)
                end
                local selected = clips[clipIndex]
                if selected then
                    S.editAnimationAlias(target, selected.key,
                        'event_' .. tostring(S.selectedEvent))
                end
                if selected and selected.kind == 'skeletal' then
                    local mode = clipPlayAs(event, selected)
                    local modeIndex = mode == 'absolute' and 2 or mode == 'additive' and 3 or 1
                    tImGui.SetNextItemWidth(230)
                    local modeChanged, nextMode = tImGui.Combo(L('play_as'), modeIndex,
                        {L('play_as_base'), L('play_as_absolute'), L('play_as_additive')})
                    if modeChanged then
                        event.playAs = nextMode == 2 and 'absolute' or
                            nextMode == 3 and 'additive' or 'base'
                        S.modified = true
                        seekAll(S.time, false)
                    end
                    if event.action == 'play' and mode ~= 'base' then
                        local weight = clamp(tonumber(event.layerWeight) or 1, 0, 1)
                        local weightChanged, nextWeight = tImGui.SliderFloat(
                            L('layer_weight'), weight, 0, 1, '%.3f')
                        if weightChanged then
                            event.layerWeight = clamp(nextWeight, 0, 1)
                            S.modified = true
                            seekAll(S.time, false)
                        elseif event.layerWeight == nil then
                            event.layerWeight = weight
                        end
                    end
                    if event.action == 'play' then
                        local profileNames = target and target.weightProfiles or {'default'}
                        local profileOptions = {L('weight_profile_keep_current')}
                        for _, profileName in ipairs(profileNames) do
                            profileOptions[#profileOptions + 1] = profileName
                        end
                        local profileIndex = 1
                        if event.weightProfile then
                            for index, profileName in ipairs(profileNames) do
                                if profileName == event.weightProfile then profileIndex = index + 1 end
                            end
                        end
                        tImGui.SetNextItemWidth(230)
                        local profileChanged, nextProfile = tImGui.Combo(
                            L('weight_profile'), profileIndex, profileOptions)
                        if profileChanged then
                            event.weightProfile = nextProfile == 1 and nil or
                                profileNames[nextProfile - 1]
                            S.modified = true
                            seekAll(S.time, false)
                        end
                    end
                else
                    event.playAs = 'base'
                    event.layerWeight = nil
                    event.weightProfile = nil
                end
            elseif event.action == 'visibility' then
                local visible = tImGui.Checkbox(L('visible'), event.visible ~= false)
                if visible ~= (event.visible ~= false) then
                    event.visible = visible
                    S.modified = true
                    seekAll(S.time, false)
                end
            elseif event.action == 'transform' then
                tImGui.SetNextItemWidth(210)
                local currentTransition = event.transition == 'smooth' and 2 or
                    event.transition == 'bezier' and 3 or 1
                local transitionChanged, transitionIndex = tImGui.Combo(
                    L('transition'), currentTransition,
                    {L('instant'), L('smooth'), L('bezier')})
                if transitionChanged then
                    local previousTransition = event.transition
                    event.transition = transitionIndex == 2 and 'smooth' or
                        transitionIndex == 3 and 'bezier' or 'instant'
                    if Bezier.isTimed(event) then
                        local minimum, maximum = transitionBounds(event, projectDuration())
                        local start = clamp(event.time or S.time, minimum, maximum)
                        local finish = math.min(maximum, start + 0.2)
                        event.transitionStart = start
                        event.transitionEnd = finish
                        event.time = finish
                        event.duration = nil
                        if event.transition == 'bezier' and previousTransition ~= 'bezier' then
                            Bezier.initialize(event, actor(event.target))
                        else
                            Bezier.ensure(event)
                        end
                    else
                        event.time = select(2, transitionRange(event, projectDuration()))
                        event.transitionStart = nil
                        event.transitionEnd = nil
                        event.duration = nil
                        event.bezier = nil
                    end
                    sortEvents()
                    S.bezierOverlay.selectedPoint = -1
                    S.bezierOverlay.signature = nil
                    S.modified = true
                    seekAll(S.time, false)
                end
                if Bezier.isTimed(event) then
                    local start, finish = transitionRange(event, projectDuration())
                    local minimum, maximum = transitionBounds(event, projectDuration())
                    tImGui.SetNextItemWidth(210)
                    local rangeChanged, range = tImGui.SliderFloat2(
                        L('transition_interval'), {start, finish}, minimum, maximum)
                    tImGui.SameLine()
                    tImGui.HelpMarker(L('transition_interval_help'))
                    if rangeChanged then
                        start = clamp(range[1], minimum, maximum)
                        finish = clamp(range[2], start, maximum)
                        event.transitionStart = start
                        event.transitionEnd = finish
                        event.time = finish
                        event.duration = nil
                        sortEvents()
                        S.modified = true
                        seekAll(S.time, false)
                    end
                    if tImGui.Button(L('set_transition_start'), {x = 105, y = 0}) then
                        setTransitionEndpoint(event, 'start')
                    end
                    tImGui.SameLine()
                    if tImGui.Button(L('set_transition_end'), {x = 105, y = 0}) then
                        setTransitionEndpoint(event, 'end')
                    end
                    if event.transition == 'bezier' then
                        Bezier.ensure(event)
                        tImGui.Separator()
                        tImGui.Text(L('bezier_controls'))
                        tImGui.TextWrapped(L('bezier_controls_help'))
                        for index, pointName in ipairs({'p1', 'p2'}) do
                            local point = event.bezier[pointName]
                            tImGui.Text(string.format(L('bezier_point'), index))
                            for _, axis in ipairs({'x', 'y', 'z'}) do
                                tImGui.SetNextItemWidth(105)
                                local changed, value = tImGui.InputFloat(
                                    string.upper(axis) .. '##iae_bezier_' .. pointName .. '_' .. axis,
                                    point[axis] or 0)
                                if changed then
                                    point[axis] = value
                                    S.bezierOverlay.signature = nil
                                    S.modified = true
                                    seekAll(S.time, false)
                                end
                                if axis ~= 'z' then tImGui.SameLine() end
                            end
                        end
                    end
                end
                local fields = {{'x', L('offset_x'), 0}, {'y', L('offset_y'), 0}, {'z', L('offset_z'), 0},
                    {'rx', L('offset_rx'), 0}, {'ry', L('offset_ry'), 0}, {'rz', L('offset_rz'), 0},
                    {'sx', L('scale_x'), 1, 0.05}, {'sy', L('scale_y'), 1, 0.05},
                    {'sz', L('scale_z'), 1, 0.05}}
                for _, field in ipairs(fields) do
                    tImGui.SetNextItemWidth(105)
                    local changed, value
                    if field[4] then
                        changed, value = tImGui.InputFloat(field[2], event[field[1]] or field[3], field[4])
                    else
                        changed, value = tImGui.InputFloat(field[2], event[field[1]] or field[3])
                    end
                    if changed then event[field[1]] = value; S.modified = true; seekAll(S.time, false) end
                end
            end
        end
        if not event or event.action == 'transform' then
            tImGui.Separator()
            local needsCapture = transformCaptureNeedsAttention(event)
            if needsCapture then
                tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 1, b = 1, a = 1})
                tImGui.PushStyleColor('ImGuiCol_Button', {r = 0.85, g = 0.45, b = 0.05, a = 1})
                tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {r = 1, g = 0.60, b = 0.10, a = 1})
            end
            if tImGui.Button(L('capture_transform')) then captureTransformEvent() end
            if needsCapture then tImGui.PopStyleColor(3) end
        end
        tImGui.Separator()
        if S.eventDiagnosticPending then
            tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 1, b = 1, a = 1})
            tImGui.PushStyleColor('ImGuiCol_Button', {r = 0.85, g = 0.45, b = 0.05, a = 1})
            tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {r = 1, g = 0.60, b = 0.10, a = 1})
        end
        local diagnosePressed = tImGui.Button(L('diagnose_events'))
        if S.eventDiagnosticPending then tImGui.PopStyleColor(3) end
        if tImGui.IsItemHovered(0) then
            tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 460, y = 360})
            tImGui.BeginTooltip()
            tImGui.TextWrapped(L('diagnose_events_hint'))
            tImGui.EndTooltip()
        end
        if diagnosePressed then diagnoseEventFlows() end
        if S.eventDiagnostic then
            if S.eventDiagnosticWarning then
                tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 0.68, b = 0.16, a = 1})
            end
            tImGui.TextWrapped(S.eventDiagnostic)
            if S.eventDiagnosticWarning then tImGui.PopStyleColor(1) end
            if S.eventDiagnosticRepair then
                if tImGui.Button(L('repair_event_times')) then
                    S.repairEventFlowTimes()
                end
                if tImGui.IsItemHovered(0) then
                    tImGui.SetNextWindowSizeConstraints({x = 280, y = 0}, {x = 460, y = 360})
                    tImGui.BeginTooltip()
                    tImGui.TextWrapped(L('repair_event_times_help'))
                    tImGui.EndTooltip()
                end
            end
        end
    end
    tImGui.End()
end

local function showTimeline()
    tUtil.setInitialWindowPositionDown(S.windows.timeline, 420, 0.16, 480)
    local opened = tImGui.Begin(S.windows.timeline, true, 0)
    if opened then
        local maxTime = projectDuration()
        tImGui.SetNextItemWidth(120)
        local durationChanged, durationValue = tImGui.InputFloat(
            L('timeline_duration'), S.timelineDuration, 0.05)
        if durationChanged then
            setTimelineDuration(durationValue)
            S.modified = true
            maxTime = projectDuration()
            seekAll(S.time, false)
        end
        tImGui.SameLine()
        local continueClips = tImGui.Checkbox(
            L('continue_clips_after_timeline'), S.continueClipsAfterTimeline)
        if continueClips ~= S.continueClipsAfterTimeline then
            S.continueClipsAfterTimeline = continueClips
            S.modified = true
        end
        local changed, value = tImGui.SliderFloat(L('time'), S.time, 0, maxTime)
        if changed then pausePlayback(); seekAll(value, false) end
        tImGui.Text(string.format(L('timeline_status'), S.time, maxTime))
        if tImGui.Button(L('play')) then playPlayback() end
        tImGui.SameLine()
        if tImGui.Button(L('pause')) then pausePlayback() end
        tImGui.SameLine()
        if tImGui.Button(L('restart')) then resetPlayback() end
        tImGui.SameLine()
        if tImGui.Button(L('step_back')) then pausePlayback(); seekAll(math.max(0, S.time - 1 / 30), false) end
        tImGui.SameLine()
        if tImGui.Button(L('step')) then pausePlayback(); seekAll(math.min(maxTime, S.time + 1 / 30), false) end
    end
    tImGui.End()
end

local function showMainMenu()
    if not tImGui.BeginMainMenuBar() then return end
    if tImGui.BeginMenu(L('file')) then
        if tImGui.MenuItem(L('load_project')) then loadProject() end
        if tImGui.MenuItem(L('save_project')) then saveProject() end
        if tImGui.MenuItem(L('save_project_as')) then saveProjectAs() end
        if tImGui.MenuItem(L('export')) then exportSpec() end
        tImGui.Separator()
        if tImGui.MenuItem(L('quit')) then mbm.quit() end
        tImGui.EndMenu()
    end
    if tImGui.BeginMenu(L('run')) then
        if tImGui.MenuItem(L('run_preview'), 'F5') then runPreview() end
        if tImGui.MenuItem(L('save_preview_as')) then savePreviewAs() end
        tImGui.EndMenu()
    end
    if tImGui.BeginMenu(L('options')) then
        if tImGui.MenuItem(L('english')) then
            tLang.setLanguage('en')
            refreshWindowTitles()
            S.modified = true
        end
        if tImGui.MenuItem(L('portuguese')) then
            tLang.setLanguage('pt_br')
            refreshWindowTitles()
            S.modified = true
        end
        tImGui.EndMenu()
    end
    tImGui.EndMainMenuBar()
end

function onInitScene()
    refreshWindowTitles()
    S.camera = mbm.getCamera('3d')
    S.camera:setFar(9999999)
    applyCamera()
    createXZPlane()
    createOriginLines()
    tUtil.bRightSide = false
    tUtil.showMessage(L('welcome'), 13.5)
end

function onLoop(delta)
    updatePlayback(delta)
    if not S.control and not tImGui.GetWantCaptureKeyboard() and
        (S.cameraMove.forward ~= 0 or S.cameraMove.right ~= 0) then
        local pose, view
        if S.cameraPerspective then
            if S.cameraRig then
                pose = S.cameraPerspectivePose or S.cameraRig.preview
                if pose then view = Camera.subtract(pose.focus, pose.position) end
            end
        else
            local cameraX, cameraY, cameraZ = cameraPosition()
            view = Camera.subtract(
                {x = S.cameraOrbit.fx, y = S.cameraOrbit.fy, z = S.cameraOrbit.fz},
                {x = cameraX, y = cameraY, z = cameraZ})
        end
        if view then
            local forward = Camera.normalize(view, {x = 0, y = 0, z = 1})
            local up = pose and pose.up or {x = 0, y = 1, z = 0}
            -- The engine uses a left-handed view basis: screen-right is cross(up, forward).
            local right = Camera.normalize(Camera.cross(up, forward),
                {x = 1, y = 0, z = 0})
            local movement = Camera.add(Camera.scale(forward, S.cameraMove.forward),
                Camera.scale(right, S.cameraMove.right))
            local movementLength = math.sqrt(Camera.dot(movement, movement))
            if movementLength > 1e-6 then
                local distance = math.sqrt(Camera.dot(view, view))
                local speed = math.max(30, distance * 0.5) * math.max(delta or 0, 0)
                movement = Camera.scale(movement, speed / movementLength)
                if pose then
                    pose.position = Camera.add(pose.position, movement)
                    pose.focus = Camera.add(pose.focus, movement)
                    S.cameraPerspectivePose = pose
                    S.cameraPerspectiveDirty = true
                    applyCameraRigPose(pose)
                else
                    S.cameraOrbit.fx = S.cameraOrbit.fx + movement.x
                    S.cameraOrbit.fy = S.cameraOrbit.fy + movement.y
                    S.cameraOrbit.fz = S.cameraOrbit.fz + movement.z
                    applyCamera()
                end
            end
        end
    end
    showMainMenu()
    showActors()
    showCameraPanel()
    showEvents()
    updateCameraRigPreview()
    showPreviewSelectionWindow()
    showTimeline()
    updateBezierOverlay()
    S.updateInitialDistanceVisual()
    updateGizmo()
    updateEventHighlight(delta)
    updateXZPlane()
    tUtil.showOverlayMessage()
end

function onKeyDown(key)
    if key == mbm.getKeyCode('F5') then
        runPreview()
        return
    end
    if key == mbm.getKeyCode('ESC') then
        if S.cameraPerspective then
            S.cameraPerspective = false
            S.cameraPerspectivePose = nil
            S.cameraPerspectiveDirty = false
            applyCamera()
            S.cameraPreviewDirty = true
        end
        S.cameraMove.forward, S.cameraMove.right = 0, 0
        S.selectedActor = nil
        S.selectedCamera = false
        S.gizmo.drag = nil
        S.cameraDrag = nil
        hideGizmo()
        return
    end
    if key == mbm.getKeyCode('control') then S.control = true; return end
    if not S.control and not tImGui.GetWantCaptureKeyboard() then
        if key == mbm.getKeyCode('W') then S.cameraMove.forward = 1; return end
        if key == mbm.getKeyCode('S') then S.cameraMove.forward = -1; return end
        if key == mbm.getKeyCode('A') then S.cameraMove.right = -1; return end
        if key == mbm.getKeyCode('D') then S.cameraMove.right = 1; return end
    end
    if not S.control then return end
    if key == mbm.getKeyCode('S') then saveProject()
    elseif key == mbm.getKeyCode('O') then loadProject()
    elseif key == mbm.getKeyCode('Q') then mbm.quit() end
end

function onKeyUp(key)
    if key == mbm.getKeyCode('control') then S.control = false end
    if key == mbm.getKeyCode('W') or key == mbm.getKeyCode('S') then
        S.cameraMove.forward = 0
    elseif key == mbm.getKeyCode('A') or key == mbm.getKeyCode('D') then
        S.cameraMove.right = 0
    end
end

function onTouchZoom(zoom)
    if not tImGui.GetWantCaptureMouse() then
        if S.cameraPerspective and S.cameraRig then
            local pose = S.cameraPerspectivePose or S.cameraRig.preview
            if not pose then return end
            local view = Camera.normalize(Camera.subtract(pose.focus, pose.position),
                {x = 0, y = 0, z = 1})
            local offset = Camera.subtract(pose.focus, pose.position)
            local distance = math.sqrt(Camera.dot(offset, offset))
            local amount = math.max(5, distance * 0.05)
            local nextDistance = math.max(1, distance - zoom * amount)
            pose.position = Camera.subtract(pose.focus, Camera.scale(view, nextDistance))
            S.cameraPerspectivePose = pose
            if math.abs(zoom) > 1e-6 then S.cameraPerspectiveDirty = true end
            applyCameraRigPose(pose)
        else
            S.cameraOrbit.distance = math.max(80, S.cameraOrbit.distance - zoom * 40)
            applyCamera()
        end
    end
end

function onTouchDown(key, x, y)
    S.mouse.x, S.mouse.y = x, y
    if key == 0 then S.mouse.left = true end
    if key == 1 then S.mouse.right = true end
    beginViewportInteraction(key, x, y)
end

function onTouchMove(key, x, y)
    S.mouse.x, S.mouse.y = x, y
    updateViewportInteraction(x, y)
end

function onTouchUp(key, x, y)
    S.mouse.x, S.mouse.y = x, y
    if key == 0 then S.mouse.left = false end
    if key == 1 then S.mouse.right = false end
    endViewportInteraction(key)
end

function onFinalizeScene()
    for _, preview in ipairs(S.previewAttachments) do
        S.attachmentPreviewModule.clear(S.previewAttachmentRuntimes[preview])
    end
    S.previewAttachments = {}
    S.previewAttachmentRuntimes = {}
    S.previewAttachmentApi = nil
    hideEventHighlight()
    if S.eventHighlight.shape then S.eventHighlight.shape:destroy(); S.eventHighlight.shape = nil end
    if S.eventHighlight.line then S.eventHighlight.line:destroy(); S.eventHighlight.line = nil end
    if S.bezierOverlay.curve then S.bezierOverlay.curve:destroy(); S.bezierOverlay.curve = nil end
    for _, object in ipairs(S.bezierOverlay.guides) do
        if object then object:destroy() end
    end
    for index = 0, 3 do
        local object = S.bezierOverlay.pointObjects[index]
        if object then object:destroy() end
    end
    if S.xzPlane then S.xzPlane:destroy(); S.xzPlane = nil end
    for _, object in pairs(S.originLines) do
        if object then object:destroy() end
    end
    for _, object in pairs(S.gizmo.axes) do
        if object then object:destroy() end
    end
    for _, object in pairs(S.gizmo.rings) do
        if object then object:destroy() end
    end
    if S.cameraVisual.body then S.cameraVisual.body:destroy(); S.cameraVisual.body = nil end
    if S.cameraVisual.focus then S.cameraVisual.focus:destroy(); S.cameraVisual.focus = nil end
    if S.cameraVisual.frustum then S.cameraVisual.frustum:destroy(); S.cameraVisual.frustum = nil end
    S.cameraVisual.hasGeometry = false
    for _, id in ipairs(S.actorOrder) do
        local entry = actor(id)
        if entry.object then entry.object:destroy(); entry.object = nil end
        destroyActorPreview(entry)
    end
end
