--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of the software and associated           |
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

   Mesh Frame Editor

   Project shell for authoring one mesh with frames, subsets, primitives, UVs,
   normals and direct viewport operations.

   More info at: https://mbm-documentation.readthedocs.io/en/latest/editors.html
]]--

tImGui = require 'ImGui'
tUtil = require 'editor_utils'

local Model = require 'mesh_frame_model'
local History = require 'mesh_frame_history'
local ProjectIO = require 'mesh_frame_io'
local Operations = require 'mesh_frame_operations'
local FrameGizmo = require 'mesh_frame_gizmo'
local NormalOps = require 'mesh_frame_normals'
local NormalVisual = require 'mesh_frame_normal_visual'
local PrimitiveOps = require 'mesh_frame_primitives'
local PrimitiveGizmo = require 'mesh_debug_transform_gizmo'
local UVOps = require 'mesh_frame_uv'
local UVPreview = require 'mesh_frame_uv_preview'
local TextureOps = require 'mesh_frame_textures'
local Material = require 'mesh_frame_material'
local MeshTransform = require 'mesh_debug_transform'
RenderBoundsSave = require 'render_bounds_save'
local BinaryImport = {}
BinaryImport.Boundaries = require 'mesh_frame_boundaries'
BinaryImport.Capture = require 'mesh_frame_capture'
BinaryImport.Slice = require 'mesh_frame_slice'
BinaryImport.SlicePreview = require 'mesh_frame_slice_preview'
BinaryImport.CaptureWire = require 'mesh_debug_capture_wireframe'
BinaryImport.MeshInfo = require 'mesh_frame_info'
local State

local function instanceSubset(instance)
    if not instance then return nil end
    return Model.destinationSubset(instance)
end

local function instanceFrame(instance)
    if not instance then return nil end
    return Model.destinationFrame(instance)
end

local function instanceOrder(instance)
    if not instance then return 0 end
    local destination = Model.ensureDestination(instance)
    return Model.subsetOrder(destination and destination.subset)
end

local function instanceVisible(instance)
    return instance and instance.visible ~= false
end

local function instanceRemoved(instance)
    return instance and instance.removed == true
end

local function instanceRenderable(instance)
    return instanceVisible(instance) and not instanceRemoved(instance)
end

local function primitiveInstance(instance)
    return instance and instance.origin and instance.origin.group == 'primitive'
end

local function instanceViewportRenderable(instance)
    return instanceRenderable(instance) and State.project and
        tonumber(instanceFrame(instance)) == tonumber(State.project.selectedFrame)
end

local camera3d
local axisX
local axisY
local axisZ
local previewObjects = {}
local rebuildPrimitiveDraftPreview
local rebuildPrimitivePointHandles

-- pcall wrapper that prints the error on failure, then returns all values normally
local function setStatus(message, warning)
    State.status = tostring(message or '')
    if warning then tUtil.showMessageWarn(State.status, 6) else tUtil.showMessage(State.status, 6) end
end

local function setWarningStatus(message)
    setStatus(message, true)
    print('[mesh_frame_editor] ' .. State.status)
end

local function dpCall(fn, ...)
    local result = table.pack(pcall(fn, ...))
    if not result[1] then
        setStatus(result[2], true)
        print('[mesh_frame_editor] ' .. State.status)
    end
    return table.unpack(result, 1, result.n)
end

local function ensurePrimitivePreviewTexture()
    local textureName = State.primitivePreviewTextureName
    if textureName and mbm.existTexture(textureName) then
        return textureName
    end

    local width, height, channels = 128, 128, 3
    local pixels = {}
    local twoPi = math.pi * 2
    for y = 0, height - 1 do
        local v = y / (height - 1)
        for x = 0, width - 1 do
            local u = x / (width - 1)
            local broadBand = 0.5 + 0.5 * math.sin((u * 1.5 + v * 0.8) * twoPi)
            local fineBand = 0.5 + 0.5 * math.sin((u * 7.0 - v * 5.0) * twoPi)
            local checker = ((math.floor(u * 8) + math.floor(v * 8)) % 2 == 0) and 1 or -1
            local value = 0.48 + 0.14 * (1 - v) + 0.045 * broadBand +
                0.018 * fineBand + 0.012 * checker
            value = math.max(0, math.min(1, value))
            pixels[#pixels + 1] = math.floor(value * 255 + 0.5)
            pixels[#pixels + 1] = math.floor(value * 247 + 0.5)
            pixels[#pixels + 1] = math.floor(value * 232 + 0.5)
        end
    end

    local created, textureName = dpCall(function()
        return mbm.createTexture(pixels, width, height, channels, 'mesh_frame_primitive_clay_preview')
    end)
    if created and type(textureName) == 'string' and textureName ~= '' then
        State.primitivePreviewTextureName = textureName
        return textureName
    end
    print('[mesh_frame_editor] could not create primitive preview texture')
    return nil
end

local function L(key)
    return tLang.L(key)
end

local function debugLog(...)
    if State and State.debug then print(...) end
end

local function showTooltip(text)
    if not tImGui.IsItemHovered(0) then return end
    if tImGui.BeginTooltip() then
        tImGui.PushTextWrapPos(420)
        tImGui.Text(text)
        tImGui.PopTextWrapPos()
        tImGui.EndTooltip()
    end
end

local function copyColor(color)
    return {r = color.r, g = color.g, b = color.b, a = color.a or 1}
end

local function projectMaterial()
    if type(State.project.material) ~= 'table' then State.project.material = Material.new() end
    return State.project.material
end

local function applyProjectMaterial(asset)
    if not asset then return end
    local ok, errorMessage = dpCall(function()
        return asset:setMaterial(Material.copy(projectMaterial()))
    end)
    if not ok then error(errorMessage or 'mesh_frame_material_apply_failed') end
end

local function normalState()
    return Model.ensureNormals(State.project)
end

local function applyProjectNormalMode(asset)
    local normals = normalState()
    if normals.mode == 'add' then
        asset:addNormals()
    elseif normals.mode == 'remove' then
        asset:removeNormals()
    end
end

local function applyProjectNormals(asset, sourcePath, kind)
    applyProjectNormalMode(asset)
    local normals = normalState()
    if normals.mode ~= 'remove' then
        for _, edit in pairs(normals.edits) do
            local matchesPath = not edit.sourcePath or edit.sourcePath == sourcePath
            local matchesKind = not kind or (edit.kind or 'base') == kind
            local frame = edit.sourceFrame or edit.frame
            local subset = edit.sourceSubset or edit.subset
            if matchesPath and matchesKind then
                local vertex = asset:getVertex(frame, subset, edit.vertex)
                if vertex then
                    vertex.nx, vertex.ny, vertex.nz = edit.nx, edit.ny, edit.nz
                    asset:setVertex(frame, subset, edit.vertex, vertex)
                end
            end
        end
    end
end

local function applyPrimitiveProjectNormals(asset, instance)
    applyProjectNormalMode(asset)
    local normals = normalState()
    if normals.mode == 'remove' then return end
    local destinationFrame = instanceFrame(instance)
    local destinationSubset = instanceSubset(instance)
    for _, edit in pairs(normals.edits) do
        if edit.kind == 'primitive' and edit.frame == destinationFrame and
                edit.subset == destinationSubset then
            local vertex = asset:getVertex(1, 1, edit.vertex)
            if vertex then
                vertex.nx, vertex.ny, vertex.nz = edit.nx, edit.ny, edit.nz
                asset:setVertex(1, 1, edit.vertex, vertex)
            end
        end
    end
end

local function normalPreviewChanged()
    local normals = normalState()
    return normals.mode ~= 'source' or next(normals.edits) ~= nil
end

local function uvState()
    return Model.ensureUvs(State.project)
end

local function applyProjectUvs(asset, sourcePath, kind)
    local edits = uvState().edits
    for _, instance in ipairs(State.project.instances or {}) do
        local group = instance.origin and instance.origin.group or 'base'
        local matchesKind = kind == 'base' and group == 'base' or
            kind == 'imported' and group ~= 'base' and group ~= 'primitive'
        if not instanceRemoved(instance) and instance.origin and matchesKind then
            local origin = instance.origin
            local matchesPath = kind == 'primitive' or origin.path == sourcePath
            local edit = matchesPath and edits[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
            if edit then
                local ok, errorMessage = dpCall(function()
                    return UVOps.applySubset(asset, origin.frame, origin.subset, edit)
                end)
                if not ok then error(errorMessage) end
            end
        end
    end
end

local function applyPrimitiveProjectUvs(asset, instance)
    local edit = uvState().edits[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
    if edit then
        local ok, errorMessage = dpCall(function() return UVOps.applySubset(asset, 1, 1, edit) end)
        if not ok then error(errorMessage) end
    end
end

local function uvPreviewChanged()
    return next(uvState().edits) ~= nil
end

local function instanceTextureOverrides(instance)
    return instance and instance.textures or nil
end

local function applyProjectTextures(asset, sourcePath, kind)
    for _, instance in ipairs(State.project.instances or {}) do
        local group = instance.origin and instance.origin.group or 'base'
        local matchesKind = kind == 'base' and group == 'base' or
            kind == 'imported' and group ~= 'base' and group ~= 'primitive'
        local origin = instance.origin
        if not instanceRemoved(instance) and origin and matchesKind and
                origin.path == sourcePath and instanceTextureOverrides(instance) then
            local ok, errorMessage = dpCall(function()
                return TextureOps.apply(asset, origin.frame, origin.subset, instance.textures)
            end)
            if not ok then error(errorMessage) end
        end
    end
end

local function applyPrimitiveProjectTextures(asset, instance)
    local overrides = instanceTextureOverrides(instance)
    if not overrides then return end
    local ok, errorMessage = dpCall(function()
        return TextureOps.apply(asset, 1, 1, overrides)
    end)
    if not ok then error(errorMessage) end
end

local function configurePrimitivePreviewRenderState(asset, definition)
    local revolution = definition and definition.revolution
    if not revolution or revolution.enabled ~= true then return end
    -- A revolution can be inspected from either side while it is being edited.
    -- Keep the generated winding and normals intact, but do not hide the inner
    -- surface of a temporary preview through the default back-face culling.
    dpCall(function() asset:setModeCullFace('FRONT_AND_BACK') end)
end

local function texturePreviewChanged()
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceTextureOverrides(instance) then return true end
    end
    return false
end

local function applyNormalEditsToDestination(asset, instance, destinationSubset)
    local normals = normalState()
    if normals.mode == 'remove' then return end
    local origin = instance.origin or {}
    for _, edit in pairs(normals.edits) do
        if edit.kind == 'imported' and edit.frame == instanceFrame(instance) and
                edit.subset == instanceSubset(instance) and
                edit.sourcePath == origin.path then
            local vertex = asset:getVertex(instanceFrame(instance), destinationSubset, edit.vertex)
            if vertex then
                vertex.nx, vertex.ny, vertex.nz = edit.nx, edit.ny, edit.nz
                asset:setVertex(instanceFrame(instance), destinationSubset, edit.vertex, vertex)
            end
        end
    end
end

local function copyDirection(direction)
    return {x = direction.x, y = direction.y, z = direction.z}
end

local function resetTransformDraft()
    State.transform = Operations.newTransform()
    State.invertDraft = {invertX = false, invertY = false, invertZ = false}
end

local function rotatePoint(x, y, z, rx, ry, rz)
    if rz ~= 0 then
        local c, s = math.cos(rz), math.sin(rz)
        x, y = x * c - y * s, x * s + y * c
    end
    if ry ~= 0 then
        local c, s = math.cos(ry), math.sin(ry)
        x, z = x * c + z * s, -x * s + z * c
    end
    if rx ~= 0 then
        local c, s = math.cos(rx), math.sin(rx)
        y, z = y * c - z * s, y * s + z * c
    end
    return x, y, z
end

local function signedScale(transform, field, invertField)
    local scale = transform[field] or 1
    return transform[invertField] and -scale or scale
end

local function transformLocalPoint(x, y, z, transform)
    x = x * signedScale(transform, 'sx', 'invertX')
    y = y * signedScale(transform, 'sy', 'invertY')
    z = z * signedScale(transform, 'sz', 'invertZ')
    return rotatePoint(x, y, z,
        math.rad(transform.rx or 0), math.rad(transform.ry or 0), math.rad(transform.rz or 0))
end

local frameBounds
local instanceBounds
local transformedFrameBounds
local mergeBounds
local finalizeBounds
local importedInstance
local sourceBoundsForInstance
local saveAssetPreview

local function destroyPrimitivePointHandles()
    if not State then return end
    for _, handle in pairs(State.primitivePointHandles or {}) do
        if type(handle) == 'table' then
            for _, object in pairs(handle) do pcall(function() object:destroy() end) end
        else
            pcall(function() handle:destroy() end)
        end
    end
    State.primitivePointHandles = {}
    for _, entry in pairs(State.primitiveGizmoEntries or {}) do
        PrimitiveGizmo.destroy(entry)
    end
    State.primitiveGizmoEntries = {}
end

local function destroyPrimitiveDraftPreview()
    if not State then return end
    destroyPrimitivePointHandles()
    local preview = State.primitiveDraftPreview
    if preview then
        dpCall(function() meshDebug:loadMeshPreview(preview, nil) end)
        pcall(function() preview:destroy() end)
    end
    if State.primitiveDraftPath then
        dpCall(function() meshDebug:fakeRelease(State.primitiveDraftPath) end)
        os.remove(State.primitiveDraftPath)
    end
    State.primitiveDraftPreview = nil
    State.primitiveDraftPath = nil
    State.primitiveDraftActive = false
end

rebuildPrimitivePointHandles = function(definition)
    destroyPrimitivePointHandles()
    if not State or not State.primitive.preview or not State.primitive.editPoints or
            State.primitive.kind ~= PrimitiveOps.KIND_PLANE then return end
    local points = definition and definition.points or {}
    if #points == 0 then return end
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(points) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local size = math.max(maxX - minX, maxY - minY, 1) * 0.035
    for index, point in ipairs(points) do
        local object = line:new('3d', 0, 0, 0)
        object:add({-size, 0, 0, size, 0, 0})
        object:add({0, -size, 0, 0, size, 0})
        object.alwaysOnTop = true
        object:setColor(1, 0.85, 0.1, 1)
        object:setPos(point.x, point.y, 0)
        object.visible = true
        State.primitivePointHandles[index] = object
    end

    local function createEndpointMarker(name, point, color, gizmoKey, lineStart, showMarker)
        if lineStart then
            local lineObject = line:new('3d', 0, 0, 0)
            lineObject:add({lineStart.x, lineStart.y, lineStart.z, point.x, point.y, point.z})
            lineObject.alwaysOnTop = true
            lineObject:setColor(table.unpack(color))
            lineObject.visible = true
            State.primitivePointHandles[name .. 'Line'] = lineObject
        end

        if showMarker == false then
            local gizmoExtent = math.max(math.max(maxX - minX, maxY - minY, 1) * 0.5, 1)
            local entry = {}
            State.primitiveGizmoEntries[gizmoKey] = entry
            PrimitiveGizmo.rebuild(entry, {minX = -gizmoExtent, minY = -gizmoExtent, minZ = -gizmoExtent,
                maxX = gizmoExtent, maxY = gizmoExtent, maxZ = gizmoExtent},
                {dx = point.x, dy = point.y, dz = point.z, sx = 1, sy = 1, sz = 1,
                    rx = 0, ry = 0, rz = 0}, true)
            return
        end

        local size = math.max(math.max(maxX - minX, maxY - minY, 1) * 0.045, 0.05)
        local corners = {
            {-size, -size, -size}, {-size, size, -size}, {size, size, -size}, {size, -size, -size},
            {-size, -size, size}, {-size, size, size}, {size, size, size}, {size, -size, size},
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
                vertices[#vertices + 1], vertices[#vertices + 2], vertices[#vertices + 3] =
                    corner[1], corner[2], corner[3]
            end
        end
        local marker = shape:new('3d', 0, 0, 0)
        if marker:create(vertices, nil, name) then
            marker:setColor(table.unpack(color))
            marker.alwaysOnTop = true
            marker.alwaysRender = true
            marker:setPos(point.x, point.y, point.z)
            marker.visible = true
            State.primitivePointHandles[name .. 'Marker'] = marker
        else
            pcall(function() marker:destroy() end)
        end
        local entry = {}
        State.primitiveGizmoEntries[gizmoKey] = entry
        local gizmoExtent = math.max(math.max(maxX - minX, maxY - minY, 1) * 0.5, 1)
        PrimitiveGizmo.rebuild(entry, {minX = -gizmoExtent, minY = -gizmoExtent, minZ = -gizmoExtent,
            maxX = gizmoExtent, maxY = gizmoExtent, maxZ = gizmoExtent},
            {dx = point.x, dy = point.y, dz = point.z, sx = 1, sy = 1, sz = 1,
                rx = 0, ry = 0, rz = 0}, true)
    end

    local extrusion = definition.extrusion
    if extrusion and extrusion.enabled then
        createEndpointMarker('extrusion', extrusion.endPoint, {0.2, 1, 0.35, 0.55}, 'extrusion',
            {x = 0, y = 0, z = 0}, false)
    end
    local revolution = definition.revolution
    if revolution and revolution.enabled then
        createEndpointMarker('revolutionStart', {x = revolution.start.x, y = revolution.start.y, z = 0},
            {0.2, 0.8, 1, 0.55}, 'revolutionStart', nil, false)
        createEndpointMarker('revolutionEnd', {x = revolution['end'].x, y = revolution['end'].y, z = 0},
            {0.2, 0.8, 1, 0.55}, 'revolutionEnd',
            {x = revolution.start.x, y = revolution.start.y, z = 0}, false)
    end
end
local reloadProjectAsset

local function transformPosition(bounds, transform)
    if not bounds then return transform.dx, transform.dy, transform.dz end
    local centerX = (bounds.minX + bounds.maxX) * 0.5
    local centerY = (bounds.minY + bounds.maxY) * 0.5
    local centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    local transformedX, transformedY, transformedZ = transformLocalPoint(centerX, centerY, centerZ, transform)
    return centerX - transformedX + (transform.dx or 0),
        centerY - transformedY + (transform.dy or 0),
        centerZ - transformedZ + (transform.dz or 0)
end

local function sourceFramePivot(frame)
    local bounds
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame and not instanceRemoved(instance) then
            bounds = mergeBounds(bounds, sourceBoundsForInstance(instance))
        end
    end
    if not bounds then
        local cached = frameBounds(frame)
        bounds = cached and cached.all
    end
    if not bounds then return nil end
    return {
        x = (bounds.minX + bounds.maxX) * 0.5,
        y = (bounds.minY + bounds.maxY) * 0.5,
        z = (bounds.minZ + bounds.maxZ) * 0.5,
    }
end

local function composeTransforms(base, delta)
    local sx = signedScale(base, 'sx', 'invertX') * signedScale(delta, 'sx', 'invertX')
    local sy = signedScale(base, 'sy', 'invertY') * signedScale(delta, 'sy', 'invertY')
    local sz = signedScale(base, 'sz', 'invertZ') * signedScale(delta, 'sz', 'invertZ')
    return {
        rx = (base.rx or 0) + delta.rx,
        ry = (base.ry or 0) + delta.ry,
        rz = (base.rz or 0) + delta.rz,
        sx = math.abs(sx),
        sy = math.abs(sy),
        sz = math.abs(sz),
        dx = (base.dx or 0) + delta.dx,
        dy = (base.dy or 0) + delta.dy,
        dz = (base.dz or 0) + delta.dz,
        invertX = sx < 0,
        invertY = sy < 0,
        invertZ = sz < 0,
    }
end

local effectiveInstanceTransform

local function applyPreviewTransform(preview, bounds, transform)
    if not preview then return end
    preview:setAngle(math.rad(transform.rx or 0), math.rad(transform.ry or 0), math.rad(transform.rz or 0))
    preview:setScale(signedScale(transform, 'sx', 'invertX'),
        signedScale(transform, 'sy', 'invertY'), signedScale(transform, 'sz', 'invertZ'))
    local x, y, z
    if transform.invertX or transform.invertY or transform.invertZ then
        -- Inversion transforms store the origin translation needed by the final
        -- MSH bake to reflect around the frame pivot. The preview object must
        -- receive that same translation directly; applying a subset-center
        -- correction here would cancel the movement between subsets.
        x, y, z = transform.dx, transform.dy, transform.dz
    else
        x, y, z = transformPosition(bounds, transform)
    end
    preview:setPos(x, y, z)
end

local function applyDraftToPreview()
    for _, entry in ipairs(State.previewInstanceList or {}) do
        local transform = effectiveInstanceTransform(entry.instance)
        -- The preview object receives this transform below. Using
        -- instanceBounds here would feed an already transformed AABB back into
        -- transformPosition and apply the instance transform twice.
        local bounds = sourceBoundsForInstance(entry.instance)
        applyPreviewTransform(entry.object, bounds, transform)
        entry.object.visible = instanceViewportRenderable(entry.instance)
    end
    if State.uvPreviewOnly then State.uvPreviewDirty = true end
    if State.normalViz then State.normalViz.dirty = true end
end

local function applyUvPreviewRuntime()
    if not State.uvPreviewDirty then return end
    State.uvPreviewDirty = false

    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    local selectedSubset = tonumber(State.project.selectedSubset) or 0
    local previewFrameScope = State.project.frameScope == 'all' and 'all' or 'current'
    local previewSubsetScope = State.project.subsetScope == 'all' and 'all' or 'current'
    local failed = false
    for _, entry in ipairs(State.previewInstanceList or {}) do
        local frame = tonumber(instanceFrame(entry.instance)) or 0
        local subset = tonumber(instanceSubset(entry.instance)) or 0
        local key = Model.instanceKey(frame, subset)
        local frameMatches = previewFrameScope == 'all' or frame == selectedFrame
        local subsetMatches = previewSubsetScope == 'all' or subset == selectedSubset
        local isTarget = State.uvPreviewOnly and frameMatches and subsetMatches
        local shouldPreview = isTarget and instanceViewportRenderable(entry.instance) or false

        if shouldPreview then
            -- The preview mesh already contains the committed UV edit. The
            -- realtime shader must receive only the delta from that committed
            -- state to the current draft, otherwise the edit is applied twice
            -- after loading a project or pressing Apply.
            local committed = uvState().edits[key] or UVOps.new()
            local previewMatrix = UVOps.relativeAffine(committed, State.uvDraft) or {
                a11 = 1, a12 = 0, a21 = 0, a22 = 1, b1 = 0, b2 = 0,
            }
            local previewOptions = {matrix = previewMatrix}
            if not entry.uvPreviewActive then
                entry.uvPreviewShader = UVPreview.load(entry.object, previewOptions, dpCall)
                entry.uvPreviewActive = entry.uvPreviewShader ~= nil
            elseif not UVPreview.set(entry.uvPreviewShader, previewOptions, dpCall) then
                entry.uvPreviewActive = false
                entry.uvPreviewShader = nil
            end
            if not entry.uvPreviewActive then
                failed = true
                UVPreview.clear(entry.object, dpCall)
            end
        elseif entry.uvPreviewActive then
            if not UVPreview.clear(entry.object, dpCall) then failed = true end
            entry.uvPreviewActive = false
            entry.uvPreviewShader = nil
        end

        if State.uvPreviewOnly then
            -- Preview only follows the same current/all frame and subset
            -- selection used by the UV actions. The viewport still shows only
            -- the selected frame, even when the edit scope is all frames.
            entry.object.visible = shouldPreview and not failed
        else
            entry.object.visible = instanceViewportRenderable(entry.instance)
        end

    end
    if failed then
        State.uvPreviewOnly = false
        setWarningStatus(L('mfe_uv_preview_failed'))
    end
end

local function ensureLightOrbit()
    local light = State.project.light
    if not light.orbit then light.orbit = tUtil.orbitFromDir(light.direction) end
end

local function applyCamera()
    local camera = State.project.viewport
    local cosElevation = math.cos(camera.elevation)
    local x = camera.focusX + camera.distance * cosElevation * math.sin(camera.azimuth)
    local y = camera.focusY + camera.distance * math.sin(camera.elevation)
    local z = camera.focusZ + camera.distance * cosElevation * math.cos(camera.azimuth)
    camera3d:setPos(x, y, z)
    camera3d:setFocus(camera.focusX, camera.focusY, camera.focusZ)
end

local function applyLighting()
    local light = State.project.light
    ensureLightOrbit()
    dpCall(function() mbm.setLightEnabled('3d', light.enabled) end)
    dpCall(function() mbm.setAmbientLight('3d', light.ambient) end)
    dpCall(function() mbm.setDirectionalLight('3d', light.direction, light.directional) end)
end

local function applyBackground()
    local color = State.project.background or tUtil.tColorBackground
    dpCall(function() mbm.setColor(color.r, color.g, color.b) end)
end

local function createAxisLines()
    axisX = line:new('3d', 0, 0, 0)
    axisY = line:new('3d', 0, 0, 0)
    axisZ = line:new('3d', 0, 0, 0)
    axisX:add({-100000, 0, 0, 100000, 0, 0})
    axisY:add({0, -100000, 0, 0, 100000, 0})
    axisZ:add({0, 0, -100000, 0, 0, 100000})
    axisX:setColor(1, 0, 0)
    axisY:setColor(0, 1, 0)
    axisZ:setColor(0, 0, 1)
end

local function destroyPreview()
    destroyPrimitiveDraftPreview()
    if BinaryImport.CaptureWire and State and State.captureWire then
        BinaryImport.CaptureWire.release(State.captureWire)
    end
    NormalVisual.destroy(State, dpCall)
    local objects = {}
    for object in pairs(previewObjects) do objects[#objects + 1] = object end
    for _, object in ipairs(objects) do
        dpCall(function() meshDebug:loadMeshPreview(object, nil) end)
        pcall(function() object:destroy() end)
        previewObjects[object] = nil
    end
    BinaryImport.Boundaries.destroy(State.boundaryVisual)
    if State.boundaryVisual then State.boundaryVisual.dirty = true end
    State.previewInstances = {}
    State.previewInstanceList = {}
    State.asset = nil
    State.sourceInfo = nil
    State.meshInfoCache = nil
    State.bounds = nil
    State.assetBounds = nil
    State.frameBoundsCache = {}
    State.externalAssets = {}
    State.externalInstanceBounds = {}
    for _, path in pairs(State.externalPreviewPaths or {}) do os.remove(path) end
    State.externalPreviewPaths = {}
    State.externalSourceHasNormals = {}
    for _, path in pairs(State.primitivePreviewPaths or {}) do
        dpCall(function() meshDebug:fakeRelease(path) end)
        os.remove(path)
    end
    for _, path in pairs(State.invertedPreviewPaths or {}) do
        dpCall(function() meshDebug:fakeRelease(path) end)
        os.remove(path)
    end
    State.primitiveAssets = {}
    State.primitiveInstanceBounds = {}
    State.primitivePreviewPaths = {}
    State.invertedPreviewPaths = {}
    State.hoveredSubset = nil
    State.hoveredFrame = false
    State.tableHoverFrame = nil
    State.tableHoverSubset = nil
    State.tableHoverRemaining = 0
    State.markerDirty = true
    FrameGizmo.destroy(State.gizmoEntry)
    State.gizmoDirty = false
    if State.previewPath then os.remove(State.previewPath) end
    State.previewPath = nil
end

local function boundsOfAsset(asset, selectedFrame, selectedSubset)
    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    local okFrames, frameCount = dpCall(function() return asset:getTotalFrame() end)
    if not okFrames or not frameCount or frameCount < 1 then return nil end
    local firstFrame = selectedFrame or 1
    local lastFrame = selectedFrame or frameCount
    for frame = firstFrame, lastFrame do
        local okSubsets, subsetCount = dpCall(function() return asset:getTotalSubset(frame) end)
        if okSubsets and subsetCount then
            local firstSubset = selectedSubset or 1
            local lastSubset = selectedSubset or subsetCount
            for subset = firstSubset, math.min(lastSubset, subsetCount) do
                local okVertices, vertexCount = dpCall(function() return asset:getTotalVertex(frame, subset) end)
                if okVertices and vertexCount then
                    for vertex = 1, vertexCount do
                        local okVertex, data = dpCall(function() return asset:getVertex(frame, subset, vertex) end)
                        if okVertex and data then
                            minX = math.min(minX, data.x)
                            minY = math.min(minY, data.y)
                            minZ = math.min(minZ, data.z)
                            maxX = math.max(maxX, data.x)
                            maxY = math.max(maxY, data.y)
                            maxZ = math.max(maxZ, data.z)
                        end
                    end
                end
            end
        end
    end
    if minX == math.huge then return nil end
    return {
        minX = minX, minY = minY, minZ = minZ,
        maxX = maxX, maxY = maxY, maxZ = maxZ,
        centerX = (minX + maxX) * 0.5,
        centerY = (minY + maxY) * 0.5,
        centerZ = (minZ + maxZ) * 0.5,
        diagonal = math.sqrt((maxX - minX)^2 + (maxY - minY)^2 + (maxZ - minZ)^2),
    }
end

mergeBounds = function(target, source)
    if not source then return target end
    if not target then
        return {
            minX = source.minX, minY = source.minY, minZ = source.minZ,
            maxX = source.maxX, maxY = source.maxY, maxZ = source.maxZ,
        }
    end
    target.minX = math.min(target.minX, source.minX)
    target.minY = math.min(target.minY, source.minY)
    target.minZ = math.min(target.minZ, source.minZ)
    target.maxX = math.max(target.maxX, source.maxX)
    target.maxY = math.max(target.maxY, source.maxY)
    target.maxZ = math.max(target.maxZ, source.maxZ)
    return target
end

finalizeBounds = function(bounds)
    if not bounds then return nil end
    bounds.centerX = (bounds.minX + bounds.maxX) * 0.5
    bounds.centerY = (bounds.minY + bounds.maxY) * 0.5
    bounds.centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    bounds.diagonal = math.sqrt((bounds.maxX - bounds.minX)^2 +
        (bounds.maxY - bounds.minY)^2 + (bounds.maxZ - bounds.minZ)^2)
    return bounds
end

frameBounds = function(frame)
    if not State.asset then return nil end
    frame = tonumber(frame) or 0
    if frame < 1 then return nil end
    State.frameBoundsCache = State.frameBoundsCache or {}
    if State.frameBoundsCache[frame] then return State.frameBoundsCache[frame] end
    local baseFrameCount = State.project.sourcePath ~= '' and State.asset:getTotalFrame() or 0
    if frame > baseFrameCount then
        local result = {subsets = {}, all = nil}
        for _, instance in ipairs(State.project.instances or {}) do
            if instanceFrame(instance) == frame and
                    (importedInstance(instance) or primitiveInstance(instance)) then
                local bounds = State.externalInstanceBounds and
                    State.externalInstanceBounds[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
                if primitiveInstance(instance) then
                    bounds = State.primitiveInstanceBounds and
                        State.primitiveInstanceBounds[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
                end
                if bounds then
                    result.subsets[instanceSubset(instance)] = bounds
                    result.all = mergeBounds(result.all, bounds)
                end
            end
        end
        result.all = finalizeBounds(result.all)
        State.frameBoundsCache[frame] = result
        return result
    end
    local totalSubsets = State.asset:getTotalSubset(frame) or 0
    local result = {subsets = {}, all = nil}
    for subset = 1, totalSubsets do
        local bounds = boundsOfAsset(State.asset, frame, subset)
        result.subsets[subset] = finalizeBounds(bounds)
        result.all = mergeBounds(result.all, bounds)
    end
    result.all = finalizeBounds(result.all)
    State.frameBoundsCache[frame] = result
    return result
end

local function cacheAllFrameBounds()
    local frameCount = State.project.sourcePath ~= '' and State.asset:getTotalFrame() or 0
    local allBounds = nil
    for frame = 1, frameCount do
        local cached = frameBounds(frame)
        allBounds = mergeBounds(allBounds, cached and cached.all)
    end
    return finalizeBounds(allBounds)
end

local function setInstanceDestination(instance, frame, subset)
    local destination = Model.ensureDestination(instance)
    destination.frame = frame
    if type(destination.subset) == 'table' then
        destination.subset.index = subset
    else
        destination.subset = subset
    end
end

local function relocatePrimitiveInstancesForSource(asset)
    if not asset then return end
    local frameCount = asset:getTotalFrame() or 0
    if frameCount < 1 then return end
    local subsetCounts = {}
    for frame = 1, frameCount do
        subsetCounts[frame] = asset:getTotalSubset(frame) or 0
    end
    local occupied = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if not primitiveInstance(instance) then
            occupied[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))] = true
        end
    end
    for _, instance in ipairs(State.project.instances or {}) do
        if primitiveInstance(instance) then
            local frame = math.max(1, instanceFrame(instance) or 1)
            local subset = math.max(1, instanceSubset(instance) or 1)
            local baseSubsetCount = subsetCounts[frame] or 0
            if frame <= frameCount and subset <= baseSubsetCount then
                subset = baseSubsetCount + 1
            end
            while occupied[Model.instanceKey(frame, subset)] do
                subset = subset + 1
            end
            setInstanceDestination(instance, frame, subset)
            occupied[Model.instanceKey(frame, subset)] = true
        end
    end
end

importedInstance = function(instance)
    local origin = instance and instance.origin
    if type(origin) ~= 'table' or type(origin.path) ~= 'string' then return false end
    if origin.group == 'base' then return false end
    local group = tostring(origin.group or '')
    if group:match('^capture:') then return false end
    if group:match('^mesh:') or group:match('^subset:') then return true end
    return tonumber(instanceFrame(instance)) ~= tonumber(origin.frame) or
        tonumber(instanceSubset(instance)) ~= tonumber(origin.subset)
end

local function importedMeshInstance(instance)
    if not importedInstance(instance) then return false end
    local origin = instance.origin
    local group = tostring(origin.group or '')
    return group:match('^mesh:') ~= nil
end

local function importedInstancesForFrame(frame)
    local result = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if importedInstance(instance) and instanceFrame(instance) == frame then
            result[#result + 1] = instance
        end
    end
    table.sort(result, function(left, right) return instanceSubset(left) < instanceSubset(right) end)
    return result
end

local function projectFrameSubsetCount(frame)
    frame = tonumber(frame) or 0
    if frame < 1 then return 0 end
    local count = 0
    local baseFrameCount = State.project.sourcePath ~= '' and State.asset and
        (State.asset:getTotalFrame() or 0) or 0
    if State.asset and frame <= baseFrameCount then count = State.asset:getTotalSubset(frame) or 0 end
    for _, instance in ipairs(State.project.instances or {}) do
        if (importedInstance(instance) or primitiveInstance(instance)) and instanceFrame(instance) == frame then
            count = math.max(count, instanceSubset(instance))
        end
    end
    return count
end

local function projectFrameCount()
    local count = State.project.sourcePath ~= '' and State.asset and
        (State.asset:getTotalFrame() or 0) or 0
    for _, instance in ipairs(State.project.instances or {}) do
        count = math.max(count, instanceFrame(instance) or 0)
    end
    return count
end

sourceBoundsForInstance = function(instance)
    if not instance then return nil end
    if importedInstance(instance) then
        return State.externalInstanceBounds and
            State.externalInstanceBounds[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
    end
    if primitiveInstance(instance) then
        return State.primitiveInstanceBounds and
            State.primitiveInstanceBounds[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))]
    end
    local origin = instance.origin
    local sourceFrame = origin and origin.group == 'base' and origin.frame or instanceFrame(instance)
    local sourceSubset = origin and origin.group == 'base' and origin.subset or instanceSubset(instance)
    local cache = frameBounds(sourceFrame)
    return cache and cache.subsets[sourceSubset]
end

local function committedFrameBounds(frame)
    local result
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame and instanceRenderable(instance) then
            result = mergeBounds(result, instanceBounds(instance, false))
        end
    end
    if result then return finalizeBounds(result) end
    local cache = frameBounds(frame)
    return cache and cache.all
end

local function frameTransformPivot(frame)
    local bounds = committedFrameBounds(frame)
    if not bounds then return nil end
    return {
        x = (bounds.minX + bounds.maxX) * 0.5,
        y = (bounds.minY + bounds.maxY) * 0.5,
        z = (bounds.minZ + bounds.maxZ) * 0.5,
    }
end

local function applyGlobalFrameTransform(instance, base, delta, pivot)
    local bounds = sourceBoundsForInstance(instance)
    if not bounds or not pivot then return composeTransforms(base, delta) end

    local centerX = (bounds.minX + bounds.maxX) * 0.5
    local centerY = (bounds.minY + bounds.maxY) * 0.5
    local centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    local baseScaleX = signedScale(base, 'sx', 'invertX')
    local baseScaleY = signedScale(base, 'sy', 'invertY')
    local baseScaleZ = signedScale(base, 'sz', 'invertZ')
    local centerWorldX = centerX * baseScaleX + (base.dx or 0)
    local centerWorldY = centerY * baseScaleY + (base.dy or 0)
    local centerWorldZ = centerZ * baseScaleZ + (base.dz or 0)

    local deltaScaleX = signedScale(delta, 'sx', 'invertX')
    local deltaScaleY = signedScale(delta, 'sy', 'invertY')
    local deltaScaleZ = signedScale(delta, 'sz', 'invertZ')
    local relativeX = (centerWorldX - pivot.x) * deltaScaleX
    local relativeY = (centerWorldY - pivot.y) * deltaScaleY
    local relativeZ = (centerWorldZ - pivot.z) * deltaScaleZ
    relativeX, relativeY, relativeZ = rotatePoint(relativeX, relativeY, relativeZ,
        math.rad(delta.rx or 0), math.rad(delta.ry or 0), math.rad(delta.rz or 0))
    centerWorldX = pivot.x + relativeX + (delta.dx or 0)
    centerWorldY = pivot.y + relativeY + (delta.dy or 0)
    centerWorldZ = pivot.z + relativeZ + (delta.dz or 0)

    local scaleX, scaleY, scaleZ = baseScaleX * deltaScaleX,
        baseScaleY * deltaScaleY, baseScaleZ * deltaScaleZ
    return {
        rx = (base.rx or 0) + (delta.rx or 0),
        ry = (base.ry or 0) + (delta.ry or 0),
        rz = (base.rz or 0) + (delta.rz or 0),
        sx = math.abs(scaleX),
        sy = math.abs(scaleY),
        sz = math.abs(scaleZ),
        invertX = scaleX < 0,
        invertY = scaleY < 0,
        invertZ = scaleZ < 0,
        dx = centerWorldX - centerX * scaleX,
        dy = centerWorldY - centerY * scaleY,
        dz = centerWorldZ - centerZ * scaleZ,
    }
end

local function normalizeSelection()
    Model.ensureSelection(State.project)
    if not State.asset then
        State.project.selectedFrame, State.project.selectedSubset = 0, 0
        State.bounds = nil
        return
    end
    local frameCount = projectFrameCount()
    if frameCount < 1 then
        State.project.selectedFrame, State.project.selectedSubset = 0, 0
        State.bounds = nil
        return
    end
    State.project.selectedFrame = math.max(1, math.min(frameCount,
        math.floor(State.project.selectedFrame or 1)))
    local subsetCount = projectFrameSubsetCount(State.project.selectedFrame)
    if subsetCount < 1 then
        State.project.selectedSubset = 0
        State.bounds = nil
        return
    end
    State.project.selectedSubset = math.max(1, math.min(subsetCount,
        math.floor(State.project.selectedSubset or 1)))
    local cached = frameBounds(State.project.selectedFrame)
    State.hoveredSubset = nil
    State.hoveredFrame = false
    local selectedInstance = Model.findInstance(State.project, State.project.selectedFrame,
        State.project.selectedSubset)
    if State.project.subsetScope == 'current' and
            (not selectedInstance or instanceRemoved(selectedInstance)) then
        selectedInstance = nil
        for subset = 1, subsetCount do
            local candidate = Model.findInstance(State.project, State.project.selectedFrame, subset)
            if candidate and not instanceRemoved(candidate) then
                selectedInstance = candidate
                State.project.selectedSubset = subset
                break
            end
        end
    end
    State.bounds = State.project.subsetScope == 'current' and selectedInstance and
        instanceBounds(selectedInstance) or transformedFrameBounds(State.project.selectedFrame) or
        cached and cached.all
    State.markerDirty = true
end

local function isWholeMeshTarget()
    return State.project.frameScope == 'all' and State.project.subsetScope == 'all'
end

local function hasPendingTransform()
    return State.asset and not Operations.isIdentity(State.transform)
end

local function subsetSelectionActive()
    return State.project.frameScope == 'current' and State.project.subsetScope == 'current'
end

local function selectionTargetLabel()
    if State.project.frameScope == 'all' then return L('mfe_target_all_frames') end
    if State.project.subsetScope == 'all' then return L('mfe_target_current_frame') end
    return L('mfe_target_current_subset')
end

local function createSelectionMarkers()
    local corners = {
        {-0.5, -0.5, 0.5}, {-0.5, 0.5, 0.5}, {0.5, 0.5, 0.5}, {0.5, -0.5, 0.5},
        {-0.5, -0.5, -0.5}, {-0.5, 0.5, -0.5}, {0.5, 0.5, -0.5}, {0.5, -0.5, -0.5},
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
    local function createMarker(name, color, priority)
        local marker = shape:new('3d', 0, 0, 0)
        if not marker:create(vertices, nil, name) then
            marker:destroy()
            return nil
        end
        marker:setColor(table.unpack(color))
        marker.alwaysOnTop = true
        marker.alwaysOnTopPriority = priority
        marker.alwaysRender = true
        marker.visible = false
        return marker
    end
    State.selectedMarker = createMarker('mesh_frame_selected_bounds', {0.1, 0.9, 1, 0.14}, 5)
    State.hoverMarker = createMarker('mesh_frame_hover_bounds', {1, 0.75, 0.1, 0.2}, 6)
end

local function showSelectedMarker()
    State.selectedMarkerRemaining = 5
    State.markerDirty = true
end

local function updateSelectedMarkerLifetime(delta)
    local elapsed = math.max(delta or 0, 0)
    if State.selectedMarkerRemaining and State.selectedMarkerRemaining > 0 then
        State.selectedMarkerRemaining = State.selectedMarkerRemaining - elapsed
        if State.selectedMarkerRemaining <= 0 then
            State.selectedMarkerRemaining = 0
            if State.selectedMarker then State.selectedMarker.visible = false end
        end
    end
    if State.tableHoverRemaining and State.tableHoverRemaining > 0 then
        State.tableHoverRemaining = State.tableHoverRemaining - elapsed
        if State.tableHoverRemaining <= 0 then
            State.tableHoverRemaining = 0
            State.tableHoverFrame = nil
            State.tableHoverSubset = nil
            State.markerDirty = true
        end
    end
end

local function showTableHover(frame, subset)
    State.tableHoverFrame = frame
    State.tableHoverSubset = subset
    State.tableHoverRemaining = 5
    State.markerDirty = true
end

local function transformPoint(bounds, x, y, z, transform)
    local transformedX, transformedY, transformedZ = transformLocalPoint(x, y, z, transform)
    if transform.invertX or transform.invertY or transform.invertZ then
        return transformedX + (transform.dx or 0),
            transformedY + (transform.dy or 0),
            transformedZ + (transform.dz or 0)
    end
    local pivotX = (bounds.minX + bounds.maxX) * 0.5
    local pivotY = (bounds.minY + bounds.maxY) * 0.5
    local pivotZ = (bounds.minZ + bounds.maxZ) * 0.5
    local pivotTransformedX, pivotTransformedY, pivotTransformedZ =
        transformLocalPoint(pivotX, pivotY, pivotZ, transform)
    return transformedX + pivotX - pivotTransformedX + (transform.dx or 0),
        transformedY + pivotY - pivotTransformedY + (transform.dy or 0),
        transformedZ + pivotZ - pivotTransformedZ + (transform.dz or 0)
end

local function transformBounds(bounds, transform)
    if not bounds or not transform or Operations.isIdentity(transform) then return bounds end
    local points = {
        {bounds.minX, bounds.minY, bounds.minZ}, {bounds.maxX, bounds.minY, bounds.minZ},
        {bounds.maxX, bounds.maxY, bounds.minZ}, {bounds.minX, bounds.maxY, bounds.minZ},
        {bounds.minX, bounds.minY, bounds.maxZ}, {bounds.maxX, bounds.minY, bounds.maxZ},
        {bounds.maxX, bounds.maxY, bounds.maxZ}, {bounds.minX, bounds.maxY, bounds.maxZ},
    }
    local transformed = {}
    for _, point in ipairs(points) do
        local x, y, z = transformPoint(bounds, point[1], point[2], point[3], transform)
        transformed[#transformed + 1] = {x, y, z}
    end
    local result = {
        minX = math.huge, minY = math.huge, minZ = math.huge,
        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge,
    }
    for _, point in ipairs(transformed) do
        result.minX = math.min(result.minX, point[1])
        result.minY = math.min(result.minY, point[2])
        result.minZ = math.min(result.minZ, point[3])
        result.maxX = math.max(result.maxX, point[1])
        result.maxY = math.max(result.maxY, point[2])
        result.maxZ = math.max(result.maxZ, point[3])
    end
    return result
end

local function instanceMatchesTransformTarget(instance)
    if instanceRemoved(instance) then return false end
    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    local selectedSubset = tonumber(State.project.selectedSubset) or 0
    local frameMatches = State.project.frameScope == 'all' or tonumber(instanceFrame(instance)) == selectedFrame
    local subsetMatches = State.project.subsetScope == 'all' or instanceSubset(instance) == selectedSubset
    return frameMatches and subsetMatches
end

effectiveInstanceTransform = function(instance)
    local instanceTransform = instance.transform or Operations.newTransform()
    if instanceMatchesTransformTarget(instance) and not Operations.isIdentity(State.transform) then
        if State.project.subsetScope == 'all' then
            return applyGlobalFrameTransform(instance, instanceTransform, State.transform,
                frameTransformPivot(State.project.selectedFrame))
        end
        return composeTransforms(instanceTransform, State.transform)
    end
    return instanceTransform
end

instanceBounds = function(instance, includeDraft)
    if not instance then return nil end
    local bounds = sourceBoundsForInstance(instance)
    if not bounds then return nil end
    if includeDraft == false then return transformBounds(bounds, instance.transform) end
    return transformBounds(bounds, effectiveInstanceTransform(instance))
end

transformedFrameBounds = function(frame)
    local result
    local hasInstance = false
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame then
            hasInstance = true
            if instanceRenderable(instance) then result = mergeBounds(result, instanceBounds(instance)) end
        end
    end
    if hasInstance then return finalizeBounds(result) end
    return frameBounds(frame) and frameBounds(frame).all
end

local function applyMarkerTransform(marker, bounds)
    if not marker or not bounds then return end
    local width = math.max(bounds.maxX - bounds.minX, 0.001) * 1.04
    local height = math.max(bounds.maxY - bounds.minY, 0.001) * 1.04
    local depth = math.max(bounds.maxZ - bounds.minZ, 0.001) * 1.04
    local centerX = (bounds.minX + bounds.maxX) * 0.5
    local centerY = (bounds.minY + bounds.maxY) * 0.5
    local centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    marker:setPos(centerX, centerY, centerZ)
    marker:setScale(width, height, depth)
    marker:setAngle(0, 0, 0)
end

local function updateSelectionMarkers()
    if not State.markerDirty then return end
    State.markerDirty = false
    if State.openWorktree == 'capture' then
        if State.selectedMarker then State.selectedMarker.visible = false end
        if State.hoverMarker then State.hoverMarker.visible = false end
        return
    end
    local cache = State.project.selectedFrame > 0 and frameBounds(State.project.selectedFrame) or nil
    local selectedInstance = subsetSelectionActive() and
        Model.findInstance(State.project, State.project.selectedFrame, State.project.selectedSubset)
    local selectedBounds = subsetSelectionActive() and selectedInstance and
        instanceRenderable(selectedInstance) and instanceBounds(selectedInstance) or
        transformedFrameBounds(State.project.selectedFrame)
    local tableHoverActive = State.tableHoverRemaining and State.tableHoverRemaining > 0 and
        State.tableHoverFrame and State.tableHoverSubset
    local hoveredInstance = tableHoverActive and
        Model.findInstance(State.project, State.tableHoverFrame, State.tableHoverSubset) or
        State.hoveredSubset and Model.findInstance(State.project, State.project.selectedFrame, State.hoveredSubset)
    local hoveredBounds = tableHoverActive and hoveredInstance and instanceRenderable(hoveredInstance) and
        instanceBounds(hoveredInstance) or State.hoveredFrame and
        transformedFrameBounds(State.project.selectedFrame) or
        hoveredInstance and instanceRenderable(hoveredInstance) and instanceBounds(hoveredInstance) or nil
    local function updateMarker(marker, bounds, visible)
        if not marker then return end
        marker.visible = visible and bounds ~= nil
        if marker.visible then applyMarkerTransform(marker, bounds) end
    end
    updateMarker(State.selectedMarker, selectedBounds, State.selectedMarkerRemaining > 0)
    local hoverIsDifferentSubset = tableHoverActive or subsetSelectionActive() and State.hoveredSubset ~= nil and
        State.hoveredSubset ~= State.project.selectedSubset
    local hoverIsDifferentFrame = not subsetSelectionActive() and State.hoveredFrame and
        selectedBounds ~= hoveredBounds
    updateMarker(State.hoverMarker, hoveredBounds, hoverIsDifferentSubset or hoverIsDifferentFrame)
end

local function rayBoundsDistance(ox, oy, oz, dx, dy, dz, bounds)
    local minimum, maximum = 0, math.huge
    local origins = {ox, oy, oz}
    local directions = {dx, dy, dz}
    local lower = {bounds.minX, bounds.minY, bounds.minZ}
    local upper = {bounds.maxX, bounds.maxY, bounds.maxZ}
    for axis = 1, 3 do
        if math.abs(directions[axis]) < 1e-8 then
            if origins[axis] < lower[axis] or origins[axis] > upper[axis] then return nil end
        else
            local near = (lower[axis] - origins[axis]) / directions[axis]
            local far = (upper[axis] - origins[axis]) / directions[axis]
            if near > far then near, far = far, near end
            minimum, maximum = math.max(minimum, near), math.min(maximum, far)
            if minimum > maximum then return nil end
        end
    end
    return minimum
end

local function pickSubsetAt(x, y)
    if not subsetSelectionActive() or not State.asset or not State.project.selectedFrame then return nil end
    local ok, ox, oy, oz, dx, dy, dz = dpCall(mbm.getPickRay, x, y)
    if not ok then return nil end
    local picked, bestDistance = nil, math.huge
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) ~= State.project.selectedFrame then goto continue end
        local pickBounds = instanceRenderable(instance) and instanceBounds(instance) or nil
        local distance = pickBounds and rayBoundsDistance(ox, oy, oz, dx, dy, dz, pickBounds)
        if distance then
            if distance < bestDistance then picked, bestDistance = instanceSubset(instance), distance end
        end
        ::continue::
    end
    return picked
end

local function pickFrameAt(x, y)
    if subsetSelectionActive() or not State.asset or not State.project.selectedFrame then return false end
    local ok, ox, oy, oz, dx, dy, dz = dpCall(mbm.getPickRay, x, y)
    if not ok then return false end
    local bounds = transformedFrameBounds(State.project.selectedFrame)
    return bounds and rayBoundsDistance(ox, oy, oz, dx, dy, dz, bounds) ~= nil or false
end

local function primitivePlanePointAt(x, y)
    local ok, ox, oy, oz, dx, dy, dz = dpCall(mbm.getPickRay, x, y)
    if not ok or math.abs(dz) < 1e-8 then return nil end
    local distance = -oz / dz
    if distance < 0 then return nil end
    return ox + dx * distance, oy + dy * distance
end

local function pickPrimitivePoint(x, y)
    if not State.primitive.preview or not State.primitive.editPoints or
            State.primitive.kind ~= PrimitiveOps.KIND_PLANE then return nil end
    local planeX, planeY = primitivePlanePointAt(x, y)
    if not planeX then return nil end
    local definition = PrimitiveOps.definition(State.primitive.kind, State.primitive)
    local points = definition.points or {}
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for _, point in ipairs(points) do
        minX, minY = math.min(minX, point.x), math.min(minY, point.y)
        maxX, maxY = math.max(maxX, point.x), math.max(maxY, point.y)
    end
    local threshold = math.max(maxX - minX, maxY - minY, 1) * 0.06
    local picked, bestDistance = nil, math.huge
    for index, point in ipairs(points) do
        local dx, dy = planeX - point.x, planeY - point.y
        local distance = dx * dx + dy * dy
        if distance < threshold * threshold and distance < bestDistance then
            picked, bestDistance = index, distance
        end
    end
    return picked
end

local function primitiveEndpointPoint(key)
    if key == 'extrusion' then return State.primitive.planeExtrusionEnd end
    if key == 'revolutionStart' then return State.primitive.planeRevolutionStart end
    if key == 'revolutionEnd' then return State.primitive.planeRevolutionEnd end
    return nil
end

local function pickPrimitiveEndpoint(x, y)
    if not State.primitive.preview or not State.primitive.editPoints or
            State.primitive.kind ~= PrimitiveOps.KIND_PLANE then return nil end
    for key, entry in pairs(State.primitiveGizmoEntries or {}) do
        local axis = PrimitiveGizmo.hitTest(entry, x, y)
        if axis then return key, axis end
    end
    return nil
end

local function updateHoveredSubset(x, y)
    if hasPendingTransform() then
        if State.hoveredSubset ~= State.project.selectedSubset then
            State.hoveredSubset = State.project.selectedSubset
            State.markerDirty = true
        end
        return
    end
    if tImGui.IsAnyWindowHovered() then
        if State.hoveredSubset ~= nil or State.hoveredFrame then
            State.hoveredSubset = nil
            State.hoveredFrame = false
            State.markerDirty = true
        end
        return
    end
    local hovered, hoveredFrame
    if subsetSelectionActive() then
        hovered = pickSubsetAt(x, y)
        hoveredFrame = false
    else
        hovered = nil
        hoveredFrame = pickFrameAt(x, y)
    end
    if hovered ~= State.hoveredSubset or hoveredFrame ~= State.hoveredFrame then
        State.hoveredSubset = hovered
        State.hoveredFrame = hoveredFrame
        State.markerDirty = true
    end
end

local function fitCameraToAsset(asset)
    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    local bounds = selectedFrame > 0 and transformedFrameBounds(selectedFrame) or
        State.assetBounds or boundsOfAsset(asset)
    if not bounds then return end
    local camera = State.project.viewport
    camera.focusX, camera.focusY, camera.focusZ = bounds.centerX, bounds.centerY, bounds.centerZ
    camera.distance = math.max(1, bounds.diagonal * 2.5)
    applyCamera()
end

local function resetCameraView()
    local camera = State.project.viewport
    camera.azimuth, camera.elevation = 0.3, 0.3
    if State.asset then
        fitCameraToAsset(State.asset)
        return
    end
    camera.distance = 500
    camera.focusX, camera.focusY, camera.focusZ = 0, 0, 0
    applyCamera()
end

local function buildPrimitivePreview(instance)
    local key = Model.instanceKey(instanceFrame(instance), instanceSubset(instance))
    local buildOk, asset, buildError = dpCall(function()
        return PrimitiveOps.build(function() return meshDebug:new() end, instance.primitive)
    end)
    if not buildOk or not asset then return nil, tostring(buildError or asset or L('mfe_preview_failed')) end
    configurePrimitivePreviewRenderState(asset, instance.primitive)
    applyProjectMaterial(asset)
    applyPrimitiveProjectNormals(asset, instance)
    applyPrimitiveProjectUvs(asset, instance)
    applyPrimitiveProjectTextures(asset, instance)
    local path, saveError = saveAssetPreview(asset)
    if not path then return nil, tostring(saveError or L('mfe_preview_failed')) end
    State.primitiveAssets[key] = asset
    State.primitivePreviewPaths[key] = path
    State.primitiveInstanceBounds[key] = boundsOfAsset(asset, 1, 1)
    return asset, path
end

local function inversionNeedsPreviewWinding(transform)
    if not transform then return false end
    local count = (transform.invertX and 1 or 0) + (transform.invertY and 1 or 0) +
        (transform.invertZ and 1 or 0)
    return count % 2 == 1
end

local function buildWindingPreview(sourceAsset, sourceFrame, sourceSubset, transform)
    local sourcePath, sourceError = saveAssetPreview(sourceAsset)
    if not sourcePath then return nil, sourceError end

    local copy = meshDebug:new()
    local loaded, loadError = dpCall(function() return copy:load(sourcePath) end)
    os.remove(sourcePath)
    if not loaded then return nil, tostring(loadError or L('mfe_preview_failed')) end

    local applied, applyError = dpCall(function()
        MeshTransform.applyPreviewWinding(copy, {
            frame = sourceFrame,
            subset = sourceSubset,
            invertX = transform.invertX,
            invertY = transform.invertY,
            invertZ = transform.invertZ,
        })
        return true
    end)
    if not applied then return nil, tostring(applyError or L('mfe_preview_failed')) end

    local previewPath, saveError = saveAssetPreview(copy)
    copy = nil
    if not previewPath then return nil, tostring(saveError or L('mfe_preview_failed')) end
    return previewPath
end

local function installPreview(sourcePath, previewAssetPath, asset, temporaryPath, fitCamera)
    destroyPreview()
    State.asset = asset
    State.previewPath = temporaryPath
    State.frameBoundsCache = {}
    State.externalAssets = {}
    State.externalInstanceBounds = {}
    State.externalPreviewPaths = {}
    State.externalSourceHasNormals = {}
    State.primitiveAssets = {}
    State.primitiveInstanceBounds = {}
    State.primitivePreviewPaths = {}
    State.invertedPreviewPaths = {}
    State.assetBounds = cacheAllFrameBounds()
    local frameCount = asset:getTotalFrame() or 0
    if sourcePath ~= '' then
        Model.syncInstances(State.project, frameCount, function(frame)
            return asset:getTotalSubset(frame) or 0
        end, sourcePath)
    end
    State.previewInstances = {}
    State.previewInstanceList = {}
    local loadedPreviewCount = 0
    debugLog(string.format('[mesh_frame_editor] installing %d project instance(s), base frame count %d',
        #(State.project.instances or {}), frameCount))
    for _, instance in ipairs(State.project.instances or {}) do
        local instancePreviewPath = previewAssetPath
        local origin = instance.origin
        local sourceFrame = origin and origin.group == 'base' and origin.frame or instanceFrame(instance)
        local sourceSubset = origin and origin.group == 'base' and origin.subset or instanceSubset(instance)
        local sourceAsset = asset
        if primitiveInstance(instance) then
            sourceFrame, sourceSubset = 1, 1
            sourceAsset, instancePreviewPath = buildPrimitivePreview(instance)
            if not sourceAsset then
                local message = L('mfe_preview_failed')
                setStatus(message, true)
                destroyPreview()
                return false, message
            end
        elseif importedInstance(instance) then
            local sourcePath = instance.origin.path
            instancePreviewPath = sourcePath
            sourceFrame = instance.origin.frame
            sourceSubset = instance.origin.subset
            sourceAsset = State.externalAssets[sourcePath]
            if not sourceAsset then
                sourceAsset = meshDebug:new()
                local sourceLoaded, sourceError = dpCall(function()
                    local directory = sourcePath:match('^(.*)[/\\]')
                    if directory then mbm.addPath(directory) end
                    return sourceAsset:load(sourcePath)
                end)
                if not sourceLoaded then
                    local message = L('mfe_import_failed') .. ': ' .. tostring(sourceError or sourcePath)
                    setStatus(message, true)
                    sourceAsset = nil
                    destroyPreview()
                    return false, message
                end
                local sourceMaterialOk, sourceMaterial = dpCall(function()
                    return sourceAsset:getMaterial()
                end)
                local materialChanged = not sourceMaterialOk or
                    not Material.equal(projectMaterial(), sourceMaterial)
                State.externalAssets[sourcePath] = sourceAsset
                local infoOk, info = dpCall(function() return meshDebug:getInfo(sourcePath) end)
                State.externalSourceHasNormals[sourcePath] = infoOk and info and info.hasNormal == true or false
                applyProjectMaterial(sourceAsset)
                applyProjectNormals(sourceAsset, sourcePath, 'imported')
                applyProjectUvs(sourceAsset, sourcePath, 'imported')
                applyProjectTextures(sourceAsset, sourcePath, 'imported')
                if materialChanged or normalPreviewChanged() or uvPreviewChanged() or texturePreviewChanged() then
                    local externalPreview, previewError = saveAssetPreview(sourceAsset)
                    if not externalPreview then
                        setStatus(L('mfe_preview_failed') .. ': ' .. tostring(previewError or sourcePath), true)
                        destroyPreview()
                        return false, State.status
                    end
                    State.externalPreviewPaths[sourcePath] = externalPreview
                end
            end
            instancePreviewPath = State.externalPreviewPaths[sourcePath] or sourcePath
            State.externalInstanceBounds[Model.instanceKey(instanceFrame(instance), instanceSubset(instance))] =
                boundsOfAsset(sourceAsset, sourceFrame, sourceSubset)
        end
        local instanceTransform = instance.transform
        if inversionNeedsPreviewWinding(instanceTransform) then
            local invertedPreview, inversionError = buildWindingPreview(sourceAsset, sourceFrame,
                sourceSubset, instanceTransform)
            if not invertedPreview then
                local message = L('mfe_preview_failed') .. ': ' .. tostring(inversionError or '')
                setStatus(message, true)
                destroyPreview()
                return false, message
            end
            local instanceKey = Model.instanceKey(instanceFrame(instance), instanceSubset(instance))
            State.invertedPreviewPaths[instanceKey] = invertedPreview
            instancePreviewPath = invertedPreview
        end
        local subsetCount = sourceAsset:getTotalSubset(sourceFrame) or 0
        if sourceFrame <= (sourceAsset:getTotalFrame() or 0) and sourceSubset <= subsetCount then
            local preview = mesh:new('3d')
            previewObjects[preview] = true
            local callOk, loaded = dpCall(function()
                return meshDebug:loadMeshPreview(preview, instancePreviewPath, sourceFrame, sourceSubset)
            end)
            if not callOk or not loaded then
                local message = string.format('%s (frame %d, subset %d, path %s)',
                    L('mfe_preview_failed'), sourceFrame, sourceSubset, tostring(instancePreviewPath))
                setStatus(message, true)
                print('[mesh_frame_editor] ' .. State.status)
                destroyPreview()
                return false, message
            end
            preview.alwaysRender = true
            -- alwaysRender enables rendering in the engine; set visible after it
            -- so a soft-removed instance remains hidden after a preview reload.
            preview.visible = instanceViewportRenderable(instance)
            local entry = {
                object = preview,
                instance = instance,
            }
            local key = Model.instanceKey(instanceFrame(instance), instanceSubset(instance))
            State.previewInstances[key] = entry
            State.previewInstanceList[#State.previewInstanceList + 1] = entry
            loadedPreviewCount = loadedPreviewCount + 1
            local originGroup = instance.origin and instance.origin.group or 'external'
            debugLog(string.format('[mesh_frame_editor] preview group %s destination frame %d subset %d <- %s frame %d subset %d',
                tostring(originGroup), instanceFrame(instance), instanceSubset(instance), tostring(instancePreviewPath),
                sourceFrame, sourceSubset))
        end
    end
    for _, bounds in pairs(State.externalInstanceBounds) do
        State.assetBounds = mergeBounds(State.assetBounds, bounds)
    end
    for _, bounds in pairs(State.primitiveInstanceBounds) do
        State.assetBounds = mergeBounds(State.assetBounds, bounds)
    end
    State.assetBounds = finalizeBounds(State.assetBounds)
    debugLog(string.format('[mesh_frame_editor] loaded %d mesh preview instance(s) from %s',
        loadedPreviewCount, tostring(sourcePath)))
    if frameCount > 0 and loadedPreviewCount == 0 then
        local message = L('mfe_preview_failed') .. ' (no renderable frame/subset instance)'
        setStatus(message, true)
        print('[mesh_frame_editor] ' .. State.status)
        destroyPreview()
        return false, message
    end
    State.scaleDraft.selectionKey = nil
    normalizeSelection()
    applyDraftToPreview()
    State.uvPreviewDirty = State.uvPreviewOnly == true
    showSelectedMarker()
    State.gizmoDirty = true
    if fitCamera then fitCameraToAsset(asset) end
    return true
end

local function reloadPrimitiveOnlyProject()
    local definition
    for _, instance in ipairs(State.project.instances or {}) do
        if primitiveInstance(instance) and not instanceRemoved(instance) then
            definition = instance.primitive
            break
        end
    end
    if not definition and #(State.project.instances or {}) == 0 then
        destroyPreview()
        return true
    end
    local asset
    if definition then
        local buildOk, builtAsset, buildError = dpCall(function()
            return PrimitiveOps.build(function() return meshDebug:new() end, definition)
        end)
        if not buildOk or not builtAsset then
            return false, tostring(buildError or builtAsset or L('mfe_preview_failed'))
        end
        asset = builtAsset
    else
        asset = meshDebug:new()
    end
    applyProjectMaterial(asset)
    local boundaryState = BinaryImport.Boundaries.ensureState(State.project)
    if #boundaryState.shapes > 0 then
        dpCall(function() asset:setPhysicsColliders(BinaryImport.Boundaries.copyShapes(boundaryState.shapes)) end)
    end
    local loaded, loadError = installPreview('', '', asset, nil, false)
    if not loaded then
        return false, loadError
    end
    return true
end

saveAssetPreview = function(asset)
    local path = tUtil.getTemporaryFilePath('_mesh_frame_preview.msh')
    local ok, saved = dpCall(function() return asset:save(path, false, false) end)
    if not ok or not saved then
        os.remove(path)
        return nil, L('mfe_preview_failed')
    end
    dpCall(function() meshDebug:fakeRelease(path) end)
    return path
end

rebuildPrimitiveDraftPreview = function()
    if not State or not State.primitive.preview then
        destroyPrimitiveDraftPreview()
        return true
    end
    local definition = PrimitiveOps.definition(State.primitive.kind, State.primitive)
    local buildOk, asset, buildError = dpCall(function()
        return PrimitiveOps.build(function() return meshDebug:new() end, definition)
    end)
    if not buildOk or not asset then
        destroyPrimitiveDraftPreview()
        return false, tostring(buildError or asset or L('mfe_preview_failed'))
    end
    configurePrimitivePreviewRenderState(asset, definition)
    applyProjectMaterial(asset)
    local previewTexture = ensurePrimitivePreviewTexture()
    if previewTexture then
        local textureCallOk, textureApplied = dpCall(function()
            return asset:setTexture(1, 1, previewTexture)
        end)
        if not textureCallOk or textureApplied == false then
            print('[mesh_frame_editor] could not apply primitive preview texture')
        end
    end
    local path, saveError = saveAssetPreview(asset)
    if not path then
        destroyPrimitiveDraftPreview()
        return false, tostring(saveError or L('mfe_preview_failed'))
    end
    local preview = mesh:new('3d')
    local loadedOk, loaded = dpCall(function()
        return meshDebug:loadMeshPreview(preview, path, 1, 1)
    end)
    if not loadedOk or not loaded then
        dpCall(function() meshDebug:loadMeshPreview(preview, nil) end)
        pcall(function() preview:destroy() end)
        dpCall(function() meshDebug:fakeRelease(path) end)
        os.remove(path)
        return false, L('mfe_preview_failed')
    end
    preview.alwaysRender = true
    preview.visible = true
    destroyPrimitiveDraftPreview()
    State.primitiveDraftPreview = preview
    State.primitiveDraftPath = path
    State.primitiveDraftActive = true
    rebuildPrimitivePointHandles(definition)
    return true
end

BinaryImport.ensureCaptureInstances = function(sourcePath, captureIndex, captureResult)
    local operation = State.project.captures[captureIndex]
    if not operation or not captureResult then return end
    for _, subset in ipairs(captureResult.created or {}) do
        local destinationFrame = operation.destinationFrame or operation.frame
        local instance = Model.findInstance(State.project, destinationFrame, subset)
        if not instance then
            instance = Model.newInstance(destinationFrame, subset)
            instance.origin = {
                path = sourcePath,
                frame = destinationFrame,
                subset = subset,
                group = 'capture:' .. tostring(captureIndex),
            }
            State.project.instances[#State.project.instances + 1] = instance
        end
    end
end

BinaryImport.clearCaptureInstances = function()
    local retained = {}
    for _, instance in ipairs(State.project.instances or {}) do
        local group = tostring(instance.origin and instance.origin.group or '')
        if not group:match('^capture:') then retained[#retained + 1] = instance end
    end
    State.project.instances = retained
end

BinaryImport.applyCaptures = function(asset, sourcePath, syncInstances)
    local captures = Model.ensureCaptures(State.project)
    for index, operation in ipairs(captures) do
        if operation.sourcePath == sourcePath then
            if operation.kind == 'slice' then
                local okAnalysis, analysis, analysisError = dpCall(BinaryImport.Slice.analyze,
                    asset, operation, dpCall)
                if not okAnalysis or not analysis then
                    return false, tostring(analysisError or analysis or L('mfe_slice_analysis_failed'))
                end
                local okApply, result, applyError = dpCall(BinaryImport.Slice.apply,
                    asset, analysis, dpCall)
                if not okApply or not result then
                    local message = applyError == 'capture_weights_failed' and L('capture_weights_failed') or
                        applyError == 'slice_no_two_sides' and L('mfe_slice_no_two_sides') or
                        applyError or result or L('mfe_slice_apply_failed')
                    return false, tostring(message)
                end
                operation.resultFaces = result.faces
                operation.resultSubsets = result.subsets
                if syncInstances then BinaryImport.ensureCaptureInstances(sourcePath, index, result) end
            else
            local okAnalysis, analysis, analysisError = dpCall(BinaryImport.Capture.analyze,
                asset, operation, dpCall)
            if not okAnalysis or not analysis then
                return false, tostring(analysisError or analysis or L('mfe_capture_analysis_failed'))
            end
            local selected
            if operation.auto then
                selected = analysis.algorithms[1] and analysis.algorithms[1].resolved
            else
                for _, algorithm in ipairs(analysis.algorithms or {}) do
                    if algorithm.id == operation.algorithm then selected = algorithm.resolved; break end
                end
            end
            if not selected or not selected.groups or #selected.groups == 0 or selected.faces <= 0 then
                return false, L('mfe_capture_no_faces')
            end
            local okApply, result, applyError = dpCall(BinaryImport.Capture.apply,
                asset, selected, dpCall)
            if not okApply or not result then
                local message = applyError == 'capture_weights_failed' and L('capture_weights_failed') or
                    applyError == 'mfe_capture_morph_unsupported' and L('mfe_capture_morph_unsupported') or
                    applyError == 'mfe_capture_articulated_unsupported' and L('mfe_capture_articulated_unsupported') or
                    applyError or result or L('mfe_capture_apply_failed')
                return false, tostring(message)
            end
            operation.resultFaces = result.faces
            operation.resultSubsets = result.subsets
            if syncInstances then BinaryImport.ensureCaptureInstances(sourcePath, index, result) end
            end
        end
    end
    return true
end

local function loadSource(path, resetSelection, resetOperations, fitCamera)
    local sourcePath = path
    local directory = sourcePath:match('^(.*)[/\\]')
    if directory then mbm.addPath(directory) end
    local asset = meshDebug:new()
    local loaded, loadError = dpCall(function() return asset:load(sourcePath) end)
    if not loaded then
        return false, tostring(loadError or L('mfe_load_failed'))
    end
    local sourceMaterialOk, sourceMaterial = dpCall(function()
        return asset:getMaterial()
    end)
    local sourceBoundaries = BinaryImport.Boundaries.fetch(asset, dpCall) or {}
    local boundaryState = BinaryImport.Boundaries.ensureState(State.project)
    local adoptSourceBoundaries = resetOperations or
        (State.project.sourcePath == '' and #boundaryState.shapes == 0)
    if adoptSourceBoundaries then
        boundaryState.shapes = BinaryImport.Boundaries.copyShapes(sourceBoundaries)
        boundaryState.sources = {}
    end
    local boundariesChanged = not BinaryImport.Boundaries.equal(boundaryState.shapes, sourceBoundaries)
    if #boundaryState.shapes > 0 then
        dpCall(function() asset:setPhysicsColliders(BinaryImport.Boundaries.copyShapes(boundaryState.shapes)) end)
    end
    if resetOperations and sourceMaterialOk and sourceMaterial then
        State.project.material = Material.copy(sourceMaterial)
        State.materialDraft = Material.copy(State.project.material)
    end
    local materialChanged = not sourceMaterialOk or
        not Material.equal(projectMaterial(), sourceMaterial)
    applyProjectMaterial(asset)
    if resetOperations then
        State.project.operations = {}
        State.project.normals = Model.newNormals()
        State.project.uv = Model.newUvs()
        State.project.captures = Model.newCaptures()
        State.project.instances = {}
    end
    local applied, applyError = dpCall(function()
        Operations.applyAll(asset, State.project.operations)
        return true
    end)
    if not applied then
        asset = nil
        return false, tostring(applyError or L('mfe_load_failed'))
    end
    local capturesApplied, capturesError = dpCall(BinaryImport.applyCaptures, asset, sourcePath, true)
    if not capturesApplied then
        asset = nil
        return false, tostring(capturesError or L('mfe_capture_apply_failed'))
    end
    local sourceInfoOk, sourceInfo = dpCall(function()
        return meshDebug:getInfo(sourcePath)
    end)
    State.sourceHasNormals = sourceInfoOk and sourceInfo and sourceInfo.hasNormal == true or false
    local normalsApplied, normalsError = dpCall(function()
        applyProjectNormals(asset, sourcePath, 'base')
        return true
    end)
    if not normalsApplied then
        asset = nil
        return false, tostring(normalsError or L('mfe_load_failed'))
    end
    local uvsApplied, uvsError = dpCall(function()
        applyProjectUvs(asset, sourcePath, 'base')
        return true
    end)
    if not uvsApplied then
        asset = nil
        return false, tostring(uvsError or L('mfe_load_failed'))
    end
    local texturesApplied, texturesError = dpCall(function()
        applyProjectTextures(asset, sourcePath, 'base')
        return true
    end)
    if not texturesApplied then
        asset = nil
        return false, tostring(texturesError or L('mfe_load_failed'))
    end
    local previewPath = sourcePath
    local temporaryPath
    if materialChanged or boundariesChanged or #(State.project.operations or {}) > 0 or
            #(State.project.captures or {}) > 0 or normalPreviewChanged() or uvPreviewChanged() or
            texturePreviewChanged() then
        previewPath, applyError = saveAssetPreview(asset)
        if not previewPath then
            asset = nil
            return false, applyError
        end
        temporaryPath = previewPath
    end
    local previousSourcePath = State.project.sourcePath
    local previousInstances
    if previousSourcePath == '' and not resetOperations then
        previousInstances = Model.copy(State.project.instances)
        relocatePrimitiveInstancesForSource(asset)
    end
    State.project.sourcePath = sourcePath
    local previewOk, previewError = installPreview(sourcePath, previewPath, asset, temporaryPath, fitCamera ~= false)
    if not previewOk then
        if previousInstances then State.project.instances = previousInstances end
        State.project.sourcePath = previousSourcePath
        if temporaryPath then os.remove(temporaryPath) end
        asset = nil
        return false, previewError
    end
    if resetSelection then
        State.project.selectedFrame = 1
        State.project.selectedSubset = 1
    end
    if resetOperations then State.binaryMaterial = Material.copy(projectMaterial()) end
    State.sourceInfo = sourceInfoOk and sourceInfo or {}
    normalizeSelection()
    resetTransformDraft()
    State.modified = true
    setStatus(L('mfe_mesh_loaded') .. ': ' .. tUtil.getShortName(sourcePath))
    return true
end

reloadProjectAsset = function()
    if State.project.sourcePath == '' then
        return reloadPrimitiveOnlyProject()
    end
    local loaded, errorMessage = loadSource(State.project.sourcePath, false, false, false)
    if not loaded then
        setWarningStatus(errorMessage)
        return false
    end
    return true
end

local function normalTargetRef(frame, subset)
    if not State.asset or frame < 1 or subset < 1 then return nil end
    local instance = Model.findInstance(State.project, frame, subset)
    if not instance or instanceRemoved(instance) then return nil end
    if primitiveInstance(instance) then
        local key = Model.instanceKey(frame, subset)
        local primitiveAsset = State.primitiveAssets and State.primitiveAssets[key]
        if not primitiveAsset then return nil end
        return {
            instance = instance,
            asset = primitiveAsset,
            destinationFrame = frame,
            destinationSubset = subset,
            sourcePath = nil,
            sourceFrame = 1,
            sourceSubset = 1,
            kind = 'primitive',
        }
    end
    local origin = instance.origin
    if importedInstance(instance) then
        local sourcePath = origin and origin.path
        local sourceAsset = sourcePath and State.externalAssets[sourcePath]
        if not sourceAsset then return nil end
        return {
            instance = instance,
            asset = sourceAsset,
            destinationFrame = frame,
            destinationSubset = subset,
            sourcePath = sourcePath,
            sourceFrame = origin.frame,
            sourceSubset = origin.subset,
            kind = 'imported',
        }
    end
    local captureOrigin = origin and tostring(origin.group or ''):match('^capture:') ~= nil
    local sourceFrame = origin and (origin.group == 'base' or captureOrigin) and origin.frame or frame
    local sourceSubset = origin and (origin.group == 'base' or captureOrigin) and origin.subset or subset
    return {
        instance = instance,
        asset = State.asset,
        destinationFrame = frame,
        destinationSubset = subset,
        sourcePath = State.project.sourcePath,
        sourceFrame = sourceFrame,
        sourceSubset = sourceSubset,
        kind = origin and origin.group == 'base' and 'base' or 'capture',
    }
end

local function normalHasNormals()
    local normals = normalState()
    if normals.mode == 'remove' then return false end
    if normals.mode == 'add' or next(normals.edits) ~= nil then return true end
    if State.sourceHasNormals == true then return true end
    for _, hasNormals in pairs(State.externalSourceHasNormals or {}) do
        if hasNormals == true then return true end
    end
    for _, instance in ipairs(State.project.instances or {}) do
        if primitiveInstance(instance) and instanceRenderable(instance) then
            local key = Model.instanceKey(instanceFrame(instance), instanceSubset(instance))
            if State.primitiveAssets and State.primitiveAssets[key] then return true end
        end
    end
    return false
end

local function normalSelectedTarget()
    if not State.asset then return nil end
    local frame = tonumber(State.project.selectedFrame) or 0
    local subset = tonumber(State.project.selectedSubset) or 0
    if frame < 1 or subset < 1 then return nil end
    return normalTargetRef(frame, subset)
end

local function normalTargets(scope)
    local targets = {}
    if not State.asset then return targets end
    local selected = normalSelectedTarget()
    if not selected then return targets end
    if scope == 'subset' then
        targets[1] = selected
        return targets
    end
    local firstFrame = scope == 'all' and 1 or selected.destinationFrame
    local lastFrame = scope == 'all' and math.huge or selected.destinationFrame
    for _, instance in ipairs(State.project.instances or {}) do
        local targetFrame = tonumber(instanceFrame(instance)) or 0
        local targetSubset = instanceSubset(instance)
        if targetFrame >= firstFrame and targetFrame <= lastFrame and
                not instanceRemoved(instance) and targetSubset and
                normalTargetRef(targetFrame, targetSubset) then
            targets[#targets + 1] = normalTargetRef(targetFrame, targetSubset)
        end
    end
    table.sort(targets, function(left, right)
        if left.destinationFrame == right.destinationFrame then
            return left.destinationSubset < right.destinationSubset
        end
        return left.destinationFrame < right.destinationFrame
    end)
    return targets
end

local function appendNormalEdits(edits, target)
    local normals = normalState()
    for _, edit in ipairs(edits or {}) do
        local destinationFrame = target.destinationFrame or edit.frame
        local destinationSubset = target.destinationSubset or edit.subset
        normals.edits[NormalOps.key(destinationFrame, destinationSubset, edit.vertex)] = {
            frame = destinationFrame, subset = destinationSubset, vertex = edit.vertex,
            sourcePath = target.sourcePath,
            sourceFrame = target.sourceFrame,
            sourceSubset = target.sourceSubset,
            kind = target.kind,
            nx = edit.nx, ny = edit.ny, nz = edit.nz,
        }
    end
end

local function refreshNormalPreview(before)
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_transform_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    State.normalPages = {}
    State.normalPageCache = {}
    State.normalGeometryCache = {}
    State.normalCacheVersion = (State.normalCacheVersion or 0) + 1
    if State.normalViz then State.normalViz.dirty = true end
    State.gizmoDirty = true
    return true
end

local function setNormalMode(mode)
    if hasPendingTransform() then return false end
    local normals = normalState()
    if normals.mode == mode then return false end
    local before = Model.copy(State.project)
    normals.mode = mode
    normals.edits = {}
    if not refreshNormalPreview(before) then return false end
    History.commit(State.history, before)
    State.modified = true
    setStatus(mode == 'remove' and L('remove_normals') or L('add_normals'))
    return true
end

local function applyNormalAction(action, scope, targetFrame, targetSubset)
    if hasPendingTransform() then return false end
    if not normalHasNormals() then
        setWarningStatus(L('mfe_normal_no_target'))
        return false
    end
    local targets = targetFrame and {normalTargetRef(targetFrame, targetSubset)} or normalTargets(scope)
    if targets[1] == nil then targets = {} end
    if #targets == 0 then
        setWarningStatus(L('mfe_normal_no_target'))
        return false
    end
    local before = Model.copy(State.project)
    local changed = 0
    for _, target in ipairs(targets) do
        local ok, edits, count = dpCall(function()
            return NormalOps.applySubset(target.asset, target.sourceFrame, target.sourceSubset,
                normalState(), action)
        end)
        if not ok then return false end
        appendNormalEdits(edits, target)
        changed = changed + count
    end
    if changed == 0 then
        setStatus(string.format(L('mfe_normal_changed_fmt'), 0))
        return false
    end
    if not refreshNormalPreview(before) then return false end
    History.commit(State.history, before)
    State.modified = true
    setStatus(string.format(L('mfe_normal_changed_fmt'), changed))
    return true
end

local function normalPageData(target, page)
    local key = NormalOps.key(target.destinationFrame, target.destinationSubset, page)
    local cached = State.normalPageCache[key]
    if cached and cached.version == State.normalCacheVersion then return cached end
    local count = target.asset:getTotalVertex(target.sourceFrame, target.sourceSubset) or 0
    local first = (page - 1) * 100 + 1
    local last = math.min(count, first + 99)
    local values = {}
    if first <= last then
        local ok, loaded = dpCall(function()
            return target.asset:getVertex(target.sourceFrame, target.sourceSubset, first, last - first + 1)
        end)
        if ok and loaded then
            values = count == 1 and {loaded} or loaded
        end
    end
    cached = {version = State.normalCacheVersion, count = count, first = first,
        last = last, values = values}
    State.normalPageCache[key] = cached
    return cached
end

local function normalGeometryData(target)
    local key = NormalOps.key(target.destinationFrame, target.destinationSubset, 0)
    local cached = State.normalGeometryCache[key]
    if cached and cached.version == State.normalCacheVersion then return cached.values end
    local ok, values = dpCall(function()
        return NormalOps.geometry(target.asset, target.sourceFrame, target.sourceSubset)
    end)
    if not ok then values = {} end
    State.normalGeometryCache[key] = {version = State.normalCacheVersion, values = values}
    return values
end

local function commitNormalVertex(target, vertex, value)
    local before = Model.copy(State.project)
    local normals = normalState()
    normals.edits[NormalOps.key(target.destinationFrame, target.destinationSubset, vertex)] = {
        frame = target.destinationFrame, subset = target.destinationSubset, vertex = vertex,
        sourcePath = target.sourcePath,
        sourceFrame = target.sourceFrame,
        sourceSubset = target.sourceSubset,
        kind = target.kind,
        nx = value.nx, ny = value.ny, nz = value.nz,
    }
    local ok, current = dpCall(function()
        return target.asset:getVertex(target.sourceFrame, target.sourceSubset, vertex)
    end)
    if not ok then return false end
    if not current then return false end
    current.nx, current.ny, current.nz = value.nx, value.ny, value.nz
    local written = dpCall(function()
        return target.asset:setVertex(target.sourceFrame, target.sourceSubset, vertex, current)
    end)
    if not written then return false end
    if not refreshNormalPreview(before) then return false end
    History.commit(State.history, before)
    State.modified = true
    return true
end

local function flipNormalVertex(target, vertex, value)
    return commitNormalVertex(target, vertex, {
        nx = -(value.nx or 0), ny = -(value.ny or 0), nz = -(value.nz or 0),
    })
end

local function applyNormalVertex(target, vertex)
    local before = Model.copy(State.project)
    local ok, edit = dpCall(function()
        return NormalOps.applyVertex(target.asset, target.sourceFrame, target.sourceSubset, vertex, normalState())
    end)
    if not ok then return false end
    if not edit then return false end
    appendNormalEdits({edit}, target)
    if not refreshNormalPreview(before) then return false end
    History.commit(State.history, before)
    State.modified = true
    return true
end

local function normalStatusText(value, geometry)
    local nx, ny, nz = value.nx or 0, value.ny or 0, value.nz or 0
    local length = math.sqrt(nx * nx + ny * ny + nz * nz)
    if length <= 1e-8 then return L('normal_status_zero'), {r = 0.65, g = 0.65, b = 0.65, a = 1} end
    if geometry then
        local dot = (nx / length) * geometry.x + (ny / length) * geometry.y +
            (nz / length) * geometry.z
        if dot <= 0 then return L('normal_status_flipped'), {r = 1, g = 0.3, b = 0.3, a = 1} end
    end
    return L('normal_status_ok'), {r = 0.3, g = 1, b = 0.3, a = 1}
end

local function updateNormalVisualization(visible, hasNormals)
    if not visible or not State.asset or not hasNormals then
        NormalVisual.destroy(State, dpCall)
        return
    end
    if State.normalViz and not State.normalViz.dirty then return end
    NormalVisual.rebuild(State, {
        project = State.project,
        hasNormals = hasNormals,
        normalOps = NormalOps,
        targetRef = normalTargetRef,
        instanceFrame = instanceFrame,
        instanceSubset = instanceSubset,
        instanceRenderable = instanceViewportRenderable,
        sourceBoundsForInstance = sourceBoundsForInstance,
        effectiveInstanceTransform = effectiveInstanceTransform,
        transformPoint = transformPoint,
        dpCall = dpCall,
    })
end

local function applyTransform()
    if not State.asset or Operations.isIdentity(State.transform) then return false end
    local before = Model.copy(State.project)
    local changed = false
    local targetCount = 0
    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    local selectedSubset = tonumber(State.project.selectedSubset) or 0
    local editAllFrames = State.project.frameScope == 'all'
    local editAllSubsets = State.project.subsetScope == 'all'
    local globalPivot = State.project.subsetScope == 'all' and frameTransformPivot(selectedFrame) or nil
    for _, instance in ipairs(State.project.instances or {}) do
        local frameMatches = editAllFrames or tonumber(instanceFrame(instance)) == selectedFrame
        local subsetMatches = editAllSubsets or instanceSubset(instance) == selectedSubset
        if not instanceRemoved(instance) and frameMatches and subsetMatches then
            local base = instance.transform or Operations.newTransform()
            instance.transform = globalPivot and applyGlobalFrameTransform(instance, base, State.transform,
                globalPivot) or composeTransforms(base, State.transform)
            changed = true
            targetCount = targetCount + 1
        end
    end
    if not changed then
        setWarningStatus(L('mfe_transform_failed'))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_transform_applied'))
    debugLog(string.format('[mesh_frame_editor] applied transform to %d instance(s) frame=%d subset=%d frameScope=%s subsetScope=%s',
        targetCount, selectedFrame, selectedSubset, tostring(State.project.frameScope),
        tostring(State.project.subsetScope)))
    State.gizmoDirty = true
    showSelectedMarker()
    resetTransformDraft()
    applyDraftToPreview()
    return true
end

local function applyInversion()
    local draft = State.invertDraft
    if not State.asset or not draft or not (draft.invertX or draft.invertY or draft.invertZ) then
        return false
    end
    local before = Model.copy(State.project)
    local appliedDraft = {
        invertX = draft.invertX == true,
        invertY = draft.invertY == true,
        invertZ = draft.invertZ == true,
    }
    local changed = false
    local targetCount = 0
    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    local selectedSubset = tonumber(State.project.selectedSubset) or 0
    local editAllFrames = State.project.frameScope == 'all'
    local editAllSubsets = State.project.subsetScope == 'all'
    local inversion = Operations.newTransform()
    inversion.invertX = appliedDraft.invertX
    inversion.invertY = appliedDraft.invertY
    inversion.invertZ = appliedDraft.invertZ
    local inversionPivots = {}
    for _, instance in ipairs(State.project.instances or {}) do
        local frameMatches = editAllFrames or tonumber(instanceFrame(instance)) == selectedFrame
        local subsetMatches = editAllSubsets or instanceSubset(instance) == selectedSubset
        if not instanceRemoved(instance) and frameMatches and subsetMatches then
            local base = instance.transform or Operations.newTransform()
            local frame = instanceFrame(instance)
            local pivot
            if editAllSubsets then
                pivot = inversionPivots[frame]
                if pivot == nil then
                    pivot = sourceFramePivot(frame) or false
                    inversionPivots[frame] = pivot
                end
                if pivot == false then pivot = nil end
            else
                local bounds = sourceBoundsForInstance(instance)
                if bounds then
                    pivot = {
                        x = (bounds.minX + bounds.maxX) * 0.5,
                        y = (bounds.minY + bounds.maxY) * 0.5,
                        z = (bounds.minZ + bounds.maxZ) * 0.5,
                    }
                end
            end
            -- A subset individual must be inverted around its own AABB center.
            -- The frame pivot is used only when the whole frame is the target;
            -- using the origin here makes the mesh and its gizmo move apart.
            instance.transform = pivot and applyGlobalFrameTransform(instance, base, inversion, pivot) or
                composeTransforms(base, inversion)
            changed = true
            targetCount = targetCount + 1
        end
    end
    if not changed then
        setWarningStatus(L('mfe_transform_failed'))
        return false
    end
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        State.invertDraft = appliedDraft
        setWarningStatus(L('mfe_transform_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_inversion_applied'))
    debugLog(string.format('[mesh_frame_editor] applied inversion to %d instance(s) frame=%d subset=%d frameScope=%s subsetScope=%s',
        targetCount, selectedFrame, selectedSubset, tostring(State.project.frameScope),
        tostring(State.project.subsetScope)))
    State.gizmoDirty = true
    showSelectedMarker()
    -- reloadProjectAsset rebuilds odd-axis preview assets with corrected winding.
    -- Keep the axis choices visible so the action behaves like Mesh Debug; applying
    -- the same choices again toggles the committed inversion back.
    State.invertDraft = appliedDraft
    return true
end

local function transformTargetBounds()
    local selectedFrame = tonumber(State.project.selectedFrame) or 0
    if selectedFrame < 1 then return nil end
    if subsetSelectionActive() then
        local selectedInstance = Model.findInstance(State.project,
            selectedFrame, State.project.selectedSubset)
        if not selectedInstance or not instanceRenderable(selectedInstance) then return nil end
        return instanceBounds(selectedInstance)
    end
    return transformedFrameBounds(selectedFrame)
end

BinaryImport.articulatedPartAt = function(asset, frame, subset)
    if not asset or frame < 1 or subset < 1 then return nil end
    local okTotal, total = dpCall(function()
        return asset:getTotalArticulatedParts()
    end)
    if not okTotal or type(total) ~= 'number' or total < 1 then return nil end
    for index = 1, total do
        local okPart, partId, partFrame, partSubset, name = dpCall(function()
            return asset:getArticulatedPart(index)
        end)
        if okPart and partFrame == frame and partSubset == subset then
            return {id = partId, name = name or ''}
        end
    end
    return nil
end

BinaryImport.articulatedPartForInstance = function(instance)
    if not instance or primitiveInstance(instance) then return nil end
    local origin = instance.origin or {}
    local asset = State.asset
    local frame = instanceFrame(instance)
    local subset = instanceSubset(instance)
    if importedInstance(instance) then
        asset = State.externalAssets and State.externalAssets[origin.path]
        frame = tonumber(origin.frame) or 0
        subset = tonumber(origin.subset) or 0
    elseif origin.group == 'base' then
        frame = tonumber(origin.frame) or frame
        subset = tonumber(origin.subset) or subset
    end
    return BinaryImport.articulatedPartAt(asset, frame, subset)
end

BinaryImport.mergeArticulatedError = function(instance, part)
    local partName = part and part.name or ''
    local suffix = partName ~= '' and (' (' .. partName .. ')') or ''
    return string.format(L('mfe_merge_articulated_unsupported'),
        instanceFrame(instance), instanceSubset(instance), suffix)
end

local function clearInstanceMergeGroup(instance)
    local group = instance and instance.mergeGroup
    if group == nil then return false end
    for _, candidate in ipairs(State.project.instances or {}) do
        if candidate.mergeGroup == group then candidate.mergeGroup = nil end
    end
    return true
end

local function mergeSelectionKey(instance)
    return Model.instanceKey(instanceFrame(instance), instanceSubset(instance))
end

local function isMergeSelected(instance)
    return instance and State.frameMergeSelection[mergeSelectionKey(instance)] == true
end

local function selectedMergeInstances()
    local selected = {}
    local frames = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if not instanceRemoved(instance) and isMergeSelected(instance) then
            selected[#selected + 1] = instance
            frames[instanceFrame(instance)] = true
        end
    end
    return selected, frames
end

local function nextMergeGroup()
    local highest = 0
    for _, instance in ipairs(State.project.instances or {}) do
        highest = math.max(highest, tonumber(instance.mergeGroup) or 0)
    end
    return highest + 1
end

local function queueMergeSelectedSubsets()
    if hasPendingTransform() then return false end
    local selected, frames = selectedMergeInstances()
    local frameCount = 0
    local targetFrame
    for frame in pairs(frames) do
        frameCount = frameCount + 1
        targetFrame = frame
    end
    if #selected < 2 then
        setWarningStatus(L('mfe_merge_select_at_least_two'))
        return false
    end
    if frameCount ~= 1 then
        setWarningStatus(L('mfe_merge_same_frame_only'))
        return false
    end
    for _, instance in ipairs(selected) do
        local part = BinaryImport.articulatedPartForInstance(instance)
        if part then
            setWarningStatus(BinaryImport.mergeArticulatedError(instance, part))
            return false
        end
    end

    local before = Model.copy(State.project)
    local group = nextMergeGroup()
    for _, instance in ipairs(selected) do instance.mergeGroup = group end
    State.frameMergeSelection = {}
    History.commit(State.history, before)
    State.modified = true
    setStatus(string.format(L('mfe_merge_queued_fmt'), targetFrame, #selected))
    return true
end

local function removeQueuedMerge(group)
    if not group or group.id == nil then return false end
    local before = Model.copy(State.project)
    local removed = false
    for _, instance in ipairs(State.project.instances or {}) do
        if instance.mergeGroup == group.id then
            instance.mergeGroup = nil
            removed = true
        end
    end
    if not removed then return false end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_merge_queue_removed'))
    return true
end

local function setInstanceVisible(frame, subset, visible)
    if hasPendingTransform() then return false end
    local instance = Model.findInstance(State.project, frame, subset)
    if not instance or instanceVisible(instance) == visible then return false end
    local before = Model.copy(State.project)
    instance.visible = visible
    local entry = State.previewInstances[Model.instanceKey(frame, subset)]
    if entry and entry.object then entry.object.visible = instanceViewportRenderable(instance) end
    History.commit(State.history, before)
    State.modified = true
    State.markerDirty = true
    State.gizmoDirty = true
    if State.normalViz then State.normalViz.dirty = true end
    showSelectedMarker()
    return true
end

local function setInstanceRemoved(frame, subset, removed)
    if hasPendingTransform() then return false end
    local instance = Model.findInstance(State.project, frame, subset)
    if not instance or instanceRemoved(instance) == removed then return false end
    local before = Model.copy(State.project)
    if removed then clearInstanceMergeGroup(instance) end
    instance.removed = removed
    local entry = State.previewInstances[Model.instanceKey(frame, subset)]
    if entry and entry.object then entry.object.visible = instanceViewportRenderable(instance) end
    History.commit(State.history, before)
    State.modified = true
    State.markerDirty = true
    State.gizmoDirty = true
    if State.normalViz then State.normalViz.dirty = true end
    showSelectedMarker()
    if primitiveInstance(instance) then
        local loaded, loadError = reloadProjectAsset()
        if not loaded then
            setWarningStatus(tostring(loadError or L('mfe_preview_failed')))
            return false
        end
    end
    if removed and State.project.selectedFrame == frame and State.project.selectedSubset == subset and
            State.project.subsetScope == 'current' then
        normalizeSelection()
        resetTransformDraft()
        applyDraftToPreview()
    end
    setStatus(removed and L('mfe_subset_removed') or L('mfe_subset_restored'))
    return true
end

local function moveSelectedSubsetUp()
    if hasPendingTransform() then return false end
    local frame = tonumber(State.project.selectedFrame) or 0
    local subset = tonumber(State.project.selectedSubset) or 0
    if frame < 1 then return false end
    local current = Model.findInstance(State.project, frame, subset)
    local currentOrder = current and instanceOrder(current) or 0
    if not current or currentOrder <= 1 then return false end
    local ordered = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame then ordered[#ordered + 1] = instance end
    end
    table.sort(ordered, function(left, right)
        return instanceOrder(left) < instanceOrder(right)
    end)
    local currentPosition
    for position, instance in ipairs(ordered) do
        if instance == current then
            currentPosition = position
            break
        end
    end
    local previous = currentPosition and ordered[currentPosition - 1]
    if not currentPosition or not previous then return false end

    local before = Model.copy(State.project)
    for order, instance in ipairs(ordered) do Model.setSubsetOrder(instance, order) end
    Model.setSubsetOrder(current, currentPosition - 1)
    Model.setSubsetOrder(previous, currentPosition)
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_subset_moved'))
    return true
end

local function moveInstanceToFrame(instance, targetFrame)
    if hasPendingTransform() or not instance or instanceRemoved(instance) then return false end
    targetFrame = math.tointeger(targetFrame)
    local sourceFrame = tonumber(instanceFrame(instance)) or 0
    local sourceSubset = instanceSubset(instance)
    if not targetFrame or targetFrame < 1 or sourceFrame == targetFrame then return false end

    local targetSubset = projectFrameSubsetCount(targetFrame) + 1
    local before = Model.copy(State.project)
    clearInstanceMergeGroup(instance)
    State.frameMergeSelection = {}
    Model.setDestinationFrame(instance, targetFrame)
    Model.setSubsetOrder(instance, targetSubset)

    local normals = normalState()
    local movedEdits = {}
    for key, edit in pairs(normals.edits) do
        if edit.frame == sourceFrame and edit.subset == sourceSubset then
            movedEdits[#movedEdits + 1] = {key = key, edit = edit}
        end
    end
    for _, item in ipairs(movedEdits) do
        normals.edits[item.key] = nil
        item.edit.frame = targetFrame
        item.edit.subset = targetSubset
        normals.edits[NormalOps.key(targetFrame, targetSubset, item.edit.vertex)] = item.edit
    end

    State.project.selectedFrame = targetFrame
    State.project.selectedSubset = targetSubset
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_transform_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    State.normalPages = {}
    State.normalPageCache = {}
    State.normalGeometryCache = {}
    State.normalCacheVersion = (State.normalCacheVersion or 0) + 1
    if State.normalViz then State.normalViz.dirty = true end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_subset_frame_changed'))
    showSelectedMarker()
    State.gizmoDirty = true
    return true
end

local function orderedInstancesForFrame(frame)
    local result = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame then result[#result + 1] = instance end
    end
    table.sort(result, function(left, right)
        return instanceOrder(left) < instanceOrder(right)
    end)
    return result
end

local function destinationSubset(instance)
    local target = 0
    for _, candidate in ipairs(State.project.instances or {}) do
        if instanceFrame(candidate) == instanceFrame(instance) and not instanceRemoved(candidate) and
                instanceOrder(candidate) <= instanceOrder(instance) then
            target = target + 1
        end
    end
    return target
end

local function binaryDestinationSubset(instance)
    local target = 0
    for _, candidate in ipairs(State.project.instances or {}) do
        local origin = candidate.origin
        local represented = origin and origin.group == 'base' or importedMeshInstance(candidate)
        if instanceFrame(candidate) == instanceFrame(instance) and represented and
                instanceOrder(candidate) <= instanceOrder(instance) then
            target = target + 1
        end
    end
    return target
end

local function pendingMergeGroups()
    local byGroup = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if not instanceRemoved(instance) and instance.mergeGroup ~= nil then
            local group = byGroup[instance.mergeGroup]
            if not group then
                group = {id = instance.mergeGroup, frame = instanceFrame(instance), instances = {}}
                byGroup[instance.mergeGroup] = group
            elseif group.frame ~= instanceFrame(instance) then
                return nil, L('mfe_merge_same_frame_only')
            end
            group.instances[#group.instances + 1] = instance
        end
    end
    local result = {}
    for _, group in pairs(byGroup) do
        if #group.instances >= 2 then result[#result + 1] = group end
    end
    table.sort(result, function(left, right)
        if left.frame == right.frame then return left.id < right.id end
        return left.frame < right.frame
    end)
    return result
end

local function applyPendingSubsetMerges(working)
    local groups, groupError = pendingMergeGroups()
    if not groups then return false, groupError end
    local applied = {}
    for _, group in ipairs(groups) do
        local originalSubsets = {}
        for _, instance in ipairs(group.instances) do
            originalSubsets[#originalSubsets + 1] = destinationSubset(instance)
        end
        table.sort(originalSubsets)
        local uniqueSubsets = {}
        for _, subset in ipairs(originalSubsets) do
            if subset < 1 or subset > (working:getTotalSubset(group.frame) or 0) then
                return false, string.format(L('mfe_merge_binary_failed'), group.frame)
            end
            if uniqueSubsets[#uniqueSubsets] ~= subset then
                uniqueSubsets[#uniqueSubsets + 1] = subset
            end
        end
        if #uniqueSubsets >= 2 then
            local currentSubsets = {}
            for _, originalSubset in ipairs(uniqueSubsets) do
                local currentSubset = originalSubset
                for _, previous in ipairs(applied) do
                    if previous.frame == group.frame then
                        for subsetIndex = 2, #previous.subsets do
                            if previous.subsets[subsetIndex] < originalSubset then
                                currentSubset = currentSubset - 1
                            end
                        end
                    end
                end
                currentSubsets[#currentSubsets + 1] = currentSubset
            end
            for _, subset in ipairs(currentSubsets) do
                local part = BinaryImport.articulatedPartAt(working, group.frame, subset)
                if part then
                    local partName = part.name ~= '' and (' (' .. part.name .. ')') or ''
                    return false, string.format(L('mfe_merge_binary_articulated_unsupported'),
                        group.frame, subset, partName)
                end
            end
            local okMerge, merged = dpCall(function()
                return working:mergeSubsets(group.frame, currentSubsets)
            end)
            if not okMerge or not merged then
                return false, string.format(L('mfe_merge_binary_failed'), group.frame)
            end
            applied[#applied + 1] = {
                frame = group.frame,
                first = uniqueSubsets[1],
                subsets = uniqueSubsets,
            }
        end
    end
    return true
end

local function reorderBaseFrameInBinary(working, frame)
    local entries = {}
    for _, instance in ipairs(State.project.instances or {}) do
        local origin = instance.origin
        if instanceFrame(instance) == frame and origin and origin.group == 'base' then
            entries[#entries + 1] = instance
        end
    end
    table.sort(entries, function(left, right) return instanceOrder(left) < instanceOrder(right) end)
    if #entries < 2 then return true end

    local order = {}
    local total = working:getTotalSubset(frame) or 0
    for subset = 1, total do order[subset] = subset end
    for target, instance in ipairs(entries) do
        local desired = instance.origin.subset
        local current
        for position, sourceSubset in ipairs(order) do
            if sourceSubset == desired then current = position; break end
        end
        if not current then return false, L('mfe_import_failed') end
        while current > target do
            if not working:moveSubsetUp(frame, current) then return false, L('mfe_import_failed') end
            order[current], order[current - 1] = order[current - 1], order[current]
            current = current - 1
        end
    end
    return true
end

local function hasPendingBinaryUpdate()
    if not State.asset then return false end
    local mergeGroups = pendingMergeGroups()
    if not mergeGroups or #mergeGroups > 0 then return true end
    if State.project.sourcePath == '' then
        for _, instance in ipairs(State.project.instances or {}) do
            if primitiveInstance(instance) and not instanceRemoved(instance) then return true end
        end
        return false
    end
    if not State.binaryMaterial or not Material.equal(projectMaterial(), State.binaryMaterial) then return true end
    if #(State.project.operations or {}) > 0 then return true end
    if #(State.project.captures or {}) > 0 then return true end
    if normalPreviewChanged() then return true end
    if uvPreviewChanged() then return true end
    if texturePreviewChanged() then return true end
    for _, instance in ipairs(State.project.instances or {}) do
        if importedInstance(instance) and not instanceRemoved(instance) then return true end
        if primitiveInstance(instance) and not instanceRemoved(instance) then return true end
        if instanceRemoved(instance) or not Operations.isIdentity(instance.transform or Operations.newTransform()) then
            return true
        end
        if instanceOrder(instance) ~= instanceSubset(instance) then
            return true
        end
    end
    return false
end

BinaryImport.setPrompt = function(working, source, instance, sourceFrame, sourceSubset,
        targetFrame, targetSubset, errorMessage)
    local bones = {}
    local okReport, report = dpCall(function()
        return working:getSkeletonBindReport(false)
    end)
    if okReport and type(report) == 'table' and type(report.bones) == 'table' then
        bones = report.bones
    end
    local okTargetWeights, targetHasWeights = dpCall(function()
        return working:hasSkeletalVertexWeights()
    end)
    local okSourceWeights, sourceHasWeights = dpCall(function()
        return source:hasSkeletalVertexWeights()
    end)
    local hasSourceWeights = okSourceWeights and sourceHasWeights == true
    local hasTargetWeights = okTargetWeights and targetHasWeights == true
    if not hasSourceWeights and not hasTargetWeights then return false end
    State.binaryImportPrompt = {
        instance = instance,
        sourcePath = instance.origin and instance.origin.path or '',
        sourceFrame = sourceFrame,
        sourceSubset = sourceSubset,
        targetFrame = targetFrame,
        targetSubset = targetSubset,
        errorMessage = tostring(errorMessage or ''),
        sourceHasWeights = hasSourceWeights,
        targetHasWeights = hasTargetWeights,
        bones = bones,
        mode = instance.importMode or 'compatible',
        targetBone = instance.targetBone or 1,
    }
end

BinaryImport.copySubset = function(working, source, instance, targetFrame, targetSubset)
    local origin = instance.origin
    local sourceFrame = tonumber(origin.frame) or 0
    local sourceSubset = tonumber(origin.subset) or 0
    local mode = instance.importMode or 'compatible'
    local copied, copyError
    if mode == 'rigid' then
        copied, copyError = working:copySubsetFromRigid(targetFrame, source, sourceFrame,
            sourceSubset, math.max(1, tonumber(instance.targetBone) or 1))
    elseif mode == 'unskinned' then
        copied, copyError = working:copySubsetFromUnskinned(targetFrame, source,
            sourceFrame, sourceSubset)
    else
        copied, copyError = working:copySubsetFrom(targetFrame, source, sourceFrame, sourceSubset)
    end
    if copied and copied ~= 0 and copied ~= 4294967295 then return copied, nil end
    if mode == 'compatible' then
        copyError = copyError or L('mfe_import_compatible_failed')
        BinaryImport.setPrompt(working, source, instance, sourceFrame, sourceSubset,
            targetFrame, targetSubset, copyError)
    end
    return copied, copyError
end

BinaryImport.suggestOutputName = function()
    local sourcePath = State.project and State.project.sourcePath or ''
    if sourcePath ~= '' then
        local sourceName = tUtil.getShortName(sourcePath)
        local stem = sourceName:gsub('%.[mM][sS][hH]$', '')
        stem = stem:gsub('[%-_]updated$', '')
        if stem ~= '' then return stem .. '-updated.msh' end
    end

    local primitiveNames = {
        [1] = 'cube', [2] = 'sphere', [3] = 'cylinder', [4] = 'cone',
        [5] = 'pyramid', [6] = 'plane', [7] = 'torus', [8] = 'hemisphere',
        [9] = 'capsule', [10] = 'frustum', [11] = 'tube', [12] = 'revolution',
        [13] = 'extrusion',
    }
    local primitiveKind
    for _, instance in ipairs(State.project and State.project.instances or {}) do
        if primitiveInstance(instance) and not instanceRemoved(instance) then
            primitiveKind = instance.primitive and instance.primitive.kind
            break
        end
    end
    primitiveKind = primitiveKind or (State.primitive and State.primitive.kind)
    return (primitiveNames[tonumber(primitiveKind)] or 'mesh') .. '-updated.msh'
end

BinaryImport.suggestProjectName = function()
    local outputName = BinaryImport.suggestOutputName()
    local stem = outputName:gsub('%.[mM][sS][hH]$', '')
    stem = stem:gsub('[%-_]updated$', '')
    return stem .. '-project.mfmesh'
end

local function buildPrimitiveBinaryAsset(instance)
    local buildOk, asset, buildError = dpCall(function()
        return PrimitiveOps.build(function() return meshDebug:new() end, instance.primitive)
    end)
    if not buildOk or not asset then
        return nil, tostring(buildError or asset or L('mfe_update_binary_failed'))
    end
    applyProjectMaterial(asset)
    applyPrimitiveProjectNormals(asset, instance)
    applyPrimitiveProjectUvs(asset, instance)
    applyPrimitiveProjectTextures(asset, instance)
    local transform = Operations.copyTransform(instance.transform or Operations.newTransform())
    transform.frame, transform.subset = 1, 1
    if not Operations.isIdentity(transform) then
        local transformOk, transformError = dpCall(function()
            return Operations.apply(asset, transform)
        end)
        if not transformOk then return nil, tostring(transformError or L('mfe_update_binary_failed')) end
    end
    return asset
end

local function buildPrimitiveOnlyBinary()
    local outputPath = mbm.saveFile(BinaryImport.suggestOutputName(), 'msh')
    if not outputPath or outputPath == '' then return false end

    local before = Model.copy(State.project)
    local working = meshDebug:new()
    local callOk, saved, errorMessage = dpCall(function()
        working:setType('mesh')
        working:setModeDraw('TRIANGLES')
        working:setModeFrontFace('CW')
        working:setMaterial(Material.copy(projectMaterial()))
        if normalState().mode ~= 'remove' then working:addNormals() end
        working:enableUv(true, false)
        local boundaryShapes = BinaryImport.Boundaries.combined(BinaryImport.Boundaries.ensureState(State.project))
        if #boundaryShapes > 0 then working:setPhysicsColliders(boundaryShapes) end

        local lastFrame = 0
        for _, instance in ipairs(State.project.instances or {}) do
            if not instanceRemoved(instance) then
                if not primitiveInstance(instance) then
                    return false, L('mfe_no_source')
                end
                lastFrame = math.max(lastFrame, tonumber(instanceFrame(instance)) or 0)
            end
        end
        if lastFrame < 1 then return false, L('mfe_no_source') end

        for frame = 1, lastFrame do
            local createdFrame = working:addFrame(3)
            if not createdFrame or createdFrame == 0 or createdFrame == 4294967295 then
                return false, L('mfe_update_binary_failed')
            end
        end

        for frame = 1, lastFrame do
            for _, instance in ipairs(orderedInstancesForFrame(frame)) do
                if not instanceRemoved(instance) then
                    local source, sourceError = buildPrimitiveBinaryAsset(instance)
                    if not source then return false, sourceError end
                    local copied = working:copySubsetFrom(frame, source, 1, 1)
                    if not copied or copied == 0 or copied == 4294967295 then
                        return false, string.format('%s (frame %d, subset %d)',
                            L('mfe_binary_copy_failed'), frame, instanceSubset(instance))
                    end
                    local targetSubset = destinationSubset(instance)
                    while copied > targetSubset do
                        if not working:moveSubsetUp(frame, copied) then
                            return false, string.format('%s (frame %d, subset %d)',
                                L('mfe_binary_reorder_failed'), frame, targetSubset)
                        end
                        copied = copied - 1
                    end
                end
            end
        end
        local merged, mergeError = applyPendingSubsetMerges(working)
        if not merged then return false, mergeError or L('mfe_merge_binary_failed') end
        for frame = 1, lastFrame do
            local animation = working:addAnim(string.format('Frame %d', frame), frame, frame, 0.0, 0)
            if not animation then
                return false, string.format(L('mfe_binary_animation_failed'), frame)
            end
        end
        local saved = RenderBoundsSave.save(working, outputPath, {
            compress = true,
            calculateRenderBounds = State.calculateRenderBoundsOnSave,
            modified = true,
        })
        if not saved then return false, L('mfe_binary_save_failed') end
        return true
    end)
    working = nil
    if not callOk or not saved then
        setWarningStatus(L('mfe_update_binary_failed') .. ': ' .. tostring(errorMessage or saved or ''))
        return false
    end

    State.project.sourcePath = outputPath
    State.project.operations = {}
    State.project.captures = Model.newCaptures()
    State.project.instances = {}
    State.frameMergeSelection = {}
    State.pendingBinaryOutputPath = nil
    State.binaryImportPrompt = nil
    local loaded, loadError = loadSource(outputPath, true, true, false)
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_update_binary_failed') .. ': ' .. tostring(loadError))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_binary_updated') .. ': ' .. tUtil.getShortName(outputPath))
    return true
end

local function updateBinary()
    if not State.asset then
        setWarningStatus(L('mfe_update_binary_failed') .. ': ' .. L('mfe_no_source'))
        return false
    end
    if State.project.sourcePath == '' then return buildPrimitiveOnlyBinary() end
    local outputPath = State.pendingBinaryOutputPath
    if not outputPath or outputPath == '' then
        outputPath = mbm.saveFile(BinaryImport.suggestOutputName(), 'msh')
    end
    if not outputPath or outputPath == '' then return false end

    local before = Model.copy(State.project)
    local working = meshDebug:new()
    local callOk, saved, errorMessage = dpCall(function()
        if not working:load(State.project.sourcePath) then
            return false, L('mfe_load_failed')
        end
        working:setMaterial(Material.copy(projectMaterial()))
        Operations.applyAll(working, State.project.operations)
        local capturesApplied, capturesError = BinaryImport.applyCaptures(working,
            State.project.sourcePath, false)
        if not capturesApplied then return false, capturesError or L('mfe_capture_apply_failed') end
        applyProjectNormals(working, State.project.sourcePath, 'base')
        applyProjectUvs(working, State.project.sourcePath, 'base')
        applyProjectTextures(working, State.project.sourcePath, 'base')
        local baseFrameCount = working:getTotalFrame() or 0
        for frame = 1, baseFrameCount do
            local reordered, reorderError = reorderBaseFrameInBinary(working, frame)
            if not reordered then return false, reorderError or L('mfe_import_failed') end
        end
        local sourceCache = {}
        local meshGroups = {}
        for _, instance in ipairs(State.project.instances or {}) do
            if importedInstance(instance) and not instanceRemoved(instance) then
                local origin = instance.origin
                local source = sourceCache[origin.path]
                if not source then
                    source = meshDebug:new()
                    local sourceLoaded = source:load(origin.path)
                    if not sourceLoaded then
                        return false, L('mfe_import_failed') .. ': ' .. origin.path
                    end
                    applyProjectNormalMode(source)
                    applyProjectUvs(source, origin.path, 'imported')
                    applyProjectTextures(source, origin.path, 'imported')
                    sourceCache[origin.path] = source
                end
                if importedMeshInstance(instance) then
                    local groupKey = origin.path .. ':' .. tostring(origin.group)
                    if not meshGroups[groupKey] then
                        meshGroups[groupKey] = {
                            firstFrame = instanceFrame(instance),
                            source = source,
                            frameCount = source:getTotalFrame() or 0,
                        }
                    end
                end
            end
        end
        local orderedGroups = {}
        for _, group in pairs(meshGroups) do orderedGroups[#orderedGroups + 1] = group end
        table.sort(orderedGroups, function(left, right) return left.firstFrame < right.firstFrame end)
        for _, group in ipairs(orderedGroups) do
            for sourceFrame = 1, group.frameCount do
                local destinationFrame = group.firstFrame + sourceFrame - 1
                if destinationFrame ~= working:getTotalFrame() + 1 then
                    return false, L('mfe_invalid_destination_frame')
                end
                local copiedFrame = working:copyFrameFrom(group.source, sourceFrame)
                if not copiedFrame or copiedFrame == 0 or copiedFrame == 4294967295 then
                    return false, L('mfe_import_failed')
                end
            end
        end
        local removed = {}
        for _, instance in ipairs(State.project.instances or {}) do
            if instanceRemoved(instance) and instance.origin and
                    (instance.origin.group == 'base' or importedMeshInstance(instance)) then
                removed[#removed + 1] = {
                    frame = instanceFrame(instance),
                    subset = binaryDestinationSubset(instance),
                }
            end
        end
        table.sort(removed, function(left, right)
            if left.frame == right.frame then return left.subset > right.subset end
            return left.frame > right.frame
        end)
        for _, target in ipairs(removed) do
            if target.frame <= working:getTotalFrame() and
                    target.subset <= working:getTotalSubset(target.frame) then
                working:removeSubset(target.frame, target.subset)
            end
        end
        local hasActiveImported = false
        for _, instance in ipairs(State.project.instances or {}) do
            if importedInstance(instance) and not instanceRemoved(instance) then
                hasActiveImported = true
                break
            end
        end
        if not hasActiveImported then
            for frame = working:getTotalFrame(), 1, -1 do
                if working:getTotalSubset(frame) == 0 then working:removeFrame(frame) end
            end
        end
        if working:getTotalFrame() == 0 then
            return false, L('mfe_update_binary_failed')
        end

        local importedSubsetInstances = {}
        for _, instance in ipairs(State.project.instances or {}) do
            if importedInstance(instance) and not importedMeshInstance(instance) and
                    not instanceRemoved(instance) then
                importedSubsetInstances[#importedSubsetInstances + 1] = instance
            end
        end
        table.sort(importedSubsetInstances, function(left, right)
            if instanceFrame(left) == instanceFrame(right) then return instanceOrder(left) < instanceOrder(right) end
            return instanceFrame(left) < instanceFrame(right)
        end)
        for _, instance in ipairs(importedSubsetInstances) do
            local origin = instance.origin
            local source = sourceCache[origin.path]
            if instanceFrame(instance) > working:getTotalFrame() then
                return false, L('mfe_import_failed') .. ': ' .. L('mfe_invalid_destination_frame')
            end
            local copied, copyError = BinaryImport.copySubset(working, source, instance,
                instanceFrame(instance), destinationSubset(instance))
            if not copied or copied == 0 or copied == 4294967295 then
                if State.binaryImportPrompt then
                    return false, State.binaryImportPrompt.errorMessage or
                        L('mfe_binary_import_resolution_required')
                end
                return false, L('mfe_import_failed') .. ': ' .. tostring(copyError or origin.path)
            end
            local targetSubset = destinationSubset(instance)
            while copied > targetSubset do
                if not working:moveSubsetUp(instanceFrame(instance), copied) then
                    return false, L('mfe_import_failed')
                end
                copied = copied - 1
            end
            applyNormalEditsToDestination(working, instance, copied)
        end

        local primitiveInstances = {}
        for _, instance in ipairs(State.project.instances or {}) do
            if primitiveInstance(instance) and not instanceRemoved(instance) then
                primitiveInstances[#primitiveInstances + 1] = instance
            end
        end
        table.sort(primitiveInstances, function(left, right)
            if instanceFrame(left) == instanceFrame(right) then
                return instanceOrder(left) < instanceOrder(right)
            end
            return instanceFrame(left) < instanceFrame(right)
        end)
        for _, instance in ipairs(primitiveInstances) do
            local targetFrame = instanceFrame(instance)
            while targetFrame > working:getTotalFrame() do
                local createdFrame = working:addFrame(3)
                if not createdFrame or createdFrame == 0 or createdFrame == 4294967295 then
                    return false, L('mfe_update_binary_failed')
                end
            end
            local source, sourceError = buildPrimitiveBinaryAsset(instance)
            if not source then return false, sourceError end
            local copied, copyError = working:copySubsetFrom(targetFrame, source, 1, 1)
            if not copied or copied == 0 or copied == 4294967295 then
                copied, copyError = working:copySubsetFromUnskinned(targetFrame, source, 1, 1)
            end
            if not copied or copied == 0 or copied == 4294967295 then
                return false, L('mfe_binary_copy_failed') .. ': ' .. tostring(copyError or '')
            end
            local targetSubset = destinationSubset(instance)
            while copied > targetSubset do
                if not working:moveSubsetUp(targetFrame, copied) then
                    return false, L('mfe_binary_reorder_failed')
                end
                copied = copied - 1
            end
        end

        local mergeGroups = pendingMergeGroups()
        local boundaryState = BinaryImport.Boundaries.ensureState(State.project)
        local wholeAssetTransform
        if #(State.project.operations or {}) == 0 and #(State.project.captures or {}) == 0 and
                mergeGroups and #mergeGroups == 0 and next(boundaryState.sources) == nil then
            wholeAssetTransform = Operations.wholeAssetUniformScale(working,
                State.project.instances, State.project.sourcePath,
                instanceFrame, instanceSubset, instanceRemoved)
        end

        if wholeAssetTransform then
            Operations.apply(working, wholeAssetTransform)
        else
            for _, instance in ipairs(State.project.instances or {}) do
                if importedInstance(instance) and not instanceRemoved(instance) then
                    local origin = instance.origin
                    local copied = destinationSubset(instance)
                    if not copied or copied == 0 or copied == 4294967295 then
                        return false, L('mfe_import_failed') .. ': ' .. tostring(origin.path)
                    end
                    if not Operations.isIdentity(instance.transform) then
                        local transform = Operations.copyTransform(instance.transform)
                        transform.frame = instanceFrame(instance)
                        transform.subset = copied
                        Operations.apply(working, transform)
                    end
                end
            end
            for _, instance in ipairs(State.project.instances or {}) do
                if not importedInstance(instance) and not primitiveInstance(instance) and
                        not instanceRemoved(instance) and
                        not Operations.isIdentity(instance.transform) then
                    local transform = Operations.copyTransform(instance.transform)
                    transform.frame = instanceFrame(instance)
                    transform.subset = destinationSubset(instance)
                    Operations.apply(working, transform)
                end
            end
        end
        local merged, mergeError = applyPendingSubsetMerges(working)
        if not merged then return false, mergeError or L('mfe_merge_binary_failed') end
        local boundaryShapes = BinaryImport.Boundaries.combined(BinaryImport.Boundaries.ensureState(State.project))
        if wholeAssetTransform then
            boundaryShapes = MeshTransform.transformPhysicsColliders(boundaryShapes,
                wholeAssetTransform.sx, wholeAssetTransform.sy, wholeAssetTransform.sz,
                wholeAssetTransform.dx, wholeAssetTransform.dy, wholeAssetTransform.dz)
        end
        if #boundaryShapes > 0 then working:setPhysicsColliders(boundaryShapes) end
        return RenderBoundsSave.save(working, outputPath, {
            compress = true,
            calculateRenderBounds = State.calculateRenderBoundsOnSave,
            modified = true,
        })
    end)
    working = nil
    if not callOk or not saved then
        if State.binaryImportPrompt then State.pendingBinaryOutputPath = outputPath
        else State.pendingBinaryOutputPath = nil end
        setWarningStatus(L('mfe_update_binary_failed') .. ': ' .. tostring(errorMessage or saved or ''))
        return false
    end

    State.project.sourcePath = outputPath
    State.project.operations = {}
    State.project.captures = Model.newCaptures()
    State.project.instances = {}
    State.frameMergeSelection = {}
    State.pendingBinaryOutputPath = nil
    State.binaryImportPrompt = nil
    local loaded, loadError = loadSource(outputPath, true, true, false)
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_update_binary_failed') .. ': ' .. tostring(loadError))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_binary_updated') .. ': ' .. tUtil.getShortName(outputPath))
    return true
end

local function restoreProject(project)
    State.project = project
    State.frameMergeSelection = {}
    State.binaryImportPrompt = nil
    State.pendingBinaryOutputPath = nil
    State.scaleDraft.selectionKey = nil
    State.materialDraft = Material.copy(projectMaterial())
    State.binaryMaterial = nil
    Model.ensureSelection(State.project)
    State.project.operations = State.project.operations or {}
    State.modified = true
    resetTransformDraft()
    applyCamera()
    applyLighting()
    applyBackground()
    reloadProjectAsset()
end

local function newProject()
    State.uvPreviewOnly = false
    State.uvPreviewDirty = false
    destroyPreview()
    State.project = Model.new()
    State.frameMergeSelection = {}
    State.binaryImportPrompt = nil
    State.pendingBinaryOutputPath = nil
    State.scaleDraft.selectionKey = nil
    State.materialDraft = Material.copy(State.project.material)
    State.binaryMaterial = nil
    State.history = History.new()
    State.projectPath = ''
    State.modified = false
    setStatus(L('mfe_new_project_created'))
    resetTransformDraft()
    applyCamera()
    applyLighting()
    applyBackground()
end

local function saveProject(path)
    State.project.name = tUtil.getShortName(path)
    local ok, errorMessage = dpCall(function()
        return ProjectIO.save(State.project, path, tUtil.save)
    end)
    if not ok then
        setWarningStatus(L('mfe_project_save_failed') .. ': ' .. tostring(errorMessage))
        return false
    end
    State.projectPath = path
    State.modified = false
    setStatus(L('mfe_project_saved') .. ': ' .. tUtil.getShortName(path))
    return true
end

local function openProject(path)
    local ok, project = dpCall(ProjectIO.load, path)
    if not ok or not project then
        setWarningStatus(L('mfe_project_load_failed') .. ': ' .. tostring(project))
        return false
    end
    State.uvPreviewOnly = false
    State.uvPreviewDirty = false
    destroyPreview()
    State.project = project
    State.frameMergeSelection = {}
    State.binaryImportPrompt = nil
    State.pendingBinaryOutputPath = nil
    State.materialDraft = Material.copy(projectMaterial())
    State.binaryMaterial = nil
    Model.ensureSelection(State.project)
    State.project.operations = State.project.operations or {}
    State.history = History.new()
    State.projectPath = path
    State.modified = false
    applyCamera()
    applyLighting()
    if project.sourcePath ~= '' then
        local loaded, errorMessage = loadSource(project.sourcePath, false, false, false)
        if not loaded then setWarningStatus(tostring(errorMessage)) end
        State.modified = false
    else
        local loaded, errorMessage = reloadProjectAsset()
        if not loaded then
            setWarningStatus(tostring(errorMessage))
        else
            setStatus(L('mfe_project_loaded') .. ': ' .. tUtil.getShortName(path))
        end
        State.modified = false
    end
    return true
end

local function addMesh()
    if hasPendingTransform() then return false end
    local path = mbm.openFile(State.project.sourcePath, 'msh')
    if not path or path == '' then return end
    if State.project.sourcePath == '' then
        local before = Model.copy(State.project)
        local resetProject = #(State.project.instances or {}) == 0
        local loaded, loadError = loadSource(path, true, resetProject, true)
        if loaded then History.commit(State.history, before) else setWarningStatus(tostring(loadError)) end
        return loaded
    end
    local source = meshDebug:new()
    local loaded, loadError = dpCall(function() return source:load(path) end)
    if not loaded then
        setWarningStatus(L('mfe_import_failed') .. ': ' .. tostring(loadError or path))
        return false
    end
    local sourceFrameOk, sourceFrameCount = dpCall(function() return source:getTotalFrame() end)
    sourceFrameCount = sourceFrameOk and sourceFrameCount or 0
    if sourceFrameCount < 1 then
        setWarningStatus(L('mfe_import_failed'))
        return false
    end
    local destinationFrame = projectFrameCount() + 1
    local group = 0
    for _, instance in ipairs(State.project.instances or {}) do
        if importedMeshInstance(instance) then
            local value = tostring(instance.origin.group or ''):match('^mesh:(%d+)$')
            value = tonumber(value) or tonumber(instance.origin.group) or 0
            group = math.max(group, value)
        end
    end
    group = 'mesh:' .. tostring(group + 1)
    local before = Model.copy(State.project)
    local boundaryState = BinaryImport.Boundaries.ensureState(State.project)
    local sourceBoundaries = BinaryImport.Boundaries.fetch(source, dpCall) or {}
    boundaryState.sources[group] = {
        path = path,
        shapes = sourceBoundaries,
    }
    for frame = 1, sourceFrameCount do
        local subsetOk, subsetCount = dpCall(function() return source:getTotalSubset(frame) end)
        if not subsetOk or not subsetCount or subsetCount < 1 then
            setWarningStatus(L('mfe_import_failed'))
            State.project = before
            return false
        end
        for subset = 1, subsetCount do
            local instance = Model.newImportedInstance(destinationFrame + frame - 1, subset,
                path, frame, subset)
            instance.origin.group = group
            State.project.instances[#State.project.instances + 1] = instance
        end
    end
    State.project.selectedFrame = destinationFrame
    State.project.selectedSubset = 1
    local previewOk, previewError = reloadProjectAsset()
    if not previewOk then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_import_failed') .. ': ' .. tostring(previewError))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    showSelectedMarker()
    setStatus(string.format(L('mfe_mesh_added'), tUtil.getShortName(path)))
    return true
end

local function addSubset()
    if hasPendingTransform() then return false end
    local path = mbm.openFile(State.project.sourcePath ~= '' and State.project.sourcePath or '', 'msh')
    if not path or path == '' then return false end
    local source = meshDebug:new()
    local loaded, loadError = dpCall(function() return source:load(path) end)
    if not loaded then
        setWarningStatus(L('mfe_import_failed') .. ': ' .. tostring(loadError or path))
        return false
    end
    local frameCallOk, frameCount = dpCall(function() return source:getTotalFrame() end)
    frameCount = frameCallOk and frameCount or 0
    local targetFrame = math.max(1, State.project.selectedFrame or 1)
    local requestedSourceFrame = targetFrame
    local sourceFrame = requestedSourceFrame <= frameCount and requestedSourceFrame or 1
    local sourceSubset = math.max(1, State.project.selectedSubset or 1)
    if sourceFrame ~= requestedSourceFrame then
        debugLog(string.format('[mesh_frame_editor] add subset source frame %d unavailable in %s; using source frame 1 for destination frame %d',
            requestedSourceFrame, tostring(path), targetFrame))
    end
    local subsetCallOk, subsetCount = false, 0
    if sourceFrame <= frameCount then
        subsetCallOk, subsetCount = dpCall(function() return source:getTotalSubset(sourceFrame) end)
        subsetCount = subsetCallOk and subsetCount or 0
    end
    if frameCount < sourceFrame or subsetCount < sourceSubset then
        setWarningStatus(string.format(L('mfe_subset_source_out_of_range'),
            sourceFrame, sourceSubset, frameCount, sourceFrame, subsetCount))
        return false
    end
    local targetSubset = projectFrameSubsetCount(targetFrame) + 1
    local group = 0
    for _, instance in ipairs(State.project.instances or {}) do
        if importedInstance(instance) and tostring(instance.origin.group or ''):match('^subset:') then
            local value = tostring(instance.origin.group or ''):match('^subset:(%d+)$')
            group = math.max(group, tonumber(value) or 0)
        end
    end
    local before = Model.copy(State.project)
    local imported = Model.newImportedInstance(targetFrame, targetSubset, path, sourceFrame, sourceSubset)
    imported.origin.group = 'subset:' .. tostring(group + 1)
    State.project.instances[#State.project.instances + 1] = imported
    State.project.selectedFrame = targetFrame
    State.project.selectedSubset = targetSubset
    local previewOk, previewError = reloadProjectAsset()
    if not previewOk then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_import_failed') .. ': ' .. tostring(previewError))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    showSelectedMarker()
    debugLog(string.format('[mesh_frame_editor] added subset destination frame %d subset %d <- %s frame %d subset %d',
        targetFrame, targetSubset, tostring(path), sourceFrame, sourceSubset))
    setStatus(L('mfe_subset_added'))
    return true
end

local function showFileMenu()
    if not tImGui.BeginMenu(L('menu_file')) then return end
    if tImGui.MenuItem(L('mfe_new_project'), 'Ctrl+N') then newProject() end
    if tImGui.MenuItem(L('mfe_open_project')) then
        local path = mbm.openFile(State.projectPath, 'mfmesh')
        if path then openProject(path) end
    end
    if tImGui.MenuItem(L('mfe_save_project'), 'Ctrl+S', false, State.modified or State.projectPath ~= '') then
        local path = State.projectPath
        if path == '' then path = mbm.saveFile(BinaryImport.suggestProjectName(), 'mfmesh') end
        if path then saveProject(path) end
    end
    if tImGui.MenuItem(L('mfe_save_project_as')) then
        local path = mbm.saveFile(State.projectPath ~= '' and State.projectPath or
            BinaryImport.suggestProjectName(), 'mfmesh')
        if path then saveProject(path) end
    end
    tImGui.Separator()
    if tImGui.MenuItem(L('mfe_add_mesh'), nil, false, not hasPendingTransform()) then addMesh() end
    tImGui.MenuItem(L('mfe_export_mesh'), nil, false, false)
    tImGui.Separator()
    if tImGui.MenuItem(L('menu_quit')) then mbm.quit() end
    tImGui.EndMenu()
end

local function showEditMenu()
    if not tImGui.BeginMenu(L('menu_edit')) then return end
    if tImGui.MenuItem(L('undo'), 'Ctrl+Z', false, History.canUndo(State.history)) then
        local project = History.undo(State.history, State.project)
        if project then
            restoreProject(project)
            setStatus(L('mfe_undo_done'))
        end
    end
    if tImGui.MenuItem(L('redo'), 'Ctrl+Y', false, History.canRedo(State.history)) then
        local project = History.redo(State.history, State.project)
        if project then
            restoreProject(project)
            setStatus(L('mfe_redo_done'))
        end
    end
    tImGui.EndMenu()
end

local function showBackgroundMenu()
    if not tImGui.BeginMenu(L('background_color')) then return end
    local size = tImGui.GetTextLineHeight()
    local colors = {
        {'default', tUtil.tColorBackground},
        {'white', {r = 1, g = 1, b = 1, a = 1}},
        {'black', {r = 0, g = 0, b = 0, a = 1}},
        {'red', {r = 1, g = 0, b = 0, a = 1}},
        {'green', {r = 0, g = 1, b = 0, a = 1}},
        {'blue', {r = 0, g = 0, b = 1, a = 1}},
        {'cyan', {r = 0, g = 1, b = 1, a = 1}},
        {'yellow', {r = 1, g = 1, b = 0, a = 1}},
        {'magenta', {r = 1, g = 0, b = 1, a = 1}},
    }
    for _, item in ipairs(colors) do
        local color = item[2]
        local pos = tImGui.GetCursorScreenPos()
        tImGui.AddRectFilled(pos, {x = pos.x + size, y = pos.y + size}, color, 0, 0)
        tImGui.Dummy({x = size, y = size})
        tImGui.SameLine()
        local pressed = tImGui.MenuItem(L(item[1]))
        if pressed then
            State.project.background = copyColor(color)
            applyBackground()
            State.modified = true
        end
    end
    tImGui.EndMenu()
end

local function showMainMenu()
    if not tImGui.BeginMainMenuBar() then return end
    showFileMenu()
    showEditMenu()
    if tImGui.BeginMenu(L('menu_view')) then
        local pressed, checked = tImGui.MenuItem(L('mfe_show_origin'), nil, State.showOrigin)
        if pressed then
            State.showOrigin = checked
            axisX.visible, axisY.visible, axisZ.visible = checked, checked, checked
        end
        tImGui.EndMenu()
    end
    if tImGui.BeginMenu(L('menu_options')) then
        tLang.renderLanguageSubmenu()
        tImGui.Separator()
        RenderBoundsSave.menu(tImGui, tLang, State, State.asset ~= nil)
        tImGui.Separator()
        local debugPressed, debugEnabled = tImGui.MenuItem(L('mfe_debug'), nil, State.debug)
        if debugPressed then State.debug = debugEnabled end
        tImGui.Separator()
        showBackgroundMenu()
        tImGui.EndMenu()
    end
    if tImGui.BeginMenu(L('menu_about')) then
        tImGui.TextDisabled('Mesh Frame Editor')
        tImGui.TextDisabled(string.format('%s: %s', L('menu_version'), tostring(mbm.get('version'))))
        tImGui.EndMenu()
    end
    tImGui.EndMainMenuBar()
end

local function openWorktree(key, label)
    local wantOpen = State.openWorktree == key
    tImGui.SetNextItemOpen(wantOpen, State.treeOpenAlways)
    local isOpen = tImGui.TreeNodeEx(label, 0)
    if tImGui.IsItemClicked() then
        local nextWorktree = wantOpen and nil or key
        if State.openWorktree == 'uv' and nextWorktree ~= 'uv' then
            State.uvPreviewOnly = false
            State.uvPreviewDirty = true
        end
        if State.openWorktree == 'boundaries' and nextWorktree ~= 'boundaries' then
            BinaryImport.Boundaries.destroy(State.boundaryVisual)
        end
        if State.openWorktree == 'capture' and nextWorktree ~= 'capture' then
            BinaryImport.CaptureVisual.destroy()
            State.capture.active = false
            State.capture.analysis = nil
            State.markerDirty = true
        end
        if nextWorktree == 'transform' then
            normalizeSelection()
            resetTransformDraft()
            applyDraftToPreview()
        end
        if nextWorktree == 'material' then State.materialDraft = Material.copy(projectMaterial()) end
        State.openWorktree = nextWorktree
        State.markerDirty = true
        State.gizmoDirty = true
    end
    return isOpen
end

local function selectionItems(count)
    local items = {}
    for index = 1, count do items[index] = tostring(index) end
    return items
end

local function selectionChanged()
    normalizeSelection()
    State.normalPages = {}
    State.normalPageCache = {}
    State.normalGeometryCache = {}
    resetTransformDraft()
    State.scaleDraft.selectionKey = nil
    applyDraftToPreview()
    if State.uvPreviewOnly then State.uvPreviewDirty = true end
    State.gizmoDirty = true
    State.markerDirty = true
    showSelectedMarker()
    State.modified = true
end

local function showSelectionContext()
    tImGui.Text(L('mfe_selection'))
    if not State.asset then
        tImGui.TextDisabled(L('mfe_no_selection'))
        return
    end

    local frameCount = projectFrameCount()
    if frameCount < 1 then
        tImGui.TextDisabled(L('mfe_no_selection'))
        return
    end
    local frameItems = selectionItems(frameCount)
    tImGui.PushItemWidth(180)
    local selectionLocked = hasPendingTransform()
    tImGui.BeginDisabled(selectionLocked)
    local changed, value = tImGui.Combo(L('mfe_frame_view') .. '##mfeFrameView',
        State.project.selectedFrame, frameItems)
    if changed then
        State.project.selectedFrame = value
        selectionChanged()
    end

    local subsetCount = projectFrameSubsetCount(State.project.selectedFrame)
    local subsetItems = selectionItems(subsetCount)
    local subsetViewLocked = selectionLocked or State.project.frameScope == 'all' or
        State.project.subsetScope == 'all'
    tImGui.BeginDisabled(subsetViewLocked)
    changed, value = tImGui.Combo(L('mfe_subset_view') .. '##mfeSubsetView',
        State.project.selectedSubset, subsetItems)
    if changed then
        State.project.selectedSubset = value
        selectionChanged()
    end
    tImGui.EndDisabled()

    local frameScope = State.project.frameScope == 'all' and 2 or 1
    changed, value = tImGui.Combo(L('mfe_frame_scope') .. '##mfeFrameScope', frameScope,
        {L('mfe_scope_current'), L('mfe_scope_all')})
    if changed then
        State.project.frameScope = value == 2 and 'all' or 'current'
        if State.project.frameScope == 'all' then State.project.subsetScope = 'all' end
        selectionChanged()
    end

    tImGui.BeginDisabled(State.project.frameScope == 'all')
    local subsetScope = State.project.subsetScope == 'all' and 2 or 1
    changed, value = tImGui.Combo(L('mfe_subset_scope') .. '##mfeSubsetScope', subsetScope,
        {L('mfe_scope_current'), L('mfe_scope_all')})
    tImGui.EndDisabled()
    if changed and State.project.frameScope ~= 'all' then
        State.project.subsetScope = value == 2 and 'all' or 'current'
        selectionChanged()
    end
    tImGui.EndDisabled()

    if State.project.frameScope == 'all' then
        tImGui.TextWrapped(L('mfe_all_frames_pivot_hint'))
    end
    if selectionLocked then
        tImGui.TextWrapped(L('mfe_selection_locked_hint'))
    elseif State.project.frameScope == 'current' and State.project.subsetScope == 'all' then
        tImGui.TextWrapped(L('mfe_current_frame_all_subsets_hint'))
        tImGui.TextWrapped(L('mfe_subset_picking_disabled_hint'))
    elseif not subsetSelectionActive() then
        tImGui.TextWrapped(L('mfe_subset_picking_disabled_hint'))
    end
    tImGui.PopItemWidth()
end

local function createPrimitive()
    if hasPendingTransform() then return false end
    if State.primitive.kind ~= PrimitiveOps.KIND_CUBE and
            State.primitive.kind ~= PrimitiveOps.KIND_CYLINDER and
            State.primitive.kind ~= PrimitiveOps.KIND_CONE and
            State.primitive.kind ~= PrimitiveOps.KIND_PLANE and
            State.primitive.kind ~= PrimitiveOps.KIND_SPHERE and
            State.primitive.kind ~= PrimitiveOps.KIND_HEMISPHERE and
            State.primitive.kind ~= PrimitiveOps.KIND_PYRAMID and
            State.primitive.kind ~= PrimitiveOps.KIND_TORUS and
            State.primitive.kind ~= PrimitiveOps.KIND_CAPSULE and
            State.primitive.kind ~= PrimitiveOps.KIND_FRUSTUM and
            State.primitive.kind ~= PrimitiveOps.KIND_TUBE then
        setStatus(L('mfe_primitive_pending'))
        return false
    end
    local targetIsFrame = State.primitive.target == 1
    local targetFrame = targetIsFrame and projectFrameCount() + 1 or
        math.max(1, State.project.selectedFrame or 1)
    local targetSubset = targetIsFrame and 1 or projectFrameSubsetCount(targetFrame) + 1
    local definition = PrimitiveOps.definition(State.primitive.kind, State.primitive)
    local instance = Model.newPrimitiveInstance(targetFrame, targetSubset, definition)
    local before = Model.copy(State.project)
    State.project.instances[#State.project.instances + 1] = instance
    State.project.selectedFrame = targetFrame
    State.project.selectedSubset = targetSubset
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_preview_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    State.primitive.preview = false
    State.primitive.editPoints = false
    destroyPrimitiveDraftPreview()
    setStatus(L('mfe_primitive_created'))
    showSelectedMarker()
    State.gizmoDirty = true
    return true
end

local function showPrimitiveWorktree()
    if not openWorktree('primitive', L('mfe_add_primitive') .. '##mfePrimitiveWorktree') then
        State.primitive.preview = false
        State.primitive.editPoints = false
        destroyPrimitiveDraftPreview()
        return
    end
    local parametersChanged = false
    local previewToggledOn = false
    tImGui.Text(L('mfe_primitive_target'))
    local target = State.primitive.target == 2 and 2 or 1
    target = tImGui.RadioButton(L('mfe_target_frame') .. '##mfePrimitiveTargetFrame', target, 1)
    tImGui.SameLine()
    target = tImGui.RadioButton(L('mfe_target_subset') .. '##mfePrimitiveTargetSubset', target, 2)
    if target ~= State.primitive.target then State.primitive.target = target end

    local previewEnabled = tImGui.Checkbox(L('mfe_primitive_preview') .. '##mfePrimitivePreview',
        State.primitive.preview == true)
    if previewEnabled ~= (State.primitive.preview == true) then
        State.primitive.preview = previewEnabled
        previewToggledOn = previewEnabled
        if not previewEnabled then
            State.primitive.editPoints = false
            destroyPrimitiveDraftPreview()
        end
    end

    tImGui.Text(L('mfe_primitive_type'))
    tImGui.PushItemWidth(190)
    local changedKind, kind = tImGui.Combo('##mfePrimitiveType', State.primitive.kind, {
        L('mfe_primitive_cube'), L('mfe_primitive_sphere'), L('mfe_primitive_cylinder'),
        L('mfe_primitive_cone'), L('mfe_primitive_pyramid'), L('mfe_primitive_plane'),
        L('mfe_primitive_torus'), L('mfe_primitive_hemisphere'), L('mfe_primitive_capsule'),
        L('mfe_primitive_frustum'), L('mfe_primitive_tube'),
    })
    if changedKind then
        State.primitive.kind = kind
        State.primitive.planePoints = nil
        State.primitive.editPoints = false
        parametersChanged = true
    end
    tImGui.PopItemWidth()
    if State.primitive.kind == PrimitiveOps.KIND_CUBE then
        tImGui.PushItemWidth(140)
        local changedWidth, width = tImGui.DragFloat(L('mfe_primitive_width') .. '##mfePrimitiveWidth',
            State.primitive.width, 1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(L('mfe_primitive_height') .. '##mfePrimitiveHeight',
            State.primitive.height, 1, 0.001, 0, '%.2f', 0)
        local changedDepth, depth = tImGui.DragFloat(L('mfe_primitive_depth') .. '##mfePrimitiveDepth',
            State.primitive.depth, 1, 0.001, 0, '%.2f', 0)
        tImGui.PopItemWidth()
        if changedWidth then State.primitive.width = width; parametersChanged = true end
        if changedHeight then State.primitive.height = height; parametersChanged = true end
        if changedDepth then State.primitive.depth = depth; parametersChanged = true end
        local bevel = tImGui.Checkbox(L('mfe_cube_bevel') .. '##mfeCubeBevel',
            State.primitive.bevel == true)
        if bevel ~= (State.primitive.bevel == true) then
            State.primitive.bevel = bevel
            parametersChanged = true
        end
        if State.primitive.bevel then
            tImGui.PushItemWidth(140)
            local maximum = math.max(0.001, math.min(width, height, depth) * 0.49)
            local changedBevelWidth, bevelWidth = tImGui.DragFloat(
                L('mfe_cube_bevel_width') .. '##mfeCubeBevelWidth',
                State.primitive.bevelWidth or 1, 0.1, 0.001, maximum, '%.2f', 0)
            if changedBevelWidth then
                State.primitive.bevelWidth = math.max(0.001, math.min(maximum, bevelWidth))
                parametersChanged = true
            end
            local rounded = tImGui.Checkbox(L('mfe_cube_bevel_rounded') .. '##mfeCubeBevelRounded',
                State.primitive.bevelRounded == true)
            if rounded ~= (State.primitive.bevelRounded == true) then
                State.primitive.bevelRounded = rounded
                parametersChanged = true
            end
            if State.primitive.bevelRounded then
                local changedSegments, segments = tImGui.SliderInt(
                    L('mfe_cube_bevel_segments') .. '##mfeCubeBevelSegments',
                    State.primitive.bevelSegments or 4, 2, 8)
                if changedSegments then State.primitive.bevelSegments = segments; parametersChanged = true end
            end
            local bevelInward = tImGui.Checkbox(L('mfe_bevel_inward') .. '##mfeCubeBevelInward',
                State.primitive.bevelInward == true)
            if bevelInward ~= (State.primitive.bevelInward == true) then
                State.primitive.bevelInward = bevelInward; parametersChanged = true
            end
            local bevelFront = tImGui.Checkbox(
                L('mfe_cube_bevel_front') .. '##mfeCubeBevelFront',
                State.primitive.bevelFront ~= false)
            local bevelBack = tImGui.Checkbox(
                L('mfe_cube_bevel_back') .. '##mfeCubeBevelBack',
                State.primitive.bevelBack ~= false)
            local bevelCorners = tImGui.Checkbox(
                L('mfe_cube_bevel_corners') .. '##mfeCubeBevelCorners',
                State.primitive.bevelCorners ~= false)
            if bevelFront ~= (State.primitive.bevelFront ~= false) then
                State.primitive.bevelFront = bevelFront; parametersChanged = true
            end
            if bevelBack ~= (State.primitive.bevelBack ~= false) then
                State.primitive.bevelBack = bevelBack; parametersChanged = true
            end
            if bevelCorners ~= (State.primitive.bevelCorners ~= false) then
                State.primitive.bevelCorners = bevelCorners; parametersChanged = true
            end
            tImGui.PopItemWidth()
        end
    elseif State.primitive.kind == PrimitiveOps.KIND_CYLINDER or
            State.primitive.kind == PrimitiveOps.KIND_CONE then
        tImGui.PushItemWidth(140)
        local changedRadius, radius = tImGui.DragFloat(L('mfe_primitive_radius') .. '##mfePrimitiveRadius',
            State.primitive.radius or 50, 1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(L('mfe_primitive_height') .. '##mfePrimitiveHeight',
            State.primitive.height or 100, 1, 0.001, 0, '%.2f', 0)
        local changedSegments, segments = tImGui.InputInt(L('mfe_primitive_segments') .. '##mfePrimitiveSegments',
            State.primitive.segments or 24, 1, 4, 0)
        local cap = tImGui.Checkbox(L('mfe_primitive_cap') .. '##mfePrimitiveCap',
            State.primitive.cap ~= false)
        if State.primitive.kind == PrimitiveOps.KIND_CYLINDER then
            local bevel = tImGui.Checkbox(L('mfe_cylinder_bevel') .. '##mfeCylinderBevel',
                State.primitive.bevel == true)
            if bevel ~= (State.primitive.bevel == true) then
                State.primitive.bevel = bevel
                parametersChanged = true
            end
            if State.primitive.bevel then
                local maximum = math.max(0.001, math.min(radius, height) * 0.49)
                local changedBevelWidth, bevelWidth = tImGui.DragFloat(
                    L('mfe_cylinder_bevel_width') .. '##mfeCylinderBevelWidth',
                    State.primitive.bevelWidth or 1, 0.1, 0.001, maximum, '%.2f', 0)
                if changedBevelWidth then
                    State.primitive.bevelWidth = math.max(0.001, math.min(maximum, bevelWidth))
                    parametersChanged = true
                end
                local rounded = tImGui.Checkbox(
                    L('mfe_cylinder_bevel_rounded') .. '##mfeCylinderBevelRounded',
                    State.primitive.bevelRounded == true)
                if rounded ~= (State.primitive.bevelRounded == true) then
                    State.primitive.bevelRounded = rounded
                    parametersChanged = true
                end
                if State.primitive.bevelRounded then
                    local changedBevelSegments, bevelSegments = tImGui.SliderInt(
                        L('mfe_cylinder_bevel_segments') .. '##mfeCylinderBevelSegments',
                        State.primitive.bevelSegments or 3, 1, 8)
                    if changedBevelSegments then
                        State.primitive.bevelSegments = bevelSegments
                        parametersChanged = true
                    end
                end
                local bevelInward = tImGui.Checkbox(L('mfe_bevel_inward') .. '##mfeCylinderBevelInward',
                    State.primitive.bevelInward == true)
                if bevelInward ~= (State.primitive.bevelInward == true) then
                    State.primitive.bevelInward = bevelInward; parametersChanged = true
                end
            end
        end
        tImGui.PopItemWidth()
        if changedRadius then State.primitive.radius = radius; parametersChanged = true end
        if changedHeight then State.primitive.height = height; parametersChanged = true end
        if changedSegments then State.primitive.segments = math.max(3, math.min(256, segments)); parametersChanged = true end
        if cap ~= (State.primitive.cap ~= false) then State.primitive.cap = cap; parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_SPHERE or
            State.primitive.kind == PrimitiveOps.KIND_HEMISPHERE then
        tImGui.PushItemWidth(140)
        local changedRadius, radius = tImGui.DragFloat(L('mfe_primitive_radius') .. '##mfePrimitiveRadius',
            State.primitive.radius or 50, 1, 0.001, 0, '%.2f', 0)
        local changedSegments, segments = tImGui.InputInt(L('mfe_primitive_segments') .. '##mfePrimitiveSegments',
            State.primitive.segments or 24, 1, 4, 0)
        local changedRings, rings = tImGui.InputInt(L('mfe_primitive_rings') .. '##mfePrimitiveRings',
            State.primitive.rings or 16, 1, 4, 0)
        if State.primitive.kind == PrimitiveOps.KIND_HEMISPHERE then
            local changedStart, startAngle = tImGui.DragFloat(
                L('mfe_primitive_angle_start') .. '##mfePrimitiveAngleStart',
                State.primitive.angleStart or 0, 1, -90, 90, '%.1f', 0)
            local changedEnd, endAngle = tImGui.DragFloat(
                L('mfe_primitive_angle_end') .. '##mfePrimitiveAngleEnd',
                State.primitive.angleEnd or 90, 1, -90, 90, '%.1f', 0)
            if changedStart then State.primitive.angleStart = startAngle; parametersChanged = true end
            if changedEnd then State.primitive.angleEnd = endAngle; parametersChanged = true end
        end
        tImGui.PopItemWidth()
        if changedRadius then State.primitive.radius = radius; parametersChanged = true end
        if changedSegments then State.primitive.segments = math.max(3, math.min(255, segments)); parametersChanged = true end
        if changedRings then State.primitive.rings = math.max(2, math.min(255, rings)); parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_CAPSULE then
        tImGui.PushItemWidth(140)
        local changedRadius, radius = tImGui.DragFloat(
            L('mfe_primitive_radius') .. '##mfeCapsuleRadius', State.primitive.capsuleRadius or 30,
            1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(
            L('mfe_primitive_height') .. '##mfeCapsuleHeight', State.primitive.capsuleHeight or 120,
            1, 0.001, 0, '%.2f', 0)
        local changedSegments, segments = tImGui.InputInt(
            L('mfe_primitive_segments') .. '##mfeCapsuleSegments', State.primitive.segments or 24, 1, 4, 0)
        local changedRings, rings = tImGui.InputInt(
            L('mfe_primitive_rings') .. '##mfeCapsuleRings', State.primitive.rings or 12, 1, 4, 0)
        tImGui.PopItemWidth()
        if changedRadius then State.primitive.capsuleRadius = radius; parametersChanged = true end
        if changedHeight then State.primitive.capsuleHeight = height; parametersChanged = true end
        if changedSegments then State.primitive.segments = math.max(3, math.min(255, segments)); parametersChanged = true end
        if changedRings then State.primitive.rings = math.max(2, math.min(128, rings)); parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_PYRAMID then
        tImGui.PushItemWidth(140)
        local changedRadius, radius = tImGui.DragFloat(L('mfe_primitive_radius') .. '##mfePrimitiveRadius',
            State.primitive.radius or 50, 1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(L('mfe_primitive_height') .. '##mfePrimitiveHeight',
            State.primitive.height or 100, 1, 0.001, 0, '%.2f', 0)
        local changedSides, sides = tImGui.InputInt(L('mfe_primitive_sides') .. '##mfePrimitiveSides',
            State.primitive.sides or 4, 1, 4, 0)
        local cap = tImGui.Checkbox(L('mfe_primitive_cap') .. '##mfePrimitiveCap',
            State.primitive.cap ~= false)
        tImGui.PopItemWidth()
        if changedRadius then State.primitive.radius = radius; parametersChanged = true end
        if changedHeight then State.primitive.height = height; parametersChanged = true end
        if changedSides then State.primitive.sides = math.max(3, math.min(256, sides)); parametersChanged = true end
        if cap ~= (State.primitive.cap ~= false) then State.primitive.cap = cap; parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_TORUS then
        tImGui.PushItemWidth(140)
        local changedMajorRadius, majorRadius = tImGui.DragFloat(
            L('mfe_primitive_major_radius') .. '##mfePrimitiveMajorRadius',
            State.primitive.majorRadius or 75, 1, 0.001, 0, '%.2f', 0)
        local changedMinorRadius, minorRadius = tImGui.DragFloat(
            L('mfe_primitive_minor_radius') .. '##mfePrimitiveMinorRadius',
            State.primitive.minorRadius or 20, 1, 0.001, 0, '%.2f', 0)
        local changedMajorSegments, majorSegments = tImGui.InputInt(
            L('mfe_primitive_major_segments') .. '##mfePrimitiveMajorSegments',
            State.primitive.majorSegments or 32, 1, 4, 0)
        local changedMinorRings, minorRings = tImGui.InputInt(
            L('mfe_primitive_minor_rings') .. '##mfePrimitiveMinorRings',
            State.primitive.minorRings or 16, 1, 4, 0)
        tImGui.PopItemWidth()
        if changedMajorRadius then State.primitive.majorRadius = majorRadius; parametersChanged = true end
        if changedMinorRadius then State.primitive.minorRadius = minorRadius; parametersChanged = true end
        if changedMajorSegments then
            State.primitive.majorSegments = math.max(3, math.min(255, majorSegments))
            parametersChanged = true
        end
        if changedMinorRings then
            State.primitive.minorRings = math.max(3, math.min(255, minorRings))
            parametersChanged = true
        end
    elseif State.primitive.kind == PrimitiveOps.KIND_FRUSTUM then
        tImGui.PushItemWidth(140)
        local changedRadius, radius = tImGui.DragFloat(
            L('mfe_primitive_radius') .. '##mfeFrustumRadius', State.primitive.radius or 50,
            1, 0.001, 0, '%.2f', 0)
        local changedTopRadius, topRadius = tImGui.DragFloat(
            L('mfe_primitive_top_radius') .. '##mfeFrustumTopRadius', State.primitive.topRadius or 25,
            1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(
            L('mfe_primitive_height') .. '##mfeFrustumHeight', State.primitive.height or 100,
            1, 0.001, 0, '%.2f', 0)
        local changedSegments, segments = tImGui.InputInt(
            L('mfe_primitive_segments') .. '##mfeFrustumSegments', State.primitive.segments or 24, 1, 4, 0)
        local cap = tImGui.Checkbox(L('mfe_primitive_cap') .. '##mfeFrustumCap', State.primitive.cap ~= false)
        local bevel = tImGui.Checkbox(L('mfe_frustum_bevel') .. '##mfeFrustumBevel',
            State.primitive.bevel == true)
        if bevel ~= (State.primitive.bevel == true) then
            State.primitive.bevel = bevel; parametersChanged = true
        end
        if State.primitive.bevel then
            local maximum = math.max(0.001, math.min(radius, topRadius, height) * 0.49)
            local changedBevelWidth, bevelWidth = tImGui.DragFloat(
                L('mfe_frustum_bevel_width') .. '##mfeFrustumBevelWidth',
                State.primitive.bevelWidth or 1, 0.1, 0.001, maximum, '%.2f', 0)
            if changedBevelWidth then
                State.primitive.bevelWidth = math.max(0.001, math.min(maximum, bevelWidth))
                parametersChanged = true
            end
            local rounded = tImGui.Checkbox(L('mfe_frustum_bevel_rounded') .. '##mfeFrustumBevelRounded',
                State.primitive.bevelRounded == true)
            if rounded ~= (State.primitive.bevelRounded == true) then
                State.primitive.bevelRounded = rounded; parametersChanged = true
            end
            if State.primitive.bevelRounded then
                local changedBevelSegments, bevelSegments = tImGui.SliderInt(
                    L('mfe_frustum_bevel_segments') .. '##mfeFrustumBevelSegments',
                    State.primitive.bevelSegments or 3, 1, 8)
                if changedBevelSegments then
                    State.primitive.bevelSegments = bevelSegments; parametersChanged = true
                end
            end
            local bevelInward = tImGui.Checkbox(L('mfe_bevel_inward') .. '##mfeFrustumBevelInward',
                State.primitive.bevelInward == true)
            if bevelInward ~= (State.primitive.bevelInward == true) then
                State.primitive.bevelInward = bevelInward; parametersChanged = true
            end
        end
        tImGui.PopItemWidth()
        if changedRadius then State.primitive.radius = radius; parametersChanged = true end
        if changedTopRadius then State.primitive.topRadius = topRadius; parametersChanged = true end
        if changedHeight then State.primitive.height = height; parametersChanged = true end
        if changedSegments then State.primitive.segments = math.max(3, math.min(256, segments)); parametersChanged = true end
        if cap ~= (State.primitive.cap ~= false) then State.primitive.cap = cap; parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_TUBE then
        tImGui.PushItemWidth(140)
        local changedOuter, outerRadius = tImGui.DragFloat(
            L('mfe_primitive_outer_radius') .. '##mfeTubeOuterRadius', State.primitive.outerRadius or 50,
            1, 0.001, 0, '%.2f', 0)
        local changedInner, innerRadius = tImGui.DragFloat(
            L('mfe_primitive_inner_radius') .. '##mfeTubeInnerRadius', State.primitive.innerRadius or 25,
            1, 0.001, 0, '%.2f', 0)
        local changedHeight, height = tImGui.DragFloat(
            L('mfe_primitive_height') .. '##mfeTubeHeight', State.primitive.height or 100,
            1, 0.001, 0, '%.2f', 0)
        local changedSegments, segments = tImGui.InputInt(
            L('mfe_primitive_segments') .. '##mfeTubeSegments', State.primitive.segments or 24, 1, 4, 0)
        local cap = tImGui.Checkbox(L('mfe_primitive_cap') .. '##mfeTubeCap', State.primitive.cap ~= false)
        local bevel = tImGui.Checkbox(L('mfe_tube_bevel') .. '##mfeTubeBevel',
            State.primitive.bevel == true)
        if bevel ~= (State.primitive.bevel == true) then
            State.primitive.bevel = bevel; parametersChanged = true
        end
        if State.primitive.bevel then
            local maximum = math.max(0.001, math.min(outerRadius - innerRadius, height) * 0.49)
            local changedBevelWidth, bevelWidth = tImGui.DragFloat(
                L('mfe_tube_bevel_width') .. '##mfeTubeBevelWidth',
                State.primitive.bevelWidth or 1, 0.1, 0.001, maximum, '%.2f', 0)
            if changedBevelWidth then
                State.primitive.bevelWidth = math.max(0.001, math.min(maximum, bevelWidth))
                parametersChanged = true
            end
            local rounded = tImGui.Checkbox(L('mfe_tube_bevel_rounded') .. '##mfeTubeBevelRounded',
                State.primitive.bevelRounded == true)
            if rounded ~= (State.primitive.bevelRounded == true) then
                State.primitive.bevelRounded = rounded; parametersChanged = true
            end
            if State.primitive.bevelRounded then
                local changedBevelSegments, bevelSegments = tImGui.SliderInt(
                    L('mfe_tube_bevel_segments') .. '##mfeTubeBevelSegments',
                    State.primitive.bevelSegments or 3, 1, 8)
                if changedBevelSegments then
                    State.primitive.bevelSegments = bevelSegments; parametersChanged = true
                end
            end
            local bevelInward = tImGui.Checkbox(L('mfe_bevel_inward') .. '##mfeTubeBevelInward',
                State.primitive.bevelInward == true)
            if bevelInward ~= (State.primitive.bevelInward == true) then
                State.primitive.bevelInward = bevelInward; parametersChanged = true
            end
        end
        tImGui.PopItemWidth()
        if changedOuter then State.primitive.outerRadius = outerRadius; parametersChanged = true end
        if changedInner then State.primitive.innerRadius = innerRadius; parametersChanged = true end
        if changedHeight then State.primitive.height = height; parametersChanged = true end
        if changedSegments then State.primitive.segments = math.max(3, math.min(256, segments)); parametersChanged = true end
        if cap ~= (State.primitive.cap ~= false) then State.primitive.cap = cap; parametersChanged = true end
    elseif State.primitive.kind == PrimitiveOps.KIND_REVOLUTION then
        local axisValues = {'X', 'Y', 'Z'}
        local axisIndex = State.primitive.revolutionAxis == 'x' and 1 or
            State.primitive.revolutionAxis == 'z' and 3 or 2
        tImGui.PushItemWidth(140)
        local changedAxis, newAxis = tImGui.Combo(L('mfe_primitive_axis') .. '##mfeRevolutionAxis',
            axisIndex, axisValues)
        local changedStart, startAngle = tImGui.DragFloat(
            L('mfe_primitive_angle_start') .. '##mfeRevolutionAngleStart',
            State.primitive.revolutionAngleStart or 0, 1, -360, 360, '%.1f', 0)
        local changedEnd, endAngle = tImGui.DragFloat(
            L('mfe_primitive_angle_end') .. '##mfeRevolutionAngleEnd',
            State.primitive.revolutionAngleEnd or 360, 1, -360, 360, '%.1f', 0)
        local changedSegments, segments = tImGui.InputInt(
            L('mfe_primitive_segments') .. '##mfeRevolutionSegments',
            State.primitive.revolutionSegments or 32, 1, 4, 0)
        local capStart = tImGui.Checkbox(L('mfe_primitive_cap_start') .. '##mfeRevolutionCapStart',
            State.primitive.revolutionCapStart ~= false)
        local capEnd = tImGui.Checkbox(L('mfe_primitive_cap_end') .. '##mfeRevolutionCapEnd',
            State.primitive.revolutionCapEnd ~= false)
        tImGui.PopItemWidth()
        if changedAxis then State.primitive.revolutionAxis = ({'x', 'y', 'z'})[newAxis]; parametersChanged = true end
        if changedStart then State.primitive.revolutionAngleStart = startAngle; parametersChanged = true end
        if changedEnd then State.primitive.revolutionAngleEnd = endAngle; parametersChanged = true end
        if changedSegments then State.primitive.revolutionSegments = math.max(3, math.min(255, segments)); parametersChanged = true end
        if capStart ~= (State.primitive.revolutionCapStart ~= false) then
            State.primitive.revolutionCapStart = capStart; parametersChanged = true
        end
        if capEnd ~= (State.primitive.revolutionCapEnd ~= false) then
            State.primitive.revolutionCapEnd = capEnd; parametersChanged = true
        end
        tImGui.Text(L('mfe_primitive_profile'))
        local profile = State.primitive.revolutionProfile
        for index = 1, #profile do
            local point = profile[index]
            tImGui.PushItemWidth(100)
            local changedRadius, radius = tImGui.DragFloat(
                'R##mfeRevolutionRadius' .. index, point.radius, 1, 0, 0, '%.2f', 0)
            tImGui.SameLine()
            local changedY, y = tImGui.DragFloat(
                'Y##mfeRevolutionY' .. index, point.y, 1, 0, 0, '%.2f', 0)
            tImGui.PopItemWidth()
            if changedRadius then point.radius = math.max(0, radius); parametersChanged = true end
            if changedY then point.y = y; parametersChanged = true end
            tImGui.SameLine()
            tImGui.BeginDisabled(#profile <= 2)
            local removePoint = tImGui.SmallButton('X##mfeRemoveRevolutionPoint' .. index)
            tImGui.EndDisabled()
            if removePoint then
                table.remove(profile, index)
                parametersChanged = true
                break
            end
        end
        if tImGui.SmallButton(L('mfe_primitive_add_point') .. '##mfeAddRevolutionPoint') then
            local last = profile[#profile] or {radius = 25, y = 50}
            profile[#profile + 1] = {radius = last.radius, y = last.y + 25}
            parametersChanged = true
        end
    elseif State.primitive.kind == PrimitiveOps.KIND_EXTRUSION then
        local axisValues = {'X', 'Y', 'Z'}
        local axisIndex = State.primitive.extrusionAxis == 'x' and 1 or
            State.primitive.extrusionAxis == 'y' and 2 or 3
        tImGui.PushItemWidth(140)
        local changedAxis, newAxis = tImGui.Combo(L('mfe_primitive_axis') .. '##mfeExtrusionAxis',
            axisIndex, axisValues)
        local changedDepth, depth = tImGui.DragFloat(
            L('mfe_primitive_depth') .. '##mfeExtrusionDepth', State.primitive.extrusionDepth or 100,
            1, 0.001, 0, '%.2f', 0)
        local cap = tImGui.Checkbox(L('mfe_primitive_cap') .. '##mfeExtrusionCap',
            State.primitive.extrusionCap ~= false)
        tImGui.PopItemWidth()
        if changedAxis then State.primitive.extrusionAxis = ({'x', 'y', 'z'})[newAxis]; parametersChanged = true end
        if changedDepth then State.primitive.extrusionDepth = depth; parametersChanged = true end
        if cap ~= (State.primitive.extrusionCap ~= false) then
            State.primitive.extrusionCap = cap; parametersChanged = true
        end
        tImGui.Text(L('mfe_primitive_profile'))
        local profile = State.primitive.extrusionProfile
        for index = 1, #profile do
            local point = profile[index]
            tImGui.PushItemWidth(100)
            local changedX, x = tImGui.DragFloat(
                'X##mfeExtrusionX' .. index, point.x, 1, 0, 0, '%.2f', 0)
            tImGui.SameLine()
            local changedY, y = tImGui.DragFloat(
                'Y##mfeExtrusionY' .. index, point.y, 1, 0, 0, '%.2f', 0)
            tImGui.PopItemWidth()
            if changedX then point.x = x; parametersChanged = true end
            if changedY then point.y = y; parametersChanged = true end
            tImGui.SameLine()
            tImGui.BeginDisabled(#profile <= 3)
            local removePoint = tImGui.SmallButton('X##mfeRemoveExtrusionPoint' .. index)
            tImGui.EndDisabled()
            if removePoint then
                table.remove(profile, index)
                parametersChanged = true
                break
            end
        end
        if tImGui.SmallButton(L('mfe_primitive_add_point') .. '##mfeAddExtrusionPoint') then
            local last = profile[#profile] or {x = 50, y = 50}
            profile[#profile + 1] = {x = last.x, y = last.y + 25}
            parametersChanged = true
        end
    elseif State.primitive.kind == PrimitiveOps.KIND_PLANE then
        tImGui.PushItemWidth(140)
        local shape = State.primitive.planeShape == 'circle' and 2 or 1
        local changedShape, newShape = tImGui.Combo(L('mfe_plane_shape') .. '##mfePlaneShape', shape,
            {L('mfe_plane_rectangle'), L('mfe_plane_circle')})
        if changedShape then
            State.primitive.planeShape = newShape == 2 and 'circle' or 'rectangle'
            State.primitive.planePoints = nil
            parametersChanged = true
        end
        local changedWidth, width, changedHeight, height
        local changedRadius, radius, changedSegments, segments
        if State.primitive.planeShape == 'circle' then
            changedRadius, radius = tImGui.DragFloat(
                L('mfe_primitive_radius') .. '##mfePlaneRadius', State.primitive.planeRadius or 50,
                1, 0.001, 0, '%.2f', 0)
            changedSegments, segments = tImGui.InputInt(
                L('mfe_primitive_segments') .. '##mfePlaneSegments', State.primitive.planeSegments or 32,
                1, 4, 0)
        else
            changedWidth, width = tImGui.DragFloat(L('mfe_primitive_width') .. '##mfePrimitiveWidth',
                State.primitive.width, 1, 0.001, 0, '%.2f', 0)
            changedHeight, height = tImGui.DragFloat(L('mfe_primitive_height') .. '##mfePrimitiveHeight',
                State.primitive.height, 1, 0.001, 0, '%.2f', 0)
            local changedSegmentsX, segmentsX = tImGui.InputInt(
                L('mfe_primitive_segments_x') .. '##mfePlaneSegmentsX',
                State.primitive.planeSegmentsX or 1, 1, 4, 0)
            local changedSegmentsY, segmentsY = tImGui.InputInt(
                L('mfe_primitive_segments_y') .. '##mfePlaneSegmentsY',
                State.primitive.planeSegmentsY or 1, 1, 4, 0)
            if changedSegmentsX then
                State.primitive.planeSegmentsX = math.max(1, math.min(64, segmentsX))
                State.primitive.planePoints = nil
                parametersChanged = true
            end
            if changedSegmentsY then
                State.primitive.planeSegmentsY = math.max(1, math.min(64, segmentsY))
                State.primitive.planePoints = nil
                parametersChanged = true
            end
        end
        tImGui.PopItemWidth()
        if changedWidth then State.primitive.width = width; State.primitive.planePoints = nil; parametersChanged = true end
        if changedHeight then State.primitive.height = height; State.primitive.planePoints = nil; parametersChanged = true end
        if changedRadius then State.primitive.planeRadius = radius; State.primitive.planePoints = nil; parametersChanged = true end
        if changedSegments then
            State.primitive.planeSegments = math.max(3, math.min(256, segments))
            State.primitive.planePoints = nil
            parametersChanged = true
        end
        if State.primitive.preview then
            local editPoints = tImGui.Checkbox(L('mfe_plane_edit_points') .. '##mfePlaneEditPoints',
                State.primitive.editPoints == true)
            if editPoints ~= (State.primitive.editPoints == true) then
                State.primitive.editPoints = editPoints
                parametersChanged = true
            end
        end
        tImGui.BeginDisabled(State.primitive.planeRevolution == true)
        local extrusion = tImGui.Checkbox(L('mfe_plane_extrusion') .. '##mfePlaneExtrusion',
            State.primitive.planeExtrusion == true)
        tImGui.EndDisabled()
        if extrusion ~= (State.primitive.planeExtrusion == true) then
            State.primitive.planeExtrusion = extrusion
            if extrusion then State.primitive.planeRevolution = false end
            State.primitive.editPoints = true
            State.primitive.preview = true
            parametersChanged = true
        end
        if State.primitive.planeExtrusion then
            local endpoint = State.primitive.planeExtrusionEnd
            tImGui.PushItemWidth(140)
            local changedX, x = tImGui.DragFloat(
                L('mfe_plane_extrusion_end_x') .. '##mfePlaneExtrusionEndX', endpoint.x, 1, 0, 0, '%.2f', 0)
            local changedY, y = tImGui.DragFloat(
                L('mfe_plane_extrusion_end_y') .. '##mfePlaneExtrusionEndY', endpoint.y, 1, 0, 0, '%.2f', 0)
            local changedZ, z = tImGui.DragFloat(
                L('mfe_plane_extrusion_end_z') .. '##mfePlaneExtrusionEndZ', endpoint.z, 1, 0, 0, '%.2f', 0)
            local changedScale, scale = tImGui.DragFloat(
                L('mfe_plane_extrusion_scale') .. '##mfePlaneExtrusionScale',
                State.primitive.planeExtrusionScale or 1, 0.01, 0, 0, '%.3f', 0)
            tImGui.PopItemWidth()
            if changedX then endpoint.x = x; parametersChanged = true end
            if changedY then endpoint.y = y; parametersChanged = true end
            if changedZ then endpoint.z = z; parametersChanged = true end
            if changedScale then
                State.primitive.planeExtrusionScale = math.max(0, scale)
                parametersChanged = true
            end
        end
        tImGui.BeginDisabled(State.primitive.planeExtrusion == true)
        local revolution = tImGui.Checkbox(L('mfe_plane_revolution') .. '##mfePlaneRevolution',
            State.primitive.planeRevolution == true)
        tImGui.EndDisabled()
        if revolution ~= (State.primitive.planeRevolution == true) then
            State.primitive.planeRevolution = revolution
            if revolution then State.primitive.planeExtrusion = false end
            State.primitive.editPoints = true
            State.primitive.preview = true
            parametersChanged = true
        end
        if State.primitive.planeRevolution then
            local startPoint, endPoint = State.primitive.planeRevolutionStart,
                State.primitive.planeRevolutionEnd
            tImGui.PushItemWidth(140)
            tImGui.Text(L('mfe_plane_revolution_start'))
            local changedStartX, startX = tImGui.DragFloat('X##mfePlaneRevolutionStartX', startPoint.x, 1, 0, 0, '%.2f', 0)
            local changedStartY, startY = tImGui.DragFloat('Y##mfePlaneRevolutionStartY', startPoint.y, 1, 0, 0, '%.2f', 0)
            tImGui.Text(L('mfe_plane_revolution_end'))
            local changedEndX, endX = tImGui.DragFloat('X##mfePlaneRevolutionEndX', endPoint.x, 1, 0, 0, '%.2f', 0)
            local changedEndY, endY = tImGui.DragFloat('Y##mfePlaneRevolutionEndY', endPoint.y, 1, 0, 0, '%.2f', 0)
            local changedAngle, angle = tImGui.DragFloat(
                L('mfe_plane_revolution_angle') .. '##mfePlaneRevolutionAngle',
                State.primitive.planeRevolutionAngle or 360, 1, 0.001, 360, '%.1f', 0)
            local changedSegments, segments = tImGui.InputInt(
                L('mfe_plane_revolution_segments') .. '##mfePlaneRevolutionSegments',
                State.primitive.planeRevolutionSegments or 32, 1, 4, 0)
            tImGui.PopItemWidth()
            if changedStartX then startPoint.x = startX; parametersChanged = true end
            if changedStartY then startPoint.y = startY; parametersChanged = true end
            if changedEndX then endPoint.x = endX; parametersChanged = true end
            if changedEndY then endPoint.y = endY; parametersChanged = true end
            if changedAngle then State.primitive.planeRevolutionAngle = angle; parametersChanged = true end
            if changedSegments then
                State.primitive.planeRevolutionSegments = math.max(3, math.min(255, segments))
                parametersChanged = true
            end
        end
    end
    local supported = State.primitive.kind == PrimitiveOps.KIND_CUBE or
        State.primitive.kind == PrimitiveOps.KIND_CYLINDER or
        State.primitive.kind == PrimitiveOps.KIND_CONE or
        State.primitive.kind == PrimitiveOps.KIND_PLANE or
        State.primitive.kind == PrimitiveOps.KIND_SPHERE or
        State.primitive.kind == PrimitiveOps.KIND_HEMISPHERE or
        State.primitive.kind == PrimitiveOps.KIND_PYRAMID or
        State.primitive.kind == PrimitiveOps.KIND_TORUS or
        State.primitive.kind == PrimitiveOps.KIND_CAPSULE or
        State.primitive.kind == PrimitiveOps.KIND_FRUSTUM or
        State.primitive.kind == PrimitiveOps.KIND_TUBE
    local estimate = supported and PrimitiveOps.estimate(State.primitive) or nil
    if estimate then
        tImGui.TextDisabled(string.format(L('mfe_primitive_cost_fmt'), estimate.vertices,
            estimate.triangles))
        if not estimate.withinLimit then
            tImGui.TextColored({r = 1, g = 0.55, b = 0.15, a = 1}, L('mfe_primitive_vertex_limit'))
        end
    end
    tImGui.BeginDisabled(hasPendingTransform() or not supported or
        (estimate and not estimate.withinLimit))
    if tImGui.Button(L('mfe_create_primitive')) then createPrimitive() end
    tImGui.EndDisabled()
    if not supported then tImGui.TextDisabled(L('mfe_primitive_pending')) end
    if State.primitive.preview and supported and estimate and estimate.withinLimit then
        if parametersChanged or previewToggledOn or not State.primitiveDraftActive then
            local previewOk, previewError = rebuildPrimitiveDraftPreview()
            if not previewOk then
                setWarningStatus(L('mfe_preview_failed') .. ': ' .. tostring(previewError or ''))
            end
        end
    elseif not State.primitive.preview or not supported then
        State.primitive.preview = false
        destroyPrimitiveDraftPreview()
    end
    tImGui.TreePop()
end

local function showTransformWorktree()
    if not openWorktree('transform', L('transform') .. '##mfeTransformWorktree') then return end
    local transform = State.transform
    local draftChanged = false
    local mode = State.transformMode == 'rotation' and 2 or State.transformMode == 'scale' and 3 or 1
    mode = tImGui.RadioButton(L('position') .. '##mfeTransformPosition', mode, 1)
    tImGui.SameLine()
    mode = tImGui.RadioButton(L('rotation') .. '##mfeTransformRotation', mode, 2)
    tImGui.SameLine()
    mode = tImGui.RadioButton(L('scale') .. '##mfeTransformScale', mode, 3)
    local nextMode = mode == 2 and 'rotation' or mode == 3 and 'scale' or 'position'
    if nextMode ~= State.transformMode then
        State.transformMode = nextMode
        State.gizmoDirty = true
    end
    tImGui.TextWrapped(L('mfe_transform_target') .. ': ' .. selectionTargetLabel())
    if not isWholeMeshTarget() then tImGui.TextWrapped(L('mfe_target_preview_hint')) end
    tImGui.PushItemWidth(190)
    local changed, value
    if State.transformMode == 'rotation' then
        tImGui.Text(L('rotate_xyz'))
        changed, value = tImGui.DragFloat('X##mfeTransformRx', transform.rx, 0.5, 0, 0, '%.2f')
        if changed then transform.rx = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Y##mfeTransformRy', transform.ry, 0.5, 0, 0, '%.2f')
        if changed then transform.ry = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Z##mfeTransformRz', transform.rz, 0.5, 0, 0, '%.2f')
        if changed then transform.rz = value; draftChanged = true end
    elseif State.transformMode == 'scale' then
        tImGui.Text(L('scale_xyz'))
        changed, value = tImGui.DragFloat('X##mfeTransformSx', transform.sx, 0.01, 0.001, 0, '%.3f')
        if changed then transform.sx = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Y##mfeTransformSy', transform.sy, 0.01, 0.001, 0, '%.3f')
        if changed then transform.sy = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Z##mfeTransformSz', transform.sz, 0.01, 0.001, 0, '%.3f')
        if changed then transform.sz = value; draftChanged = true end
    else
        tImGui.Text(L('translate_xyz'))
        changed, value = tImGui.DragFloat('X##mfeTransformDx', transform.dx, 1, 0, 0, '%.2f')
        if changed then transform.dx = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Y##mfeTransformDy', transform.dy, 1, 0, 0, '%.2f')
        if changed then transform.dy = value; draftChanged = true end
        changed, value = tImGui.DragFloat('Z##mfeTransformDz', transform.dz, 1, 0, 0, '%.2f')
        if changed then transform.dz = value; draftChanged = true end

    end
    if State.transformMode == 'scale' then
        local bounds = transformTargetBounds()
        if bounds then
            local width = bounds.maxX - bounds.minX
            local height = bounds.maxY - bounds.minY
            local depth = bounds.maxZ - bounds.minZ
            local scaleDraft = State.scaleDraft
            local selectionKey = string.format('%s:%s:%d:%d',
                tostring(State.project.frameScope), tostring(State.project.subsetScope),
                tonumber(State.project.selectedFrame) or 0, tonumber(State.project.selectedSubset) or 0)
            if scaleDraft.selectionKey ~= selectionKey then
                scaleDraft.selectionKey = selectionKey
                scaleDraft.targetWidth = width
                scaleDraft.targetHeight = height
                scaleDraft.targetDepth = depth
            end
            tImGui.TextWrapped(string.format(L('current_bounds_fmt'), width, height, depth))
            tImGui.SetNextItemWidth(190)
            local ratioChanged, ratio = tImGui.Combo(L('transform_keep_ratio') .. '##mfeScaleKeepRatio',
                scaleDraft.keepRatio or 1,
                {L('none'), L('width'), L('height'), L('depth')}, -1)
            if ratioChanged then
                scaleDraft.keepRatio = ratio
                MeshTransform.syncRatio(scaleDraft, {width = width, height = height, depth = depth})
            end
            local ratioAxis = MeshTransform.ratioAxis(scaleDraft)
            local function exactScaleRow(axis, field, labelKey, currentSize)
                tImGui.Text(L(labelKey))
                tImGui.SetNextItemWidth(125)
                local inputChanged, value = tImGui.InputFloat('##mfeExactScale' .. axis,
                    scaleDraft[field], 1, 10, '%.3f', 0)
                if inputChanged then
                    scaleDraft[field] = value
                    if ratioAxis ~= '' then
                        MeshTransform.syncRatio(scaleDraft,
                            {width = width, height = height, depth = depth})
                    end
                end
                tImGui.SameLine()
                local disabled = (ratioAxis ~= '' and ratioAxis ~= axis) or
                    scaleDraft[field] <= 0 or currentSize <= 1e-7
                tImGui.BeginDisabled(disabled)
                if tImGui.Button(L('apply_btn') .. '##mfeExactScaleApply' .. axis) then
                    local factor = scaleDraft[field] / currentSize
                    if ratioAxis ~= '' then
                        transform.sx = transform.sx * factor
                        transform.sy = transform.sy * factor
                        transform.sz = transform.sz * factor
                    elseif axis == 'X' then
                        transform.sx = transform.sx * factor
                    elseif axis == 'Y' then
                        transform.sy = transform.sy * factor
                    else
                        transform.sz = transform.sz * factor
                    end
                    draftChanged = true
                end
                tImGui.EndDisabled()
                showTooltip(string.format(L('scale_axis_to'), axis))
            end
            exactScaleRow('X', 'targetWidth', 'target_width', width)
            exactScaleRow('Y', 'targetHeight', 'target_height', height)
            exactScaleRow('Z', 'targetDepth', 'target_depth', depth)
        else
            tImGui.TextDisabled(L('bounds_unavailable'))
        end
    end
    tImGui.PopItemWidth()
    if draftChanged then
        applyDraftToPreview()
        State.gizmoDirty = true
    end

    tImGui.BeginDisabled(not State.asset or Operations.isIdentity(transform))
    if tImGui.Button(L('apply_transform') .. '##mfeApplyTransform') then applyTransform() end
    tImGui.EndDisabled()
    tImGui.SameLine()
    if tImGui.Button(L('mfe_reset_transform') .. '##mfeResetTransform') then
        resetTransformDraft()
        applyDraftToPreview()
        State.gizmoDirty = true
    end
    if State.transformMode == 'position' then
        tImGui.Separator()
        local centerMode = State.centerSelectionMode == 'x_axis' and 2 or 1
        centerMode = tImGui.RadioButton(L('mfe_center_xyz') .. '##mfeCenterXYZ', centerMode, 1)
        tImGui.SameLine()
        centerMode = tImGui.RadioButton(L('mfe_center_x_axis') .. '##mfeCenterXAxis', centerMode, 2)
        State.centerSelectionMode = centerMode == 2 and 'x_axis' or 'xyz'

        local targetBounds = transformTargetBounds()
        local canCenter = targetBounds ~= nil
        tImGui.BeginDisabled(not canCenter)
        if tImGui.Button(L('mfe_center_selection') .. '##mfeCenterSelection') then
            local centerX = (targetBounds.minX + targetBounds.maxX) * 0.5
            local centerY = (targetBounds.minY + targetBounds.maxY) * 0.5
            local centerZ = (targetBounds.minZ + targetBounds.maxZ) * 0.5
            transform.dx = transform.dx - centerX
            transform.dy = transform.dy - (State.centerSelectionMode == 'x_axis' and targetBounds.minY or centerY)
            transform.dz = transform.dz - centerZ
            draftChanged = true
            applyDraftToPreview()
            State.gizmoDirty = true
        end
        tImGui.EndDisabled()
        showTooltip(L('mfe_center_selection_help'))

        tImGui.BeginDisabled(not State.asset)
        local applyInvert = MeshTransform.drawInvert(tImGui, tLang, State.invertDraft, 'mfeInvert')
        tImGui.EndDisabled()
        if applyInvert then applyInversion() end
    end
    tImGui.TreePop()
end

local function gizmoBoundsAndTransform()
    if not State.project.selectedFrame or State.project.selectedFrame < 1 then return nil, nil end
    if State.project.subsetScope == 'all' then
        local bounds = committedFrameBounds(State.project.selectedFrame)
        if bounds and not Operations.isIdentity(State.transform) then
            bounds = transformBounds(bounds, State.transform)
        end
        return bounds, Operations.newTransform()
    end
    if subsetSelectionActive() then
        local instance = Model.findInstance(State.project, State.project.selectedFrame, State.project.selectedSubset)
        if not instance or instanceRemoved(instance) then return nil, nil end
        -- FrameGizmo applies this transform internally. Passing instanceBounds
        -- here would apply the instance transform a second time and move the
        -- gizmo away from the same AABB used by picking.
        local bounds = sourceBoundsForInstance(instance)
        return bounds, instance and effectiveInstanceTransform(instance) or State.transform
    end
    return transformedFrameBounds(State.project.selectedFrame), Operations.newTransform()
end

local function showFrameWorktree()
    if not openWorktree('frame', L('mfe_frame_worktree') .. '##mfeFrameWorktree') then return end
    if not State.asset then
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end
    local frameCount = projectFrameCount()
    local frameItems = selectionItems(frameCount)
    State.pendingFrameMove = nil
    tImGui.Text(string.format(L('mfe_frame_count_fmt'), frameCount))
    if frameCount > 0 then
        local subsetCount = projectFrameSubsetCount(math.max(1, State.project.selectedFrame))
        tImGui.Text(string.format(L('mfe_subset_count_fmt'), subsetCount))
    end
    tImGui.Text(string.format(L('mfe_instance_count_fmt'), #(State.project.instances or {})))
    tImGui.BeginDisabled(hasPendingTransform())
    if tImGui.BeginTable('mfeFrameSubsetTable', 5,
            tImGui.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg')) then
        tImGui.TableSetupColumn(L('select'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 48)
        tImGui.TableSetupColumn(L('frame'))
        tImGui.TableSetupColumn(L('subset'))
        tImGui.TableSetupColumn(L('visible'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 54)
        tImGui.TableSetupColumn(L('actions'))
        tImGui.TableHeadersRow()
        for frame = 1, frameCount do
            local ordered = orderedInstancesForFrame(frame)
            for rowIndex, instance in ipairs(ordered) do
                local subset = instanceSubset(instance)
                local removed = instanceRemoved(instance)
                local selected = State.project.selectedFrame == frame and
                    State.project.selectedSubset == subset
                local rowHovered = false
                tImGui.TableNextRow()
                tImGui.TableSetColumnIndex(0)
                local mergeChecked = isMergeSelected(instance)
                tImGui.BeginDisabled(removed or instance.mergeGroup ~= nil)
                local nextMergeChecked = tImGui.Checkbox(
                    '##mfeMergeSelect' .. frame .. '_' .. subset, mergeChecked)
                tImGui.EndDisabled()
                if nextMergeChecked ~= mergeChecked then
                    State.frameMergeSelection[mergeSelectionKey(instance)] = nextMergeChecked or nil
                end
                rowHovered = rowHovered or tImGui.IsItemHovered()
                tImGui.TableSetColumnIndex(1)
                tImGui.PushItemWidth(60)
                local frameChanged, destinationFrame = tImGui.Combo(
                    '##mfeSubsetFrame' .. frame .. '_' .. subset, frame, frameItems)
                tImGui.PopItemWidth()
                if frameChanged then
                    State.pendingFrameMove = {instance = instance, targetFrame = destinationFrame}
                end
                rowHovered = rowHovered or tImGui.IsItemHovered()
                tImGui.TableSetColumnIndex(2)
                local label = string.format(L('mfe_subset_label'), subset) ..
                    '##mfeSubsetRow' .. frame .. '_' .. subset
                if tImGui.Selectable(label, selected) then
                    State.project.selectedFrame = frame
                    State.project.selectedSubset = subset
                    selectionChanged()
                end
                rowHovered = rowHovered or tImGui.IsItemHovered()
                tImGui.TableSetColumnIndex(3)
                local visible = instanceVisible(instance) or false
                local nextVisible = tImGui.Checkbox(
                    '##mfeSubsetVisible' .. frame .. '_' .. subset, visible)
                if nextVisible ~= visible then setInstanceVisible(frame, subset, nextVisible) end
                rowHovered = rowHovered or tImGui.IsItemHovered()
                tImGui.TableSetColumnIndex(4)
                tImGui.BeginDisabled(rowIndex <= 1)
                if tImGui.SmallButton(L('move_subset_up') .. '##mfeSubsetUp' .. frame .. '_' .. subset) then
                    State.project.selectedFrame = frame
                    State.project.selectedSubset = subset
                    moveSelectedSubsetUp()
                end
                rowHovered = rowHovered or tImGui.IsItemHovered()
                tImGui.EndDisabled()
                tImGui.SameLine()
                local actionLabel = removed and '+' or 'X'
                local actionColor = removed and {r = 0.75, g = 0.12, b = 0.12, a = 1} or
                    {r = 0.12, g = 0.65, b = 0.18, a = 1}
                tImGui.PushStyleColor('ImGuiCol_Button', actionColor)
                tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {
                    r = math.min(actionColor.r + 0.15, 1),
                    g = math.min(actionColor.g + 0.15, 1),
                    b = math.min(actionColor.b + 0.15, 1),
                    a = 1,
                })
                if tImGui.SmallButton(actionLabel .. '##mfeSubsetAction' .. frame .. '_' .. subset) then
                    setInstanceRemoved(frame, subset, not removed)
                end
                tImGui.PopStyleColor(2)
                rowHovered = rowHovered or tImGui.IsItemHovered()
                if rowHovered then showTableHover(frame, subset) end
            end
        end
        tImGui.EndTable()
    end
    tImGui.EndDisabled()
    local mergeSelected, mergeFrames = selectedMergeInstances()
    local mergeFrameCount = 0
    for _ in pairs(mergeFrames) do mergeFrameCount = mergeFrameCount + 1 end
    local canMerge = #mergeSelected >= 2 and mergeFrameCount == 1 and not hasPendingTransform()
    tImGui.BeginDisabled(not canMerge)
    if tImGui.Button(L('mfe_merge_selected_subsets') .. '##mfeMergeSelectedSubsets') then
        queueMergeSelectedSubsets()
    end
    tImGui.EndDisabled()
    if #mergeSelected > 0 and mergeFrameCount > 1 then
        tImGui.TextDisabled(L('mfe_merge_same_frame_only'))
    else
        showTooltip(L('mfe_merge_project_only_hint'))
    end
    local queuedMerges, queuedMergeError = pendingMergeGroups()
    tImGui.Separator()
    tImGui.Text(L('mfe_queued_actions'))
    if queuedMerges and #queuedMerges > 0 then
        for index, group in ipairs(queuedMerges) do
            local subsets = {}
            for _, instance in ipairs(group.instances) do
                subsets[#subsets + 1] = tostring(instanceSubset(instance))
            end
            table.sort(subsets, function(left, right) return tonumber(left) < tonumber(right) end)
            tImGui.Text(string.format(L('mfe_merge_queue_entry_fmt'), group.frame,
                table.concat(subsets, ', ')))
            tImGui.SameLine()
            if tImGui.SmallButton(L('mfe_remove_queued_action') .. '##mfeRemoveQueued' .. index) then
                removeQueuedMerge(group)
            end
        end
    elseif queuedMergeError then
        tImGui.TextDisabled(queuedMergeError)
    else
        tImGui.TextDisabled(L('mfe_merge_queue_empty'))
    end
    tImGui.TreePop()
    local pendingMove = State.pendingFrameMove
    State.pendingFrameMove = nil
    if pendingMove then moveInstanceToFrame(pendingMove.instance, pendingMove.targetFrame) end
end

showBoundariesWorktree = function()
    local isOpen = openWorktree('boundaries', L('mfe_boundaries_worktree') .. '##mfeBoundariesWorktree')
    if not isOpen then
        if State.openWorktree ~= 'boundaries' then BinaryImport.Boundaries.destroy(State.boundaryVisual) end
        return
    end
    if not State.asset then
        BinaryImport.Boundaries.destroy(State.boundaryVisual)
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end

    local boundaryState = BinaryImport.Boundaries.ensureState(State.project)
    local shapes = BinaryImport.Boundaries.combined(boundaryState)
    if State.boundaryVisual.dirty or not State.boundaryVisual.line then
        BinaryImport.Boundaries.rebuild(State.boundaryVisual, shapes)
    end
    if #shapes == 0 then
        tImGui.TextDisabled(L('mfe_boundaries_none'))
    else
        local counts = BinaryImport.Boundaries.countTypes(shapes)
        tImGui.Text(L('mfe_boundaries_current'))
        for kind, count in pairs(counts) do
            tImGui.Text(string.format('%s: %d', kind, count))
        end
        tImGui.TextWrapped(L('mfe_boundaries_hint'))
    end

    tImGui.Separator()
    local bounds
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceRenderable(instance) then
            bounds = mergeBounds(bounds, instanceBounds(instance, false))
        end
    end
    bounds = finalizeBounds(bounds) or State.assetBounds
    tImGui.BeginDisabled(not bounds or hasPendingTransform())
    if tImGui.Button(L('mfe_boundaries_reset') .. '##mfeBoundariesReset') then
        local before = Model.copy(State.project)
        boundaryState.shapes = BinaryImport.Boundaries.cubeFromBounds(bounds) or {}
        boundaryState.sources = {}
        State.boundaryVisual.dirty = true
        local loaded, loadError = reloadProjectAsset()
        if loaded then
            History.commit(State.history, before)
            State.modified = true
            setStatus(L('mfe_boundaries_reset_done'))
        else
            State.project = before
            reloadProjectAsset()
            setWarningStatus(L('mfe_boundaries_reset_failed') .. ': ' .. tostring(loadError or ''))
        end
    end
    tImGui.EndDisabled()
    showTooltip(L('mfe_boundaries_reset_hint'))
    tImGui.TreePop()
end

BinaryImport.CaptureVisual = BinaryImport.CaptureVisual or {}
BinaryImport.CaptureVisual.destroy = function()
    local visual = State.captureVisual
    if not visual then return end
    BinaryImport.CaptureVisual.restoreSliceUvContext(visual)
    BinaryImport.SlicePreview.destroy(visual.sliceUvPreview, meshDebug, dpCall)
    visual.sliceUvPreview = nil
    if BinaryImport.CaptureWire and State.captureWire then
        BinaryImport.CaptureWire.release(State.captureWire)
    end
    PrimitiveGizmo.destroy(visual.gizmoEntry)
    FrameGizmo.destroy(visual.sliceGizmoEntry)
    if visual.shape then visual.shape:destroy(); visual.shape = nil end
    if visual.line then visual.line:destroy(); visual.line = nil end
    for _, planeLine in pairs(visual.planeLines or {}) do
        if planeLine then planeLine:destroy() end
    end
    visual.planeLines = {}
    visual.sliceUvHidden = {}
    visual.key, visual.geometryKey = nil, nil
end

BinaryImport.CaptureVisual.restoreSliceUvContext = function(visual)
    for _, item in ipairs(visual.sliceUvHidden or {}) do
        if item.object then item.object.visible = item.visible end
    end
    visual.sliceUvHidden = {}
end

BinaryImport.CaptureVisual.hideSliceUvContext = function(visual, target)
    BinaryImport.CaptureVisual.restoreSliceUvContext(visual)
    local function hide(object)
        if not object then return end
        visual.sliceUvHidden[#visual.sliceUvHidden + 1] = {object = object, visible = object.visible}
        object.visible = false
    end
    local key = target and Model.instanceKey(target.destinationFrame, target.destinationSubset)
    local entry = key and State.previewInstances[key]
    hide(entry and entry.object or target and target.object)
    hide(visual.shape)
    hide(visual.line)
    for _, planeLine in pairs(visual.planeLines or {}) do hide(planeLine) end
end

BinaryImport.CaptureVisual.destroySliceUvPreview = function()
    local visual = State.captureVisual
    if not visual then return end
    BinaryImport.CaptureVisual.restoreSliceUvContext(visual)
    BinaryImport.SlicePreview.destroy(visual.sliceUvPreview, meshDebug, dpCall)
    visual.sliceUvPreview = nil
end

BinaryImport.CaptureVisual.updateSliceUvPreview = function(draft)
    local preview = State.captureVisual and State.captureVisual.sliceUvPreview
    if not preview or not preview.object then return false end
    local matrix = UVOps.relativeAffine(UVOps.new(), draft or UVOps.new())
    if not matrix then return false end
    local shaderObjects = preview.shaderObjects or {preview.object}
    preview.shaders = preview.shaders or {}
    local allLoaded = true
    for index, object in ipairs(shaderObjects) do
        local shader = preview.shaders[index]
        if not shader then
            shader = UVPreview.load(object, {matrix = matrix}, dpCall)
            preview.shaders[index] = shader
        else
            if not UVPreview.set(shader, {matrix = matrix}, dpCall) then
                preview.shaders[index] = nil
                shader = nil
            end
        end
        if not shader then allLoaded = false end
    end
    preview.shader = preview.shaders[1]
    return allLoaded
end

BinaryImport.CaptureVisual.rebuildSliceUvPreview = function(target, analysis, draft)
    BinaryImport.CaptureVisual.destroySliceUvPreview()
    if not target or not analysis then return false end
    local materialOk, material = dpCall(function() return Material.copy(projectMaterial()) end)
    local preview, errorMessage = BinaryImport.SlicePreview.build(analysis, materialOk and material or nil,
        meshDebug, mesh, saveAssetPreview, dpCall)
    if not preview then
        print('[mesh_frame_editor] ' .. tostring(errorMessage or 'slice_preview_build_failed'))
        return false
    end
    local bounds = sourceBoundsForInstance(target.instance)
    if bounds then
        for _, object in ipairs(preview.objects or {preview.object}) do
            applyPreviewTransform(object, bounds, effectiveInstanceTransform(target.instance))
        end
    end
    State.captureVisual.sliceUvPreview = preview
    BinaryImport.CaptureVisual.hideSliceUvContext(State.captureVisual, target)
    if not BinaryImport.CaptureVisual.updateSliceUvPreview(draft) then
        BinaryImport.CaptureVisual.destroySliceUvPreview()
        return false
    end
    return true
end

BinaryImport.CaptureVisual.initializeForTarget = function(target)
    if not target or not target.instance then return end
    local capture = State.capture
    local key = tostring(target.sourcePath or State.project.sourcePath) .. ':' ..
        Model.instanceKey(target.destinationFrame, target.destinationSubset) .. ':' ..
        tostring(target.sourceFrame) .. ':' .. tostring(target.sourceSubset)
    if capture.volumeTargetKey == key then return end
    BinaryImport.CaptureVisual.destroySliceUvPreview()
    capture.sliceUvDraft = UVOps.new()
    capture.sliceUvPreview = false
    local bounds = boundsOfAsset(target.asset, target.sourceFrame, target.sourceSubset)
    if not bounds then return end
    capture.meshScale = BinaryImport.Capture.measureScale(target.asset, target.sourceFrame,
        target.sourceSubset, dpCall)
    if not capture.meshScale then
        capture.meshScale = {diagonal = bounds.diagonal or 0, edgeMean = 0, edgeMinimum = 0}
    end
    capture.tolerance = 0
    capture.tolerancePreset = 1
    local volume = capture.volume
    volume.rx, volume.ry, volume.rz = volume.rx or 0, volume.ry or 0, volume.rz or 0
    volume.x, volume.y, volume.z = bounds.centerX, bounds.centerY, bounds.centerZ
    volume.width = math.max((bounds.maxX - bounds.minX) * 0.25, 0.01)
    volume.height = math.max((bounds.maxY - bounds.minY) * 0.25, 0.01)
    volume.depth = math.max((bounds.maxZ - bounds.minZ) * 0.25, 0.01)
    volume.rx, volume.ry, volume.rz = 0, 0, 0
    capture.volumeTargetKey = key
    capture.analysis = nil
end

BinaryImport.CaptureVisual.updateWire = function(resolved, target)
    if not resolved or not target or not target.instance then
        if State.captureWire then BinaryImport.CaptureWire.release(State.captureWire) end
        return
    end
    BinaryImport.CaptureWire.update(State.captureWire, resolved)
    local wireObject = State.captureWire.captureWire and State.captureWire.captureWire.wireObject
    if wireObject then
        local bounds = sourceBoundsForInstance(target.instance)
        local transform = effectiveInstanceTransform(target.instance)
        applyPreviewTransform(wireObject, bounds, transform)
        wireObject.alwaysOnTop = true
        wireObject.alwaysRender = true
        wireObject.visible = true
    end
end

BinaryImport.CaptureVisual.rebuild = function(volume, sliceMode)
    local visual = State.captureVisual
    if not visual or not volume then return end
    volume.width = math.max(0.01, tonumber(volume.width) or 0.01)
    volume.height = math.max(0.01, tonumber(volume.height) or 0.01)
    volume.depth = math.max(0.01, tonumber(volume.depth) or 0.01)
    local geometryKey = tostring(volume.type) .. ':' .. tostring(sliceMode == true)
    local key = string.format('%s:%s:%.6f:%.6f:%.6f:%.6f:%.6f:%.6f:%.4f:%.4f:%.4f', volume.type,
        tostring(sliceMode and State.capture.sliceToolMode or ''),
        volume.x, volume.y, volume.z, volume.width, volume.height, volume.depth,
        volume.rx or 0, volume.ry or 0, volume.rz or 0)
    if visual.key == key and visual.shape and visual.line then return end
    if visual.geometryKey == geometryKey and visual.shape and visual.line then
        -- Moving the gizmo changes only the object origins. Keep the generated
        -- sphere/cylinder/cube buffers and the line strips; rebuilding those
        -- buffers on every mouse event makes large previews saturate the CPU.
        visual.shape.x, visual.shape.y, visual.shape.z = volume.x, volume.y, volume.z
        visual.line.x, visual.line.y, visual.line.z = volume.x, volume.y, volume.z
        visual.shape:setScale(volume.width, volume.height, volume.depth)
        visual.line:setScale(volume.width, volume.height, volume.depth)
        visual.shape:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
        visual.line:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
        for _, planeLine in pairs(visual.planeLines or {}) do
            planeLine:setPos(volume.x, volume.y, volume.z)
            planeLine:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
        end
        if sliceMode then
            local meshDiagonal = State.capture.meshScale and State.capture.meshScale.diagonal or 0
            local extent = math.max(volume.height, volume.depth, meshDiagonal, 1) * 2
            local planePoints = BinaryImport.Slice.planeLines(volume, extent)
            for index, strips in ipairs(planePoints) do
                local planeLine = visual.planeLines[index]
                if planeLine then
                    planeLine:set(strips[1], 1)
                    planeLine:set(strips[2], 2)
                    planeLine:setPos(volume.x, volume.y, volume.z)
                    planeLine:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
                    planeLine:setScale(1, 1, 1)
                end
            end
            FrameGizmo.rebuild(visual.sliceGizmoEntry,
                {minX = -volume.width * 0.5, minY = -volume.height * 0.5, minZ = -volume.depth * 0.5,
                 maxX = volume.width * 0.5, maxY = volume.height * 0.5, maxZ = volume.depth * 0.5},
                {dx = volume.x, dy = volume.y, dz = volume.z, sx = 1, sy = 1, sz = 1,
                 rx = volume.rx or 0, ry = volume.ry or 0, rz = volume.rz or 0},
                State.capture.sliceToolMode == 'rotation' and 'rotation' or 'position', true)
        end
        PrimitiveGizmo.rebuild(visual.gizmoEntry,
            {minX = -volume.width * 0.5, minY = -volume.height * 0.5, minZ = -volume.depth * 0.5,
             maxX = volume.width * 0.5, maxY = volume.height * 0.5, maxZ = volume.depth * 0.5},
            {dx = volume.x, dy = volume.y, dz = volume.z, sx = 1, sy = 1, sz = 1,
             rx = 0, ry = 0, rz = 0}, not sliceMode,
            {lengthFactor = 0.5, alwaysOnTop = true, alwaysOnTopPriority = 10})
        visual.key = key
        return
    end
    BinaryImport.CaptureVisual.destroy()
    local vertices
    if volume.type == 'cube' or sliceMode then
        vertices = BinaryImport.Capture.cubeGeometry(1, 1, 1)
    else
        vertices = select(1, BinaryImport.Capture.volumeGeometry({
            type = volume.type, width = 1, height = 1, depth = 1,
        }))
    end
    visual.shape = shape:new('3d', volume.x, volume.y, volume.z)
    visual.shape:create(BinaryImport.Capture.doubleSided(vertices), nil, 'mesh_frame_capture_volume')
    visual.shape:setColor(1, 0.65, 0.05, 0.12)
    visual.shape.alwaysOnTop = false
    visual.shape.alwaysRender = true
    visual.line = line:new('3d', volume.x, volume.y, volume.z)
    if volume.type == 'cube' or sliceMode then
        visual.line:drawBounding(visual.shape, false)
    else
        local _, curvedLines = BinaryImport.Capture.volumeGeometry({
            type = volume.type, width = 1, height = 1, depth = 1,
        })
        for _, points in ipairs(curvedLines or {}) do visual.line:add(points) end
    end
    visual.line:setColor(1, 0.75, 0.1, 1)
    visual.line.alwaysOnTop = false
    visual.line.alwaysRender = true
    visual.shape:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
    visual.line:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
    visual.shape:setScale(volume.width, volume.height, volume.depth)
    visual.line:setScale(volume.width, volume.height, volume.depth)
    visual.gizmoEntry = visual.gizmoEntry or {}
    visual.sliceGizmoEntry = visual.sliceGizmoEntry or {}
    visual.planeLines = visual.planeLines or {}
    if sliceMode then
        local meshDiagonal = State.capture.meshScale and State.capture.meshScale.diagonal or 0
        local extent = math.max(volume.height, volume.depth, meshDiagonal, 1) * 2
        for index, strips in ipairs(BinaryImport.Slice.planeLines(volume, extent)) do
            local planeLine = line:new('3d', volume.x, volume.y, volume.z)
            planeLine:add(strips[1])
            planeLine:add(strips[2])
            planeLine.alwaysOnTop = true
            planeLine.alwaysRender = true
            planeLine:setColor(index == 1 and 0.95 or 0.75, index == 1 and 0.2 or 0.15,
                index == 1 and 0.85 or 1, 1)
            planeLine:setAngle(math.rad(volume.rx or 0), math.rad(volume.ry or 0), math.rad(volume.rz or 0))
            visual.planeLines[index] = planeLine
        end
    end
    FrameGizmo.destroy(visual.sliceGizmoEntry)
    if sliceMode then
        FrameGizmo.rebuild(visual.sliceGizmoEntry,
            {minX = -volume.width * 0.5, minY = -volume.height * 0.5, minZ = -volume.depth * 0.5,
             maxX = volume.width * 0.5, maxY = volume.height * 0.5, maxZ = volume.depth * 0.5},
            {dx = volume.x, dy = volume.y, dz = volume.z, sx = 1, sy = 1, sz = 1,
             rx = volume.rx or 0, ry = volume.ry or 0, rz = volume.rz or 0},
            State.capture.sliceToolMode == 'rotation' and 'rotation' or 'position', true)
    end
    PrimitiveGizmo.rebuild(visual.gizmoEntry,
        {minX = -volume.width * 0.5, minY = -volume.height * 0.5, minZ = -volume.depth * 0.5,
         maxX = volume.width * 0.5, maxY = volume.height * 0.5, maxZ = volume.depth * 0.5},
        {dx = volume.x, dy = volume.y, dz = volume.z, sx = 1, sy = 1, sz = 1,
         rx = 0, ry = 0, rz = 0}, not sliceMode,
        {lengthFactor = 0.5, alwaysOnTop = true, alwaysOnTopPriority = 10})
    visual.geometryKey, visual.key = geometryKey, key
end

-- Global by design: this large editor is at Lua's 200 top-level local limit.
showSliceCaptureWorktree = function(target)
    local capture = State.capture
    capture.mode = 'slice'
    capture.volume.type = 'slice'
    capture.active = true
    BinaryImport.CaptureVisual.rebuild(capture.volume, true)
    tImGui.TextWrapped(L('mfe_slice_hint'))
    local toolMode = capture.sliceToolMode == 'rotation' and 2 or 1
    toolMode = tImGui.RadioButton(L('mfe_slice_move') .. '##mfeSliceMove', toolMode, 1)
    tImGui.SameLine()
    toolMode = tImGui.RadioButton(L('mfe_slice_rotate') .. '##mfeSliceRotate', toolMode, 2)
    local nextToolMode = toolMode == 2 and 'rotation' or 'position'
    if nextToolMode ~= capture.sliceToolMode then
        capture.sliceToolMode = nextToolMode
        BinaryImport.CaptureVisual.rebuild(capture.volume, true)
    end
    tImGui.PushItemWidth(180)
    local volume = capture.volume
    local function sliceInput(field, label, minimum)
        local changed, value
        if minimum == nil then
            changed, value = tImGui.InputFloat(label .. '##mfeSlice' .. field, volume[field], 1, 10, '%.3f', 0)
        else
            changed, value = tImGui.DragFloat(label .. '##mfeSlice' .. field, volume[field], 1, minimum, 0, '%.3f')
        end
        if changed then
            volume[field] = minimum and math.max(minimum, value) or value
            capture.sliceAnalysis = nil
            BinaryImport.CaptureVisual.destroySliceUvPreview()
            capture.sliceUvPreview = false
            BinaryImport.CaptureVisual.rebuild(volume, true)
        end
    end
    sliceInput('x', 'X'); sliceInput('y', 'Y'); sliceInput('z', 'Z')
    sliceInput('width', L('mfe_slice_thickness'), 0)
    sliceInput('height', L('mfe_capture_height'), 0.01)
    sliceInput('depth', L('mfe_capture_depth'), 0.01)
    sliceInput('rx', L('mfe_slice_rotation_x'))
    sliceInput('ry', L('mfe_slice_rotation_y'))
    sliceInput('rz', L('mfe_slice_rotation_z'))
    tImGui.PopItemWidth()
    if tImGui.Button(L('mfe_slice_analyze') .. '##mfeSliceAnalyze') then
        local operation = BinaryImport.Slice.newOperation(target.sourceFrame, target.sourceSubset,
            volume, target.destinationFrame)
        operation.sourcePath = State.project.sourcePath
        local ok, analysis, errorMessage = dpCall(BinaryImport.Slice.analyze, target.asset, operation, dpCall)
        capture.sliceAnalysis = ok and analysis or nil
        if capture.sliceAnalysis and capture.sliceUvPreview then
            BinaryImport.CaptureVisual.rebuildSliceUvPreview(target, capture.sliceAnalysis, capture.sliceUvDraft)
        end
        if not capture.sliceAnalysis then
            local message = errorMessage == 'slice_no_two_sides' and L('mfe_slice_no_two_sides') or
                errorMessage or L('mfe_slice_analysis_failed')
            setWarningStatus(message)
        end
    end
    local analysis = capture.sliceAnalysis
    if analysis then
        tImGui.Text(string.format(L('mfe_slice_result_fmt'), analysis.faces or 0,
            analysis.groups[1] and analysis.groups[1].capFaces or 0,
            analysis.groups[2] and analysis.groups[2].capFaces or 0))
        local showUvPreview = tImGui.Checkbox(L('mfe_slice_uv_preview') .. '##mfeSliceUvPreview',
            capture.sliceUvPreview == true)
        if showUvPreview ~= (capture.sliceUvPreview == true) then
            capture.sliceUvPreview = showUvPreview
            if showUvPreview then
                BinaryImport.CaptureVisual.rebuildSliceUvPreview(target, analysis, capture.sliceUvDraft)
            else
                BinaryImport.CaptureVisual.destroySliceUvPreview()
            end
        end
        if capture.sliceUvPreview then
            tImGui.TextWrapped(L('mfe_slice_uv_hint'))
            local draft = capture.sliceUvDraft
            tImGui.PushItemWidth(180)
            local changedScaleU, scaleU = tImGui.DragFloat(L('mfe_uv_scale_u') .. '##mfeSliceUvScaleU',
                draft.scaleU, 0.01, 0.001, 100, '%.3f')
            local changedScaleV, scaleV = tImGui.DragFloat(L('mfe_uv_scale_v') .. '##mfeSliceUvScaleV',
                draft.scaleV, 0.01, 0.001, 100, '%.3f')
            local changedOffsetU, offsetU = tImGui.InputFloat(L('mfe_uv_offset_u') .. '##mfeSliceUvOffsetU',
                draft.offsetU, 0.01, 0.1, '%.3f', 0)
            local changedOffsetV, offsetV = tImGui.InputFloat(L('mfe_uv_offset_v') .. '##mfeSliceUvOffsetV',
                draft.offsetV, 0.01, 0.1, '%.3f', 0)
            local changedRotation, rotation = tImGui.DragFloat(L('mfe_uv_rotation') .. '##mfeSliceUvRotation',
                draft.rotation, 1, -360, 360, '%.1f')
            if changedScaleU then draft.scaleU = math.max(0.001, scaleU) end
            if changedScaleV then draft.scaleV = math.max(0.001, scaleV) end
            if changedOffsetU then draft.offsetU = offsetU end
            if changedOffsetV then draft.offsetV = offsetV end
            if changedRotation then draft.rotation = rotation end
            local previousFlipU, previousFlipV = draft.flipU, draft.flipV
            local flipU = tImGui.Checkbox(L('mfe_uv_flip_u') .. '##mfeSliceUvFlipU', draft.flipU)
            local flipV = tImGui.Checkbox(L('mfe_uv_flip_v') .. '##mfeSliceUvFlipV', draft.flipV)
            if flipU ~= draft.flipU then draft.flipU = flipU end
            if flipV ~= draft.flipV then draft.flipV = flipV end
            tImGui.PopItemWidth()
            if changedScaleU or changedScaleV or changedOffsetU or changedOffsetV or changedRotation or
                    flipU ~= previousFlipU or flipV ~= previousFlipV then
                BinaryImport.CaptureVisual.updateSliceUvPreview(draft)
            end
        end
        tImGui.BeginDisabled(hasPendingTransform())
        if tImGui.Button(L('mfe_slice_queue') .. '##mfeSliceQueue') then
            local operation = BinaryImport.Slice.newOperation(target.sourceFrame, target.sourceSubset,
                volume, target.destinationFrame)
            operation.sourcePath = State.project.sourcePath
            operation.uv = UVOps.copy(capture.sliceUvDraft)
            local before = Model.copy(State.project)
            State.project.captures[#State.project.captures + 1] = operation
            local loaded, loadError = reloadProjectAsset()
            if not loaded then
                State.project = before
                reloadProjectAsset()
                setWarningStatus(L('mfe_slice_apply_failed') .. ': ' .. tostring(loadError or ''))
            else
                History.commit(State.history, before)
                State.modified = true
                capture.sliceAnalysis = nil
                setStatus(L('mfe_slice_queued'))
            end
        end
        tImGui.EndDisabled()
    end
    tImGui.Separator()
    tImGui.TextWrapped(L('mfe_slice_update_hint'))
end

showCaptureWorktree = function()
    local isOpen = openWorktree('capture', L('mfe_capture_worktree') .. '##mfeCaptureWorktree')
    if not isOpen then
        BinaryImport.CaptureVisual.destroy()
        return
    end
    if not State.asset or State.project.sourcePath == '' then
        BinaryImport.CaptureVisual.destroy()
        tImGui.TextWrapped(L('mfe_capture_source_required'))
        tImGui.TreePop()
        return
    end
    local target = normalSelectedTarget()
    if not target or target.kind ~= 'base' then
        BinaryImport.CaptureVisual.destroy()
        tImGui.TextWrapped(L('mfe_capture_base_only'))
        tImGui.TreePop()
        return
    end
    local capture = State.capture
    if capture.topologyAsset ~= State.asset then
        capture.topologyAsset = State.asset
        capture.topologySupported, capture.topologyError =
            BinaryImport.Capture.validateTopologySupport(State.asset, dpCall)
    end
    if not capture.topologySupported then
        BinaryImport.CaptureVisual.destroy()
        tImGui.TextWrapped(L(capture.topologyError or 'mfe_capture_apply_failed'))
        tImGui.TreePop()
        return
    end
    BinaryImport.CaptureVisual.initializeForTarget(target)
    local mode = State.capture.mode == 'slice' and 2 or 1
    mode = tImGui.RadioButton(L('mfe_capture_mode') .. '##mfeCaptureMode', mode, 1)
    tImGui.SameLine()
    mode = tImGui.RadioButton(L('mfe_slice_mode') .. '##mfeSliceMode', mode, 2)
    local nextMode = mode == 2 and 'slice' or 'capture'
    if nextMode ~= State.capture.mode then
        State.capture.mode = nextMode
        State.capture.analysis = nil
        State.capture.sliceAnalysis = nil
        if nextMode == 'slice' then
            State.capture.volume.type = 'slice'
            local sliceBounds = boundsOfAsset(target.asset, target.sourceFrame, target.sourceSubset)
            if sliceBounds then
                local frameHeight = sliceBounds.maxY - sliceBounds.minY
                local frameDepth = sliceBounds.maxZ - sliceBounds.minZ
                local squareSize = math.max(frameHeight, frameDepth) * 2
                State.capture.volume.height = math.max(squareSize, 0.01)
                State.capture.volume.depth = math.max(squareSize, 0.01)
            end
            State.capture.active = true
        else
            State.capture.volume.type = 'cube'
            State.capture.volume.rx, State.capture.volume.ry, State.capture.volume.rz = 0, 0, 0
            State.capture.active = false
        end
        BinaryImport.CaptureVisual.destroy()
        State.markerDirty = true
    end
    if State.capture.mode == 'slice' then
        showSliceCaptureWorktree(target)
        tImGui.TreePop()
        return
    end
    local volume = capture.volume
    tImGui.TextWrapped(L('mfe_capture_hint'))
    tImGui.PushItemWidth(180)
    local types = {'cube', 'sphere', 'cylinder'}
    local typeIndex = volume.type == 'sphere' and 2 or volume.type == 'cylinder' and 3 or 1
    local changedType, nextType = tImGui.Combo(L('capture_volume_cube') .. '##mfeCaptureVolume', typeIndex,
        {L('capture_volume_cube'), L('capture_volume_sphere'), L('capture_volume_cylinder')})
    if changedType then
        volume.type = types[nextType]
        capture.analysis = nil
        BinaryImport.CaptureVisual.rebuild(volume)
    end
    local active = tImGui.Checkbox(L('mfe_capture_start') .. '##mfeCaptureStart', capture.active == true)
    if active ~= (capture.active == true) then
        capture.active = active
        capture.analysis = nil
        State.markerDirty = true
        if active then
            BinaryImport.CaptureVisual.rebuild(volume)
        else
            local operation = BinaryImport.Capture.newOperation(target.sourceFrame, target.sourceSubset, volume,
                target.destinationFrame)
            operation.sourcePath = State.project.sourcePath
            local ok, analysis, errorMessage = dpCall(BinaryImport.Capture.analyze,
                target.asset, operation, dpCall)
            capture.analysis = ok and analysis or nil
            if not capture.analysis then setWarningStatus(errorMessage or L('mfe_capture_analysis_failed')) end
            BinaryImport.CaptureVisual.destroy()
        end
    end
    local function captureInput(field, label)
        local changed, value = tImGui.DragFloat(label .. '##mfeCapture' .. field, volume[field], 1, 0.01, 0, '%.2f')
        if changed then
            volume[field] = math.max(0.01, value)
            capture.analysis = nil
            BinaryImport.CaptureVisual.rebuild(volume)
        end
    end
    if capture.active then
        captureInput('x', 'X'); captureInput('y', 'Y'); captureInput('z', 'Z')
        captureInput('width', L('mfe_capture_width')); captureInput('height', L('mfe_capture_height'))
        captureInput('depth', L('mfe_capture_depth'))
        BinaryImport.CaptureVisual.rebuild(volume)
    end
    tImGui.PopItemWidth()

    local analysis = capture.analysis
    if not analysis then BinaryImport.CaptureVisual.updateWire(nil, nil) end
    if analysis then
        tImGui.Separator()
        tImGui.Text(L('capture_results'))
        if tImGui.BeginTable('mfeCaptureResults', 6,
                tImGui.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg')) then
            tImGui.TableSetupColumn(L('select'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 42)
            tImGui.TableSetupColumn(L('capture_algorithm'))
            tImGui.TableSetupColumn(L('capture_faces'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 60)
            tImGui.TableSetupColumn(L('capture_vertices'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 70)
            tImGui.TableSetupColumn(L('capture_islands'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 60)
            tImGui.TableSetupColumn(L('capture_removed'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 70)
            tImGui.TableHeadersRow()
            for index, algorithm in ipairs(analysis.algorithms or {}) do
                local result = algorithm.resolved or {}
                tImGui.TableNextRow()
                tImGui.TableSetColumnIndex(0)
                analysis.selected = tImGui.RadioButton('##mfeCaptureAlgorithm' .. index,
                    analysis.selected, index)
                tImGui.TableSetColumnIndex(1); tImGui.Text(algorithm.label)
                tImGui.TableSetColumnIndex(2); tImGui.Text(tostring(result.faces or 0))
                tImGui.TableSetColumnIndex(3); tImGui.Text(tostring(result.vertices or 0))
                tImGui.TableSetColumnIndex(4); tImGui.Text(tostring(result.islands or 0))
                tImGui.TableSetColumnIndex(5); tImGui.Text(tostring(result.removed or 0))
            end
            tImGui.EndTable()
        end
        if analysis.auto then
            local result = analysis.algorithms[1] and analysis.algorithms[1].resolved or {}
            tImGui.TextWrapped(string.format(L('mfe_capture_auto_result_fmt'), result.subsets or 0,
                result.faces or 0, result.islands or 0))
        end
        local selected = analysis.algorithms[analysis.selected or 1]
        local resolved = selected and selected.resolved
        BinaryImport.CaptureVisual.updateWire(resolved, target)
        tImGui.BeginDisabled(not resolved or (resolved.faces or 0) <= 0 or hasPendingTransform())
        if tImGui.Button(L('mfe_capture_queue') .. '##mfeCaptureQueue') then
            local operation = BinaryImport.Capture.newOperation(target.sourceFrame, target.sourceSubset, volume)
            operation.sourcePath = State.project.sourcePath
            operation.auto = analysis.auto == true
            operation.autoMode = capture.autoMode or 'edges'
            operation.tolerance = capture.tolerance or 0
            operation.minFaces = capture.minFaces or 1
            if operation.auto then operation.algorithm = 'center'
            else operation.algorithm = selected and selected.id or 'center' end
            operation.filterIslands = false
            local before = Model.copy(State.project)
            State.project.captures[#State.project.captures + 1] = operation
            local loaded, loadError = reloadProjectAsset()
            if not loaded then
                State.project = before
                reloadProjectAsset()
                setWarningStatus(L('mfe_capture_apply_failed') .. ': ' .. tostring(loadError or ''))
            else
                History.commit(State.history, before)
                State.modified = true
                capture.analysis = nil
                setStatus(L('mfe_capture_queued'))
            end
        end
        tImGui.EndDisabled()
    end
    if not capture.active then
        tImGui.Separator()
        tImGui.Text(L('capture_auto'))
        capture.autoMode = capture.autoMode or 'edges'
        local autoModes = {'indices', 'vertices', 'edges'}
        local autoIndex = capture.autoMode == 'indices' and 1 or capture.autoMode == 'vertices' and 2 or 3
        tImGui.PushItemWidth(180)
        local changedMode, nextMode = tImGui.Combo(L('capture_auto_connectivity') .. '##mfeCaptureAutoMode', autoIndex,
            {L('capture_auto_indices'), L('capture_auto_vertices'), L('capture_auto_edges')})
        if changedMode then capture.autoMode = autoModes[nextMode]; capture.analysis = nil end
        local scale = capture.meshScale
        if scale then
            tImGui.Text(string.format(L('mfe_capture_mesh_diagonal_fmt'), scale.diagonal or 0))
            tImGui.Text(string.format(L('mfe_capture_mesh_edge_fmt'), scale.edgeMean or 0,
                scale.edgeMinimum or 0))
            local preset = capture.tolerancePreset or 1
            local changedPreset, nextPreset = tImGui.Combo(
                L('mfe_capture_tolerance_preset') .. '##mfeCaptureTolerancePreset', preset,
                {L('mfe_capture_tolerance_exact'), L('mfe_capture_tolerance_small'),
                 L('mfe_capture_tolerance_medium'), L('mfe_capture_tolerance_large'),
                 L('mfe_capture_tolerance_custom')})
            if changedPreset then
                capture.tolerancePreset = nextPreset
                local fractions = {[1] = 0, [2] = 0.001, [3] = 0.01, [4] = 0.05}
                if fractions[nextPreset] ~= nil then
                    local reference = (scale.edgeMean and scale.edgeMean > 0 and scale.edgeMean) or
                        (scale.diagonal or 0)
                    capture.tolerance = reference * fractions[nextPreset]
                    capture.analysis = nil
                end
            end
        end
        local changedTolerance, tolerance = tImGui.InputFloat(L('capture_auto_tolerance') .. '##mfeCaptureTolerance',
            capture.tolerance or 0, 0, 0, '%.6f', 0)
        if changedTolerance then
            capture.tolerance = math.max(0, tolerance)
            capture.tolerancePreset = 5
            capture.analysis = nil
        end
        local changedMin, minFaces = tImGui.InputInt(L('capture_auto_min_faces') .. '##mfeCaptureMinFaces',
            capture.minFaces or 1, 1, 10, 0)
        if changedMin then capture.minFaces = math.max(1, minFaces); capture.analysis = nil end
        tImGui.PopItemWidth()
        if tImGui.Button(L('mfe_capture_auto_run') .. '##mfeCaptureAutoRun') then
            local operation = BinaryImport.Capture.newOperation(target.sourceFrame, target.sourceSubset, volume,
                target.destinationFrame)
            operation.sourcePath = State.project.sourcePath
            operation.auto, operation.autoMode = true, capture.autoMode
            operation.tolerance, operation.minFaces = capture.tolerance or 0, capture.minFaces or 1
            local ok, analysis, errorMessage = dpCall(BinaryImport.Capture.analyze,
                target.asset, operation, dpCall)
            capture.analysis = ok and analysis or nil
            if not capture.analysis then setWarningStatus(errorMessage or L('mfe_capture_analysis_failed')) end
        end
    end
    if #(State.project.captures or {}) > 0 then
        tImGui.Separator()
        tImGui.Text(string.format(L('mfe_capture_queued_count'), #State.project.captures))
        tImGui.TextWrapped(L('mfe_capture_update_hint'))
        for index, operation in ipairs(State.project.captures) do
            local operationName = operation.kind == 'slice' and L('mfe_slice_mode') or
                (operation.auto and 'AutoCapture' or operation.algorithm)
            tImGui.Text(string.format('%d: frame %d, subset %d, %s', index, operation.destinationFrame or
                operation.frame, operation.subset, operationName))
            tImGui.SameLine()
            if tImGui.SmallButton(L('mfe_remove_queued_action') .. '##mfeCaptureRemove' .. index) then
                local before = Model.copy(State.project)
                BinaryImport.clearCaptureInstances()
                table.remove(State.project.captures, index)
                local loaded, loadError = reloadProjectAsset()
                if loaded then
                    History.commit(State.history, before)
                    State.modified = true
                    capture.analysis = nil
                    setStatus(L('mfe_capture_removed'))
                else
                    State.project = before
                    reloadProjectAsset()
                    setWarningStatus(L('mfe_capture_apply_failed') .. ': ' .. tostring(loadError or ''))
                end
                break
            end
        end
    end
    tImGui.TreePop()
end

local function showNormalSubsetWorktree(frame, subset, hasNormals, normals)
    local target = normalTargetRef(frame, subset)
    if not target then return end
    local count = target.asset:getTotalVertex(target.sourceFrame, target.sourceSubset) or 0
    if count <= 0 then return end
    local label = string.format('%s %d (%d)', L('normal_subset_label'), subset, count)
    if not tImGui.TreeNodeEx(label .. '##mfeNormalSubset' .. frame .. '_' .. subset, 0) then return end

    tImGui.BeginDisabled(not hasNormals or hasPendingTransform())
    if tImGui.Button(L('normal_flip_all') .. '##mfeNormalFlipAll' .. frame .. '_' .. subset) then
        applyNormalAction('flip', 'subset', frame, subset)
    end
    tImGui.SameLine()
    if tImGui.Button(L('normal_apply_all') .. '##mfeNormalApplyAll' .. frame .. '_' .. subset) then
        applyNormalAction('apply', 'subset', frame, subset)
    end
    tImGui.EndDisabled()

    local pageKey = NormalOps.key(frame, subset, 0)
    local page = State.normalPages[pageKey] or 1
    local totalPages = math.max(1, math.ceil(count / 100))
    page = math.max(1, math.min(page, totalPages))
    if totalPages > 1 then
        tImGui.BeginDisabled(page <= 1)
        if tImGui.Button(L('normal_page_previous') .. '##mfeNormalPrevious' .. frame .. '_' .. subset) then
            page = page - 1
        end
        tImGui.EndDisabled()
        tImGui.SameLine()
        tImGui.BeginDisabled(page >= totalPages)
        if tImGui.Button(L('normal_page_next') .. '##mfeNormalNext' .. frame .. '_' .. subset) then
            page = page + 1
        end
        tImGui.EndDisabled()
        tImGui.SameLine()
        local first = (page - 1) * 100 + 1
        local last = math.min(count, first + 99)
        tImGui.TextDisabled(string.format(L('normal_page_fmt'), page, totalPages, first, last, count))
    end
    State.normalPages[pageKey] = page
    local pageData = normalPageData(target, page)
    local geometry = normalGeometryData(target)
    tImGui.BeginDisabled(not hasNormals)
    if tImGui.BeginTable('mfeNormalVertexTable' .. frame .. '_' .. subset, 5,
            tImGui.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg', 'ImGuiTableFlags_ScrollY'),
            {x = 0, y = math.min(#pageData.values * 24 + 30, 260)}) then
        tImGui.TableSetupColumn(L('normal_col_idx'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 30)
        tImGui.TableSetupColumn('NX', tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 56)
        tImGui.TableSetupColumn('NY', tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 56)
        tImGui.TableSetupColumn('NZ', tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 56)
        tImGui.TableSetupColumn(L('normal_col_status'))
        tImGui.TableHeadersRow()
        tImGui.PushItemWidth(52)
        for offset, value in ipairs(pageData.values) do
            local vertex = pageData.first + offset - 1
            tImGui.TableNextRow()
            tImGui.TableSetColumnIndex(0)
            tImGui.Text(tostring(vertex))
            tImGui.TableSetColumnIndex(1)
            local changedX, nx = tImGui.DragFloat('##mfeNormalX' .. frame .. '_' .. subset .. '_' .. vertex,
                value.nx or 0, 0.01, 0, 0, '%.3f')
            tImGui.TableSetColumnIndex(2)
            local changedY, ny = tImGui.DragFloat('##mfeNormalY' .. frame .. '_' .. subset .. '_' .. vertex,
                value.ny or 0, 0.01, 0, 0, '%.3f')
            tImGui.TableSetColumnIndex(3)
            local changedZ, nz = tImGui.DragFloat('##mfeNormalZ' .. frame .. '_' .. subset .. '_' .. vertex,
                value.nz or 0, 0.01, 0, 0, '%.3f')
            tImGui.TableSetColumnIndex(4)
            local status, statusColor = normalStatusText(value, geometry[vertex])
            tImGui.PushStyleColor('ImGuiCol_Text', statusColor)
            tImGui.Text(status)
            tImGui.PopStyleColor()
            tImGui.SameLine()
            if tImGui.SmallButton(L('mfe_normal_flip_short') .. '##mfeNormalFlip' .. frame .. '_' .. subset .. '_' .. vertex) then
                flipNormalVertex(target, vertex, value)
            end
            tImGui.SameLine()
            if tImGui.SmallButton(L('normal_apply_short') .. '##mfeNormalApply' .. frame .. '_' .. subset .. '_' .. vertex) then
                applyNormalVertex(target, vertex)
            end
            if changedX or changedY or changedZ then
                commitNormalVertex(target, vertex, {
                    nx = changedX and nx or value.nx,
                    ny = changedY and ny or value.ny,
                    nz = changedZ and nz or value.nz,
                })
            end
        end
        tImGui.PopItemWidth()
        tImGui.EndTable()
    end
    tImGui.EndDisabled()
    tImGui.TreePop()
end

local function showNormalWorktree()
    local isOpen = openWorktree('normals', L('mfe_normals_worktree') .. '##mfeNormalsWorktree')
    if not isOpen then
        if State.openWorktree ~= 'normals' then NormalVisual.destroy(State, dpCall) end
        return
    end
    if not State.asset then
        NormalVisual.destroy(State, dpCall)
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end
    local normals = normalState()
    local hasNormals = normalHasNormals()
    local frame = math.max(1, tonumber(State.project.selectedFrame) or 1)
    local frameCount = projectFrameCount()
    local hasText = hasNormals and L('mfe_normals_yes') or L('mfe_normals_no')
    updateNormalVisualization(true, hasNormals)
    tImGui.Text(string.format(L('mfe_has_normals'), hasText))
    tImGui.BeginDisabled(hasPendingTransform())
    tImGui.BeginDisabled(normals.mode == 'remove')
    if tImGui.Button(L('remove_normals') .. '##mfeRemoveNormals') then setNormalMode('remove') end
    tImGui.EndDisabled()
    tImGui.SameLine()
    tImGui.BeginDisabled(normals.mode == 'add' and hasNormals)
    if tImGui.Button(L('add_normals') .. '##mfeAddNormals') then setNormalMode('add') end
    tImGui.EndDisabled()
    tImGui.EndDisabled()
    tImGui.Separator()
    tImGui.Text(L('normal_method'))
    tImGui.PushItemWidth(220)
    local changed, method = tImGui.Combo('##mfeNormalMethod', normals.normalMethod,
        {L('normal_method_repair'), L('normal_method_uniform'), L('normal_method_surfaces')})
    tImGui.PopItemWidth()
    if changed then normals.normalMethod = method; State.modified = true end
    if normals.normalMethod == 3 then
        tImGui.PushItemWidth(140)
        changed, normals.normalSurfaceAngle = tImGui.DragFloat(
            L('normal_surface_angle') .. '##mfeNormalSurfaceAngle', normals.normalSurfaceAngle, 1, 1, 89, '%.1f')
        tImGui.PopItemWidth()
        if changed then State.modified = true end
    end
    tImGui.BeginDisabled(not hasNormals or hasPendingTransform())
    if tImGui.Button(L('mfe_normal_apply_all_frames') .. '##mfeApplyNormalAll') then
        applyNormalAction('apply', 'all')
    end
    tImGui.EndDisabled()
    tImGui.BeginDisabled(not hasNormals or hasPendingTransform())
    if tImGui.Button(L('mfe_normal_apply_frame') .. '##mfeApplyNormalFrame') then
        applyNormalAction('apply', 'frame')
    end
    tImGui.EndDisabled()
    tImGui.TextWrapped(L('mfe_normal_frame_scope_hint'))
    tImGui.TextWrapped(L('mfe_normal_table_hint'))
    if frame > frameCount then
        tImGui.TextWrapped(L('mfe_normal_no_target'))
        tImGui.TreePop()
        return
    end
    local subsets = {}
    for _, instance in ipairs(State.project.instances or {}) do
        if instanceFrame(instance) == frame and not instanceRemoved(instance) then
            subsets[instanceSubset(instance)] = true
        end
    end
    local subsetList = {}
    for subset in pairs(subsets) do subsetList[#subsetList + 1] = subset end
    table.sort(subsetList)
    for _, subset in ipairs(subsetList) do
        if normalTargetRef(frame, subset) then
            showNormalSubsetWorktree(frame, subset, hasNormals, normals)
        end
    end
    tImGui.Separator()
    tImGui.BeginDisabled(not hasNormals or hasPendingTransform())
    if tImGui.Button(L('mfe_normal_flip_frame') .. '##mfeFlipNormalFrame') then
        applyNormalAction('flip', 'frame')
    end
    tImGui.SameLine()
    if tImGui.Button(L('mfe_normal_flip_all_frames') .. '##mfeFlipNormalAll') then
        applyNormalAction('flip', 'all')
    end
    tImGui.EndDisabled()
    tImGui.TreePop()
end

local function applyUvAction(scope)
    if hasPendingTransform() then return false end
    if scope == 'subset' and not subsetSelectionActive() then return false end
    if scope == 'frame' and State.project.frameScope ~= 'current' then return false end
    if scope == 'all' and State.project.frameScope ~= 'all' then return false end
    local targets = scope == 'subset' and {normalSelectedTarget()} or normalTargets(scope)
    if not targets[1] then
        setWarningStatus(L('mfe_uv_no_target'))
        return false
    end
    local before = Model.copy(State.project)
    local edits = uvState().edits
    for _, target in ipairs(targets) do
        edits[Model.instanceKey(target.destinationFrame, target.destinationSubset)] = UVOps.copy(State.uvDraft)
    end
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_transform_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(string.format(L('mfe_uv_changed_fmt'), #targets))
    return true
end

local function showUvWorktree()
    if not openWorktree('uv', L('mfe_uv_worktree') .. '##mfeUvWorktree') then return end
    if not State.asset then
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end
    local target = normalSelectedTarget()
    if not target then
        if State.uvPreviewOnly then
            State.uvPreviewOnly = false
            State.uvPreviewDirty = true
        end
        tImGui.TextWrapped(L('mfe_uv_no_target'))
        tImGui.TreePop()
        return
    end
    local targetKey = Model.instanceKey(target.destinationFrame, target.destinationSubset)
    if State.uvDraftKey ~= targetKey then
        local saved = uvState().edits[targetKey]
        State.uvDraft = saved and UVOps.copy(saved) or UVOps.new()
        State.uvDraftKey = targetKey
        State.uvPreviewDirty = true
    end
    local hasUvs = UVOps.hasUvs(target.asset, target.sourceFrame, target.sourceSubset)
    tImGui.Text(string.format(L('mfe_uv_has'), hasUvs and L('mfe_uv_yes') or L('mfe_uv_no')))
    local draft = State.uvDraft
    local previewOnly = tImGui.Checkbox(L('mfe_uv_preview_only') .. '##mfeUvPreviewOnly', State.uvPreviewOnly)
    showTooltip(L('mfe_uv_preview_shader_hint'))
    if previewOnly ~= State.uvPreviewOnly then
        State.uvPreviewOnly = previewOnly
        State.uvPreviewDirty = true
    end
    tImGui.PushItemWidth(180)
    local mappings = {
        L('mfe_uv_mapping_existing'), L('mfe_uv_mapping_planar'),
        L('mfe_uv_mapping_cylindrical'), L('mfe_uv_mapping_spherical'),
        L('mfe_uv_mapping_toroidal'),
    }
    local mappingIndex = ({
        existing = 1, planar = 2, cylindrical = 3, spherical = 4, toroidal = 5,
    })[draft.mapping] or 1
    local changed, value = tImGui.Combo(L('mfe_uv_mapping') .. '##mfeUvMapping', mappingIndex, mappings)
    if changed then
        draft.mapping = ({'existing', 'planar', 'cylindrical', 'spherical', 'toroidal'})[value]
        State.uvPreviewDirty = true
    end
    local changedScaleU, scaleU = tImGui.DragFloat(L('mfe_uv_scale_u') .. '##mfeUvScaleU', draft.scaleU, 0.01, 0.001, 100, '%.3f')
    local changedScaleV, scaleV = tImGui.DragFloat(L('mfe_uv_scale_v') .. '##mfeUvScaleV', draft.scaleV, 0.01, 0.001, 100, '%.3f')
    local changedOffsetU, offsetU = tImGui.DragFloat(L('mfe_uv_offset_u') .. '##mfeUvOffsetU', draft.offsetU, 0.01, 0, 0, '%.3f')
    local changedOffsetV, offsetV = tImGui.DragFloat(L('mfe_uv_offset_v') .. '##mfeUvOffsetV', draft.offsetV, 0.01, 0, 0, '%.3f')
    local changedRotation, rotation = tImGui.DragFloat(L('mfe_uv_rotation') .. '##mfeUvRotation', draft.rotation, 1, -360, 360, '%.1f')
    if changedScaleU then draft.scaleU = math.max(0.001, scaleU); State.uvPreviewDirty = true end
    if changedScaleV then draft.scaleV = math.max(0.001, scaleV); State.uvPreviewDirty = true end
    if changedOffsetU then draft.offsetU = offsetU; State.uvPreviewDirty = true end
    if changedOffsetV then draft.offsetV = offsetV; State.uvPreviewDirty = true end
    if changedRotation then draft.rotation = rotation; State.uvPreviewDirty = true end
    local flipU = tImGui.Checkbox(L('mfe_uv_flip_u') .. '##mfeUvFlipU', draft.flipU)
    local flipV = tImGui.Checkbox(L('mfe_uv_flip_v') .. '##mfeUvFlipV', draft.flipV)
    if flipU ~= draft.flipU then draft.flipU = flipU; State.uvPreviewDirty = true end
    if flipV ~= draft.flipV then draft.flipV = flipV; State.uvPreviewDirty = true end
    tImGui.PopItemWidth()

    local disabled = hasPendingTransform()
    local subsetActionDisabled = disabled or not subsetSelectionActive()
    local frameActionDisabled = disabled or State.project.frameScope ~= 'current'
    local allFramesActionDisabled = disabled or State.project.frameScope ~= 'all'
    tImGui.BeginDisabled(subsetActionDisabled)
    if tImGui.Button(L('mfe_uv_apply_subset') .. '##mfeUvApplySubset') then applyUvAction('subset') end
    tImGui.EndDisabled()
    tImGui.BeginDisabled(frameActionDisabled)
    if tImGui.Button(L('mfe_uv_apply_frame') .. '##mfeUvApplyFrame') then applyUvAction('frame') end
    tImGui.EndDisabled()
    tImGui.BeginDisabled(allFramesActionDisabled)
    if tImGui.Button(L('mfe_uv_apply_all') .. '##mfeUvApplyAll') then applyUvAction('all') end
    tImGui.EndDisabled()
    tImGui.BeginDisabled(disabled)
    if tImGui.Button(L('mfe_uv_reset') .. '##mfeUvReset') then
        State.uvDraft = UVOps.new()
        State.uvPreviewDirty = true
    end
    tImGui.EndDisabled()
    if disabled then tImGui.TextDisabled(L('mfe_selection_locked_hint')) end
    tImGui.TreePop()
end

local function textureTargetsFromControls()
    local targets = {}
    local targetFrame = State.textureTarget.frame
    local targetSubset = State.textureTarget.subset
    for _, instance in ipairs(State.project.instances or {}) do
        local frame = instanceFrame(instance)
        local subset = instanceSubset(instance)
        if not instanceRemoved(instance) and (targetFrame == 0 or frame == targetFrame) and
                (targetSubset == 0 or subset == targetSubset) then
            local target = normalTargetRef(frame, subset)
            if target then targets[#targets + 1] = target end
        end
    end
    table.sort(targets, function(left, right)
        if left.destinationFrame == right.destinationFrame then
            return left.destinationSubset < right.destinationSubset
        end
        return left.destinationFrame < right.destinationFrame
    end)
    return targets
end

local function textureReferenceTarget()
    return textureTargetsFromControls()[1]
end

local function currentTextureForTarget(target, role)
    local overrides = instanceTextureOverrides(target.instance)
    if overrides and overrides[role] ~= nil then return overrides[role] end
    local ok, value = dpCall(function()
        return TextureOps.read(target.asset, target.sourceFrame, target.sourceSubset, role)
    end)
    return ok and value or ''
end

local function textureValueForTargets(targets, role)
    if #targets == 0 then return '', false end
    local first = currentTextureForTarget(targets[1], role)
    for index = 2, #targets do
        if currentTextureForTarget(targets[index], role) ~= first then return '', true end
    end
    return first, false
end

local function applyTextureAction(clear)
    if hasPendingTransform() then return false end
    if State.textureTarget.stage ~= 0 then
        setWarningStatus(L('mfe_texture_stage_unavailable'))
        return false
    end
    local targets = textureTargetsFromControls()
    if #targets == 0 then
        setWarningStatus(L('mfe_texture_no_target'))
        return false
    end
    local value = clear and '' or (State.textureDraft.filename or '')
    if not clear and value == '' then
        setWarningStatus(L('mfe_texture_no_filename'))
        return false
    end
    local before = Model.copy(State.project)
    local role = State.textureDraft.role
    for _, target in ipairs(targets) do
        target.instance.textures = target.instance.textures or {}
        target.instance.textures[role] = value
    end
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_transform_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    History.commit(State.history, before)
    State.modified = true
    setStatus(string.format(L(clear and 'mfe_texture_cleared_fmt' or 'mfe_texture_set_fmt'),
        role, #targets))
    return true
end

local function applyMaterialAction()
    if hasPendingTransform() then return false end
    local draft = State.materialDraft or Material.copy(projectMaterial())
    if Material.equal(draft, projectMaterial()) then return false end
    local before = Model.copy(State.project)
    State.project.material = Material.copy(draft)
    local loaded, loadError = reloadProjectAsset()
    if not loaded then
        State.project = before
        reloadProjectAsset()
        setWarningStatus(L('mfe_material_apply_failed') .. ': ' .. tostring(loadError or ''))
        return false
    end
    State.materialDraft = Material.copy(State.project.material)
    History.commit(State.history, before)
    State.modified = true
    setStatus(L('mfe_material_applied'))
    return true
end

local function showMaterialWorktree()
    if not openWorktree('material', L('mfe_material_worktree') .. '##mfeMaterialWorktree') then return end
    if not State.asset then
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end
    if not State.materialDraft then State.materialDraft = Material.copy(projectMaterial()) end
    local current = projectMaterial()
    local draft = State.materialDraft
    local flags = 0

    local function editColor(key, label)
        local changed, value = tImGui.ColorEdit4(label .. '##mfeMaterial' .. key, draft[key], flags)
        if changed and value then draft[key] = copyColor(value) end
    end

    tImGui.TextWrapped(L('mfe_material_scope_hint'))
    tImGui.PushItemWidth(190)
    editColor('Diffuse', L('diffuse'))
    editColor('Ambient', L('ambient'))
    editColor('Specular', L('specular'))
    editColor('Emissive', L('emissive'))
    local powerChanged, power = tImGui.InputFloat(L('power') .. '##mfeMaterialPower', draft.Power,
        0.1, 1, '%.2f', flags)
    if powerChanged and power then draft.Power = math.max(0, power) end
    tImGui.PopItemWidth()

    local changed = not Material.equal(draft, current)
    if changed then
        tImGui.PushStyleColor(tImGui.Flags('ImGuiCol_Text'), {r = 1, g = 1, b = 0, a = 1})
        tImGui.Text(L('unsaved_changes'))
        tImGui.PopStyleColor(1)
    end
    tImGui.BeginDisabled(not changed or hasPendingTransform())
    if tImGui.Button(L('apply_btn') .. '##mfeMaterialApply') then applyMaterialAction() end
    tImGui.EndDisabled()
    tImGui.SameLine()
    tImGui.BeginDisabled(not changed)
    if tImGui.Button(L('mfe_material_reset') .. '##mfeMaterialReset') then
        State.materialDraft = Material.copy(current)
    end
    tImGui.EndDisabled()
    tImGui.TreePop()
end

local function showTextureWorktree()
    if not openWorktree('texture', L('mfe_texture_worktree') .. '##mfeTextureWorktree') then return end
    if not State.asset then
        tImGui.TextWrapped(L('mfe_empty_project_help'))
        tImGui.TreePop()
        return
    end
    local target = normalSelectedTarget()
    if not target then
        tImGui.TextWrapped(L('mfe_texture_no_target'))
        tImGui.TreePop()
        return
    end
    local stageOptions = {L('mfe_texture_stage_primary'), L('mfe_texture_stage_fx')}
    tImGui.PushItemWidth(190)
    local changedStage, stage = tImGui.Combo(L('mfe_texture_stage') .. '##mfeTextureStage',
        State.textureTarget.stage + 1, stageOptions)
    if changedStage then State.textureTarget.stage = stage - 1 end

    local frameItems = {L('mfe_texture_target_all')}
    for frame = 1, projectFrameCount() do frameItems[#frameItems + 1] = tostring(frame) end
    local changedFrame, frameValue = tImGui.Combo(L('mfe_texture_target_frame') .. '##mfeTextureTargetFrame',
        State.textureTarget.frame + 1, frameItems)
    if changedFrame then
        State.textureTarget.frame = frameValue - 1
        local maxSubset = State.textureTarget.frame > 0 and
            projectFrameSubsetCount(State.textureTarget.frame) or 0
        if State.textureTarget.subset > maxSubset then State.textureTarget.subset = 0 end
    end
    local subsetItems = {L('mfe_texture_target_all')}
    local maxSubset = State.textureTarget.frame > 0 and
        projectFrameSubsetCount(State.textureTarget.frame) or 0
    if State.textureTarget.frame == 0 then
        for _, instance in ipairs(State.project.instances or {}) do
            if not instanceRemoved(instance) then
                maxSubset = math.max(maxSubset, instanceSubset(instance) or 0)
            end
        end
    end
    for subset = 1, maxSubset do subsetItems[#subsetItems + 1] = tostring(subset) end
    local changedSubset, subsetValue = tImGui.Combo(L('mfe_texture_target_subset') .. '##mfeTextureTargetSubset',
        State.textureTarget.subset + 1, subsetItems)
    if changedSubset then State.textureTarget.subset = subsetValue - 1 end
    tImGui.PopItemWidth()

    local roleNames = {
        L('mfe_texture_role_primary'), L('mfe_texture_role_normal'),
        L('mfe_texture_role_specular'), L('mfe_texture_role_emissive'),
        L('mfe_texture_role_mask'),
    }
    local roles = TextureOps.ROLES
    local roleIndex = 1
    for index, role in ipairs(roles) do
        if role == State.textureDraft.role then roleIndex = index; break end
    end
    local targets = textureTargetsFromControls()
    local targetSignature = tostring(State.textureTarget.stage) .. ':' ..
        tostring(State.textureTarget.frame) .. ':' .. tostring(State.textureTarget.subset)
    local targetChanged = State.textureDraftTargetKey ~= targetSignature
    local changedRole
    local current = textureValueForTargets(targets, State.textureDraft.role)
    tImGui.Text(L('mfe_texture_role'))
    if tImGui.BeginTable('mfeTextureRoleTable', 3,
            tImGui.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg')) then
        tImGui.TableSetupColumn(L('select'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 55)
        tImGui.TableSetupColumn(L('mfe_texture_role'), tImGui.Flags('ImGuiTableColumnFlags_WidthFixed'), 100)
        tImGui.TableSetupColumn(L('mfe_texture_current'))
        tImGui.TableHeadersRow()
        for index, role in ipairs(roles) do
            tImGui.TableNextRow()
            tImGui.TableSetColumnIndex(0)
            roleIndex = tImGui.RadioButton('##mfeTextureRole' .. index, roleIndex, index)
            tImGui.TableSetColumnIndex(1)
            tImGui.Text(roleNames[index])
            tImGui.TableSetColumnIndex(2)
            local value, varies = textureValueForTargets(targets, role)
            local display = varies and L('mfe_texture_varies') or
                (value ~= '' and tUtil.getShortName(value) or L('mfe_texture_none'))
            tImGui.TextDisabled(display)
        end
        tImGui.EndTable()
    end
    changedRole = roles[roleIndex] ~= State.textureDraft.role
    if changedRole then
        State.textureDraft.role = roles[roleIndex] or 'primary'
        current = textureValueForTargets(targets, State.textureDraft.role)
    end
    if targetChanged or changedRole then
        State.textureDraftTargetKey = targetSignature
        State.textureDraft.filename = current
    end
    tImGui.PushItemWidth(220)
    local changedFilename, filename = tImGui.InputText(L('mfe_texture_filename') .. '##mfeTextureFilename',
        State.textureDraft.filename or '', 512, 0)
    if changedFilename and filename ~= nil then State.textureDraft.filename = filename end
    tImGui.SameLine()
    if tImGui.Button(L('mfe_texture_browse') .. '##mfeTextureBrowse') then
        local picked = mbm.openFile(State.project.sourcePath or '',
            table.unpack(tUtil.supported_images or {'png', 'jpg', 'bmp', 'tga'}))
        if type(picked) == 'table' then picked = picked[1] end
        if picked and picked ~= '' then State.textureDraft.filename = picked end
    end
    tImGui.PopItemWidth()

    local disabled = State.textureTarget.stage ~= 0 or hasPendingTransform() or #targets == 0
    tImGui.BeginDisabled(disabled)
    if tImGui.Button(L('mfe_texture_set') .. '##mfeTextureSet') then applyTextureAction(false) end
    tImGui.SameLine()
    if tImGui.Button(L('mfe_texture_clear_action') .. '##mfeTextureClearAction') then applyTextureAction(true) end
    tImGui.EndDisabled()
    if State.textureTarget.stage ~= 0 then tImGui.TextDisabled(L('mfe_texture_stage_unavailable')) end
    if #targets == 0 then tImGui.TextDisabled(L('mfe_texture_no_target')) end
    tImGui.TreePop()
end

BinaryImport.showResolutionWindow = function()
    local prompt = State.binaryImportPrompt
    if not prompt then return end
    tUtil.setInitialWindowPositionLeft('mfe_binary_import_resolution', 370, 40, 520, 640, 300)
    local opened = tImGui.Begin(L('mfe_binary_import_resolution_title'), false,
        tImGui.Flags('ImGuiWindowFlags_NoCollapse', 'ImGuiWindowFlags_AlwaysAutoResize'))
    if opened then
        tImGui.TextWrapped(L('mfe_binary_import_resolution_help'))
        tImGui.TextWrapped(string.format(L('mfe_binary_import_resolution_source_fmt'),
            tUtil.getShortName(prompt.sourcePath), prompt.sourceFrame, prompt.sourceSubset,
            prompt.targetFrame, prompt.targetSubset))
        if prompt.errorMessage ~= '' then tImGui.TextDisabled(prompt.errorMessage) end

        local mode = prompt.mode == 'rigid' and 2 or prompt.mode == 'unskinned' and 3 or 1
        mode = tImGui.RadioButton(L('mfe_import_compatible') .. '##mfeImportCompatible', mode, 1)
        mode = tImGui.RadioButton(L('mfe_import_rigid') .. '##mfeImportRigid', mode, 2)
        mode = tImGui.RadioButton(L('mfe_import_unskinned') .. '##mfeImportUnskinned', mode, 3)
        prompt.mode = mode == 2 and 'rigid' or mode == 3 and 'unskinned' or 'compatible'

        local boneLabels = {}
        for index, bone in ipairs(prompt.bones or {}) do
            boneLabels[index] = string.format('%d: %s', index, bone.name or '')
        end
        local validBone = #boneLabels > 0
        if prompt.mode == 'rigid' then
            if not validBone then
                tImGui.TextDisabled(L('mfe_import_rigid_requires_bones'))
            else
                prompt.targetBone = math.max(1, math.min(#boneLabels,
                    tonumber(prompt.targetBone) or 1))
                tImGui.PushItemWidth(220)
                local changedBone, targetBone = tImGui.Combo(
                    L('mesh_import_target_bone') .. '##mfeBinaryImportBone',
                    prompt.targetBone, boneLabels)
                tImGui.PopItemWidth()
                if changedBone then prompt.targetBone = targetBone end
            end
        end

        local canContinue = prompt.mode ~= 'rigid' or validBone
        tImGui.BeginDisabled(not canContinue)
        if tImGui.Button(L('mfe_import_resolution_retry') .. '##mfeImportResolutionRetry') then
            local before = Model.copy(State.project)
            prompt.instance.importMode = prompt.mode
            if prompt.mode == 'rigid' then prompt.instance.targetBone = prompt.targetBone
            else prompt.instance.targetBone = nil end
            History.commit(State.history, before)
            State.modified = true
            State.binaryImportPrompt = nil
            updateBinary()
        end
        tImGui.EndDisabled()
        tImGui.SameLine()
        if tImGui.Button(L('cancel') .. '##mfeImportResolutionCancel') then
            State.binaryImportPrompt = nil
            State.pendingBinaryOutputPath = nil
            setStatus(L('mfe_import_resolution_cancelled'))
        end
    end
    tImGui.End()
end

local function updateTransformGizmo()
    if not State.gizmoDirty then return end
    State.gizmoDirty = false
    State.markerDirty = true
    local gizmoBounds, gizmoTransform = gizmoBoundsAndTransform()
    if State.asset and gizmoBounds then
        FrameGizmo.rebuild(State.gizmoEntry, gizmoBounds, gizmoTransform,
            State.transformMode, State.openWorktree == 'transform')
    else
        FrameGizmo.destroy(State.gizmoEntry)
    end
end

local function showOperationsPanel()
    tUtil.setInitialWindowPositionLeft('mfe_operations', 0, 0, 360, 520)
    local opened = tImGui.Begin(L('mfe_operations'), false, 0)
    if opened then
        tImGui.Text(L('mfe_project'))
        tImGui.Separator()
        tImGui.TextDisabled(State.project.name)
        if State.projectPath ~= '' then tImGui.TextWrapped(State.projectPath) end
        if State.modified then
            tImGui.TextColored({r = 1, g = 0.85, b = 0.2, a = 1}, L('mfe_unsaved'))
        else
            tImGui.TextDisabled(L('mfe_saved'))
        end
        tImGui.NewLine()
        tImGui.BeginDisabled(hasPendingTransform())
        if tImGui.Button(L('mfe_add_mesh') .. '##mfeAddMesh') then addMesh() end
        tImGui.SameLine()
        tImGui.BeginDisabled(not State.asset)
        if tImGui.Button(L('mfe_add_subset') .. '##mfeAddSubset') then addSubset() end
        tImGui.EndDisabled()
        tImGui.EndDisabled()
        tImGui.BeginDisabled(not State.asset or hasPendingTransform() or State.binaryImportPrompt ~= nil)
        local binaryUpdatePending = hasPendingBinaryUpdate()
        if binaryUpdatePending then
            tImGui.PushStyleColor('ImGuiCol_Text', {r = 1, g = 1, b = 1, a = 1})
            tImGui.PushStyleColor('ImGuiCol_Button', {r = 0.85, g = 0.45, b = 0.05, a = 1})
            tImGui.PushStyleColor('ImGuiCol_ButtonHovered', {r = 1, g = 0.60, b = 0.10, a = 1})
        end
        if tImGui.Button(L('mfe_update_binary') .. '##mfeUpdateBinary') then updateBinary() end
        showTooltip(L('mfe_update_binary_hint'))
        if binaryUpdatePending then tImGui.PopStyleColor(3) end
        tImGui.EndDisabled()

        tImGui.Separator()
        tImGui.Text(L('mfe_source'))
        if State.project.sourcePath == '' then
            tImGui.TextDisabled(L('mfe_no_source'))
        else
            tImGui.TextWrapped(tUtil.getShortName(State.project.sourcePath))
        end

        tImGui.Separator()
        showSelectionContext()

        tImGui.Separator()
        BinaryImport.MeshInfo.show(State, openWorktree, L, dpCall)
        showTransformWorktree()
        showFrameWorktree()
        showCaptureWorktree()
        showBoundariesWorktree()
        showNormalWorktree()
        showUvWorktree()
        showTextureWorktree()
        showMaterialWorktree()
        showPrimitiveWorktree()

        tImGui.TextWrapped(State.status)
    end
    tImGui.End()
end

local function showCameraPanel()
    tUtil.setInitialWindowPositionRight('mfe_camera', 0, 0, 290, 320, 420)
    local opened = tImGui.Begin(L('mfe_camera'), false, tImGui.Flags('ImGuiWindowFlags_NoCollapse'))
    if opened then
        tImGui.PushItemWidth(190)
        local camera = State.project.viewport
        local changedAzimuth, azimuth = tImGui.DragFloat(L('mfe_azimuth') .. '##mfeAzimuth', camera.azimuth, 0.01, -math.pi, math.pi, '%.3f', 0)
        local changedElevation, elevation = tImGui.DragFloat(L('mfe_elevation') .. '##mfeElevation', camera.elevation, 0.01, -1.5, 1.5, '%.3f', 0)
        local changedDistance, distance = tImGui.InputFloat(L('mfe_distance') .. '##mfeDistance', camera.distance, 10, 100, '%.2f', 0)
        if changedAzimuth then camera.azimuth = azimuth end
        if changedElevation then camera.elevation = elevation end
        if changedDistance and distance > 0 then camera.distance = distance end
        if changedAzimuth or changedElevation or changedDistance then applyCamera() end
        if tUtil.drawOrbitGizmo(camera, {size = 110}) then applyCamera() end
        tImGui.Text(L('mfe_focus'))
        local fx, nfx = tImGui.DragFloat('X##mfeFocusX', camera.focusX, 1, 0, 0, '%.2f', 0)
        local fy, nfy = tImGui.DragFloat('Y##mfeFocusY', camera.focusY, 1, 0, 0, '%.2f', 0)
        local fz, nfz = tImGui.DragFloat('Z##mfeFocusZ', camera.focusZ, 1, 0, 0, '%.2f', 0)
        if fx then camera.focusX = nfx end
        if fy then camera.focusY = nfy end
        if fz then camera.focusZ = nfz end
        if fx or fy or fz then applyCamera() end
        if tImGui.Button(L('reset_camera') .. '##mfeResetCamera') then
            resetCameraView()
        end
        tImGui.TextDisabled(L('mfe_camera_hint'))
        tImGui.PopItemWidth()
    end
    tImGui.End()
end

local function showLightPanel()
    tUtil.setInitialWindowPositionRight('mfe_light', 0, 430, 290, 320, 420)
    local opened = tImGui.Begin(L('mfe_light'), false, tImGui.Flags('ImGuiWindowFlags_NoCollapse'))
    if opened then
        tImGui.PushItemWidth(190)
        local light = State.project.light
        local enabled = tImGui.Checkbox(L('light_enabled') .. '##mfeLightEnabled', light.enabled)
        if enabled ~= light.enabled then light.enabled = enabled; applyLighting() end
        local changedAmbient, ambient = tImGui.ColorEdit4(L('ambient') .. '##mfeAmbient', light.ambient,
            tImGui.Flags('ImGuiColorEditFlags_NoInputs'))
        if changedAmbient then light.ambient = copyColor(ambient); applyLighting() end
        local changedDirectional, directional = tImGui.ColorEdit4(L('directional_color') .. '##mfeDirectional',
            light.directional, tImGui.Flags('ImGuiColorEditFlags_NoInputs'))
        if changedDirectional then light.directional = copyColor(directional); applyLighting() end
        tImGui.Text(L('direction_label'))
        local dx, ndx = tImGui.DragFloat('X##mfeLightX', light.direction.x, 0.01, -1, 1, '%.2f', 0)
        local dy, ndy = tImGui.DragFloat('Y##mfeLightY', light.direction.y, 0.01, -1, 1, '%.2f', 0)
        local dz, ndz = tImGui.DragFloat('Z##mfeLightZ', light.direction.z, 0.01, -1, 1, '%.2f', 0)
        if dx then light.direction.x = ndx end
        if dy then light.direction.y = ndy end
        if dz then light.direction.z = ndz end
        if dx or dy or dz then
            light.orbit = tUtil.orbitFromDir(light.direction)
            applyLighting()
        end
        if tUtil.drawOrbitGizmo(light.orbit, {size = 110}) then
            light.direction = tUtil.dirFromOrbit(light.orbit)
            applyLighting()
        end
        if tImGui.Button(L('reset_light') .. '##mfeResetLight') then
            light.enabled = true
            light.ambient = {r = 0.18, g = 0.18, b = 0.22, a = 1}
            light.directional = {r = 1, g = 0.96, b = 0.9, a = 1}
            light.direction = {x = -0.88, y = -0.22, z = -0.43}
            light.orbit = tUtil.orbitFromDir(light.direction)
            applyLighting()
        end
        tImGui.PopItemWidth()
    end
    tImGui.End()
end

function onInitScene()
    camera3d = mbm.getCamera('3d')
    camera3d:setFar(9999999)
    State = {
        project = Model.new(),
        debug = false,
        materialDraft = nil,
        binaryMaterial = nil,
        history = History.new(),
        projectPath = '',
        modified = false,
        calculateRenderBoundsOnSave = false,
        status = L('mfe_welcome'),
        showOrigin = true,
        primitive = {
            kind = 1, target = 2, width = 100, height = 100, depth = 100,
            radius = 50, segments = 24, rings = 16, sides = 4,
            majorRadius = 75, minorRadius = 20, majorSegments = 32, minorRings = 16,
            topRadius = 25, outerRadius = 50, innerRadius = 25,
            capsuleRadius = 30, capsuleHeight = 120,
            planeShape = 'rectangle', planeRadius = 50, planeSegments = 32,
            planeSegmentsX = 1, planeSegmentsY = 1,
            planePoints = nil, editPoints = false,
            planeExtrusion = false, planeExtrusionEnd = {x = 0, y = 0, z = 100},
            planeExtrusionScale = 1,
            planeRevolution = false, planeRevolutionStart = {x = -50, y = 60},
            planeRevolutionEnd = {x = 50, y = 60}, planeRevolutionAngle = 360,
            planeRevolutionSegments = 32,
            angleStart = 0, angleEnd = 90, bevel = false, bevelWidth = 1,
            bevelRounded = false, bevelSegments = 4, bevelInward = false,
            bevelFront = true, bevelBack = true, bevelCorners = true,
            revolutionAxis = 'y', revolutionAngleStart = 0, revolutionAngleEnd = 360,
            revolutionSegments = 32, revolutionCapStart = true, revolutionCapEnd = true,
            revolutionProfile = {
                {radius = 25, y = -50}, {radius = 50, y = 0}, {radius = 25, y = 50},
            },
            extrusionAxis = 'z', extrusionDepth = 100, extrusionCap = true,
            extrusionProfile = {
                {x = -50, y = -50}, {x = 50, y = -50},
                {x = 50, y = 50}, {x = -50, y = 50},
            },
            preview = false,
        },
        treeOpenAlways = tImGui.Flags('ImGuiCond_Always'),
        transform = Operations.newTransform(),
        invertDraft = {invertX = false, invertY = false, invertZ = false},
        transformMode = 'position',
        centerSelectionMode = 'xyz',
        scaleDraft = {
            keepRatio = 1,
            targetWidth = 0,
            targetHeight = 0,
            targetDepth = 0,
            selectionKey = nil,
        },
        normalPages = {},
        normalPageCache = {},
        normalGeometryCache = {},
        normalCacheVersion = 0,
        normalViz = {objects = {}, dirty = true},
        uvDraft = UVOps.new(),
        uvDraftKey = nil,
        uvPreviewOnly = false,
        uvPreviewDirty = false,
        binaryImportPrompt = nil,
        pendingBinaryOutputPath = nil,
        textureDraft = {role = 'primary', filename = ''},
        textureDraftTargetKey = nil,
        textureTarget = {stage = 0, frame = 0, subset = 0},
        sourceInfo = nil,
        meshInfoCache = nil,
        sourceHasNormals = false,
        externalSourceHasNormals = {},
        externalPreviewPaths = {},
        primitiveAssets = {},
        primitivePreviewTextureName = nil,
        primitiveInstanceBounds = {},
        primitivePreviewPaths = {},
        invertedPreviewPaths = {},
        primitiveDraftPreview = nil,
        primitiveDraftPath = nil,
        primitiveDraftActive = false,
        primitivePointHandles = {},
        primitiveGizmoEntries = {},
        openWorktree = 'meshinfo',
        gizmoEntry = {},
        gizmoDirty = false,
        drag = nil,
        mouseX = 0,
        mouseY = 0,
        frameBoundsCache = {},
        hoveredSubset = nil,
        hoveredFrame = false,
        selectedMarker = nil,
        hoverMarker = nil,
        markerDirty = true,
        selectedMarkerRemaining = 0,
        tableHoverFrame = nil,
        tableHoverSubset = nil,
        tableHoverRemaining = 0,
        frameMergeSelection = {},
        previewInstances = {},
        previewInstanceList = {},
        boundaryVisual = {line = nil, dirty = true, count = 0},
        capture = {
            mode = 'capture',
            active = false,
            sliceToolMode = 'position',
            sliceAnalysis = nil,
            sliceUvPreview = false,
            sliceUvDraft = UVOps.new(),
            analysis = nil,
            autoMode = 'edges',
            tolerance = 0,
            tolerancePreset = 1,
            minFaces = 1,
            meshScale = nil,
            volumeTargetKey = nil,
            topologyAsset = nil,
            topologySupported = nil,
            topologyError = nil,
            volume = {type = 'cube', x = 0, y = 0, z = 0, width = 100, height = 100, depth = 100,
                rx = 0, ry = 0, rz = 0},
        },
        captureVisual = {shape = nil, line = nil, planeLines = {}, key = nil, gizmoEntry = {},
            sliceGizmoEntry = {}, sliceUvPreview = nil, sliceUvHidden = {}},
        captureWire = {},
    }
    -- Register the realtime UV shader before the first viewport interaction.
    -- Loading it lazily at checkbox time can race the first mesh shader load
    -- on some backends, leaving the object invisible until the next uniform
    -- edit.
    if not UVPreview.ensure(dpCall) then
        print('[mesh_frame_editor] failed to register realtime UV preview shader')
    end
    createAxisLines()
    createSelectionMarkers()
    applyCamera()
    applyLighting()
    applyBackground()
    tUtil.bRightSide = false
    tUtil.bCenterTop = true
    tUtil.sMessageOverlay = L('mfe_welcome')
    tUtil.tTimerOverlay:start()
end

function onLoop(delta)
    showMainMenu()
    showOperationsPanel()
    BinaryImport.showResolutionWindow()
    showCameraPanel()
    showLightPanel()
    updateTransformGizmo()
    applyUvPreviewRuntime()
    updateSelectedMarkerLifetime(delta)
    updateSelectionMarkers()
    tUtil.showOverlayMessage()
end

function onEndScene()
    destroyPreview()
    BinaryImport.CaptureVisual.destroy()
    tUtil.bCenterTop = false
end

function onTouchDown(key, x, y)
    State.mouseX, State.mouseY = x, y
    if tImGui.IsAnyWindowHovered() then return end
    if key ~= 0 and key ~= 1 then return end
    if key == 0 and State.openWorktree == 'capture' and State.capture.active and
            State.capture.mode == 'slice' then
        local visual = State.captureVisual
        local mode = State.capture.sliceToolMode == 'rotation' and 'rotation' or 'position'
        local axis = FrameGizmo.hitTest(visual.sliceGizmoEntry, mode, x, y)
        local volume = State.capture.volume
        if axis and FrameGizmo.beginDrag(visual.sliceGizmoEntry, mode, axis, x, y, {
                dx = volume.x, dy = volume.y, dz = volume.z,
                sx = 1, sy = 1, sz = 1, rx = volume.rx or 0, ry = volume.ry or 0, rz = volume.rz or 0}) then
            State.drag = {
                kind = 'capture_slice_gizmo', button = key,
                initialVolume = Model.copy(volume),
                gizmoDrag = visual.sliceGizmoEntry.tXformSubsetDrag,
            }
            return
        end
    end
    if key == 0 and State.openWorktree == 'capture' and State.capture.active then
        local axis = PrimitiveGizmo.hitTest(State.captureVisual.gizmoEntry, x, y)
        local volume = State.capture.volume
        if axis and PrimitiveGizmo.beginDrag(State.captureVisual.gizmoEntry, axis, x, y, {
                dx = volume.x, dy = volume.y, dz = volume.z,
                sx = 1, sy = 1, sz = 1, rx = 0, ry = 0, rz = 0}) then
            State.drag = {
                kind = 'capture_volume', button = key,
                initialVolume = Model.copy(volume),
                gizmoDrag = State.captureVisual.gizmoEntry.tXformSubsetDrag,
            }
            return
        end
    end
    if key == 0 and State.openWorktree == 'primitive' then
        local endpointKey, endpointAxis = pickPrimitiveEndpoint(x, y)
        local endpoint = endpointKey and primitiveEndpointPoint(endpointKey) or nil
        local endpointEntry = endpointKey and State.primitiveGizmoEntries[endpointKey] or nil
        if endpoint and endpointEntry and PrimitiveGizmo.beginDrag(endpointEntry, endpointAxis, x, y, {
                dx = endpoint.x, dy = endpoint.y, dz = endpoint.z,
                sx = 1, sy = 1, sz = 1, rx = 0, ry = 0, rz = 0}) then
            State.drag = {
                kind = 'primitive_endpoint', button = key, endpoint = endpointKey,
                initialEndpoint = {x = endpoint.x, y = endpoint.y, z = endpoint.z or 0},
                gizmoDrag = endpointEntry.tXformSubsetDrag,
            }
            return
        end
        local pointIndex = pickPrimitivePoint(x, y)
        if pointIndex then
            local definition = PrimitiveOps.definition(State.primitive.kind, State.primitive)
            State.primitive.planePoints = Model.copy(definition.points)
            State.drag = {
                kind = 'primitive_point', button = key, pointIndex = pointIndex,
                initialPoints = Model.copy(State.primitive.planePoints),
            }
            return
        end
    end
    if key == 0 and State.asset and State.openWorktree == 'transform' then
        local axis = FrameGizmo.hitTest(State.gizmoEntry, State.transformMode, x, y)
        if axis and FrameGizmo.beginDrag(State.gizmoEntry, State.transformMode, axis, x, y, State.transform) then
            State.drag = {
                kind = 'transform_gizmo',
                button = key,
                initialTransform = Operations.copyTransform(State.transform),
            }
            return
        end
    end
    updateHoveredSubset(x, y)
    if hasPendingTransform() then
        State.drag = {
            kind = 'camera', button = key, x = x, y = y, moved = false,
            pickSubset = nil,
        }
        return
    end
    State.drag = {
        kind = 'camera', button = key, x = x, y = y, moved = false,
        pickSubset = key == 0 and subsetSelectionActive() and State.hoveredSubset or nil,
    }
end

function onTouchMove(key, x, y)
    State.mouseX, State.mouseY = x, y
    if State.drag and State.drag.kind == 'capture_slice_gizmo' then
        local volume = State.capture.volume
        local mode = State.capture.sliceToolMode == 'rotation' and 'rotation' or 'position'
        local firstValue, secondValue, thirdValue = FrameGizmo.updateDrag(State.captureVisual.sliceGizmoEntry,
            mode, State.drag.gizmoDrag, x, y, 0)
        if firstValue then
            local initial = State.drag.initialVolume
            if mode == 'position' then
                volume.x = initial.x + firstValue
                volume.y = initial.y + secondValue
                volume.z = initial.z + thirdValue
            else
                local field = firstValue == 'x' and 'rx' or firstValue == 'y' and 'ry' or 'rz'
                local rotationDelta = firstValue == 'y' and -secondValue or secondValue
                volume.rx, volume.ry, volume.rz = initial.rx or 0, initial.ry or 0, initial.rz or 0
                volume[field] = (initial[field] or 0) + rotationDelta
            end
            State.capture.sliceAnalysis = nil
            BinaryImport.CaptureVisual.rebuild(volume, true)
        end
        return
    end
    if State.drag and State.drag.kind == 'capture_volume' then
        local volume = State.capture.volume
        local dx, dy, dz = PrimitiveGizmo.updateDrag(State.drag.gizmoDrag, x, y, 0)
        if dx then
            local initial = State.drag.initialVolume
            volume.x = initial.x + dx
            volume.y = initial.y + dy
            volume.z = initial.z + dz
            State.capture.analysis = nil
            BinaryImport.CaptureVisual.rebuild(volume)
        end
        return
    end
    if State.drag and State.drag.kind == 'primitive_endpoint' then
        local dx, dy, dz = PrimitiveGizmo.updateDrag(State.drag.gizmoDrag, x, y, 0)
        local endpoint = primitiveEndpointPoint(State.drag.endpoint)
        if dx and endpoint then
            endpoint.x = State.drag.initialEndpoint.x + dx
            endpoint.y = State.drag.initialEndpoint.y + dy
            if State.drag.endpoint == 'extrusion' then
                endpoint.z = State.drag.initialEndpoint.z + dz
            end
            rebuildPrimitiveDraftPreview()
        end
        return
    end
    if State.drag and State.drag.kind == 'primitive_point' then
        local pointX, pointY = primitivePlanePointAt(x, y)
        local point = State.primitive.planePoints and State.primitive.planePoints[State.drag.pointIndex]
        if pointX and point then
            point.x, point.y = pointX, pointY
            rebuildPrimitiveDraftPreview()
        end
        return
    end
    if not State.drag or State.drag.kind ~= 'transform_gizmo' then
        updateHoveredSubset(x, y)
    end
    if not State.drag or tImGui.IsAnyWindowHovered() then return end
    if State.drag.kind == 'transform_gizmo' then
        local firstValue, secondValue, thirdValue = FrameGizmo.updateDrag(State.gizmoEntry,
            State.transformMode, State.gizmoEntry.tXformSubsetDrag, x, y, 0)
        if firstValue then
            local initial = State.drag.initialTransform
            if State.transformMode == 'position' then
                State.transform.dx = initial.dx + firstValue
                State.transform.dy = initial.dy + secondValue
                State.transform.dz = initial.dz + thirdValue
                FrameGizmo.setDragOffset(State.gizmoEntry, State.transformMode,
                    firstValue, secondValue, thirdValue)
            elseif State.transformMode == 'rotation' then
                local field = firstValue == 'x' and 'rx' or firstValue == 'y' and 'ry' or 'rz'
                local rotationDelta = firstValue == 'y' and -secondValue or secondValue
                State.transform.rx = initial.rx
                State.transform.ry = initial.ry
                State.transform.rz = initial.rz
                State.transform[field] = initial[field] + rotationDelta
            elseif State.transformMode == 'scale' then
                local field = firstValue == 'x' and 'sx' or firstValue == 'y' and 'sy' or 'sz'
                State.transform.sx = initial.sx
                State.transform.sy = initial.sy
                State.transform.sz = initial.sz
                State.transform[field] = math.max(0.001, initial[field] + secondValue)
            end
            applyDraftToPreview()
            State.gizmoDirty = true
        end
        return
    end
    local camera = State.project.viewport
    local dx, dy = x - State.drag.x, y - State.drag.y
    if dx * dx + dy * dy > 16 then State.drag.moved = true end
    if State.drag.button == 0 then
        camera.azimuth = camera.azimuth + dx * 0.005
        camera.elevation = math.max(-1.5, math.min(1.5, camera.elevation + dy * 0.005))
    else
        local cosElevation = math.cos(camera.elevation)
        local cameraX = camera.focusX + camera.distance * cosElevation * math.sin(camera.azimuth)
        local cameraZ = camera.focusZ + camera.distance * cosElevation * math.cos(camera.azimuth)
        local viewX, viewZ = camera.focusX - cameraX, camera.focusZ - cameraZ
        local rightX, rightZ = viewZ, -viewX
        local rightLength = math.sqrt(rightX * rightX + rightZ * rightZ)
        if rightLength > 0.0001 then rightX, rightZ = rightX / rightLength, rightZ / rightLength end
        local scale = camera.distance * 0.002
        local previousX = -dx
        camera.focusX = camera.focusX + rightX * previousX * scale
        camera.focusY = camera.focusY + dy * scale
        camera.focusZ = camera.focusZ + rightZ * previousX * scale
    end
    State.drag.x, State.drag.y = x, y
    applyCamera()
end

function onTouchUp(key, x, y)
    State.mouseX, State.mouseY = x, y
    if State.drag and State.drag.kind == 'capture_slice_gizmo' then
        State.drag = nil
        return
    end
    if State.drag and State.drag.kind == 'capture_volume' then
        State.drag = nil
        return
    end
    if State.drag and State.drag.kind == 'primitive_endpoint' then
        State.drag = nil
        return
    end
    if State.drag and State.drag.kind == 'primitive_point' then
        State.drag = nil
        return
    end
    if State.drag and State.drag.kind == 'transform_gizmo' then
        State.drag = nil
        State.gizmoDirty = true
        return
    end
    if State.drag and State.drag.kind == 'camera' and key == 0 and
            not State.drag.moved and State.drag.pickSubset then
        showSelectedMarker()
        if State.project.selectedSubset ~= State.drag.pickSubset then
            State.project.selectedSubset = State.drag.pickSubset
            selectionChanged()
        end
    elseif State.drag and State.drag.kind == 'camera' and key == 0 and
            not State.drag.moved and (State.hoveredSubset or State.hoveredFrame) then
        showSelectedMarker()
    end
    State.drag = nil
end

function onTouchZoom(zoom)
    if tImGui.IsAnyWindowHovered() then return end
    local camera = State.project.viewport
    local oldDistance = camera.distance
    local newDistance = math.max(1, oldDistance * (1 - zoom * 0.15))
    local deltaDistance = oldDistance - newDistance
    local caz, saz = math.cos(camera.azimuth), math.sin(camera.azimuth)
    local cel, sel = math.cos(camera.elevation), math.sin(camera.elevation)
    local dirX, dirY, dirZ = cel * saz, sel, cel * caz
    local cursorX, cursorY = State.mouseX or 0, State.mouseY or 0
    local x1, y1, z1 = mbm.to3d(cursorX, cursorY, 100)
    local x2, y2, z2 = mbm.to3d(cursorX, cursorY, 1000)
    local rayX, rayY, rayZ = x2 - x1, y2 - y1, z2 - z1
    local rayLength = math.sqrt(rayX * rayX + rayY * rayY + rayZ * rayZ)
    if rayLength > 1e-6 then
        rayX, rayY, rayZ = rayX / rayLength, rayY / rayLength, rayZ / rayLength
        camera.focusX = camera.focusX + deltaDistance * (dirX + rayX)
        camera.focusY = camera.focusY + deltaDistance * (dirY + rayY)
        camera.focusZ = camera.focusZ + deltaDistance * (dirZ + rayZ)
    end
    camera.distance = newDistance
    applyCamera()
end

function onKeyDown(key)
    if key == mbm.getKeyCode('ESC') and State.drag and State.drag.kind == 'capture_slice_gizmo' then
        State.capture.volume = State.drag.initialVolume
        State.capture.sliceAnalysis = nil
        State.drag = nil
        BinaryImport.CaptureVisual.rebuild(State.capture.volume, true)
        return
    end
    if key == mbm.getKeyCode('ESC') and State.drag and State.drag.kind == 'primitive_endpoint' then
        local endpoint = primitiveEndpointPoint(State.drag.endpoint)
        if endpoint then
            endpoint.x = State.drag.initialEndpoint.x
            endpoint.y = State.drag.initialEndpoint.y
            if State.drag.endpoint == 'extrusion' then endpoint.z = State.drag.initialEndpoint.z end
        end
        State.drag = nil
        rebuildPrimitiveDraftPreview()
        return
    end
    if key == mbm.getKeyCode('ESC') and State.drag and State.drag.kind == 'primitive_point' then
        State.primitive.planePoints = State.drag.initialPoints
        State.drag = nil
        rebuildPrimitiveDraftPreview()
        return
    end
    if key == mbm.getKeyCode('ESC') and State.drag and State.drag.kind == 'transform_gizmo' then
        State.transform = State.drag.initialTransform
        State.drag = nil
        applyDraftToPreview()
        State.gizmoDirty = true
        return
    end
    if key == mbm.getKeyCode('control') then State.control = true; return end
    if not State.control then return end
    if key == mbm.getKeyCode('N') then newProject()
    elseif key == mbm.getKeyCode('S') then
        local path = State.projectPath
        if path == '' then path = mbm.saveFile(BinaryImport.suggestProjectName(), 'mfmesh') end
        if path then saveProject(path) end
    elseif key == mbm.getKeyCode('Z') then
        local project = History.undo(State.history, State.project)
        if project then
            restoreProject(project)
            setStatus(L('mfe_undo_done'))
        end
    elseif key == mbm.getKeyCode('Y') then
        local project = History.redo(State.history, State.project)
        if project then
            restoreProject(project)
            setStatus(L('mfe_redo_done'))
        end
    end
end

function onKeyUp(key)
    if key == mbm.getKeyCode('control') then State.control = false end
end
