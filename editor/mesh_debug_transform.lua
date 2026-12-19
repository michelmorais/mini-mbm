--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2025      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

]]--

local M = {}

local function wholeMesh(xf)
    return (xf.frame or 0) == 0 and (xf.subset or 0) == 0
end

-- A whole-asset resize changes the units of pivots and animated translations too.
-- Rotations and key scale factors are dimensionless. Keep the geometry-only API's
-- partial-edit behavior; this runs once per explicit transform, never while idle.
local function scaleArticulatedData(meshD, sx, sy, sz, dx, dy, dz)
    dx, dy, dz = dx or 0, dy or 0, dz or 0
    local roots = {}
    for part = 1, meshD:getTotalArticulatedParts() do
        local id, _, _, name, px, py, pz, qx, qy, qz, qw, parent = meshD:getArticulatedPart(part)
        local root = tonumber(parent) == 0
        roots[tostring(id)] = root
        meshD:updateArticulatedPart(part, name, px*sx + (root and dx or 0),
            py*sy + (root and dy or 0), pz*sz + (root and dz or 0), qx, qy, qz, qw, parent)
    end
    for clip = 1, meshD:getTotalArticulatedAnimations() do
        for track = 1, meshD:getTotalArticulatedTracks(clip) do
            local partId, _, count = meshD:getArticulatedTrack(clip, track)
            local root = roots[tostring(partId)] == true
            for key = 1, count do
                local time, px, py, pz, qx, qy, qz, qw, kx, ky, kz =
                    meshD:getArticulatedKey(clip, track, key)
                -- Updating at the same time preserves easing, Bezier and authored Euler data.
                meshD:updateArticulatedKey(clip, track, key, time,
                    px*sx + (root and dx or 0), py*sy + (root and dy or 0),
                    pz*sz + (root and dz or 0), qx, qy, qz, qw, kx, ky, kz)
            end
        end
    end
end

local function copyTable(value)
    if type(value) ~= 'table' then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = copyTable(item) end
    return copy
end

local function scaleVector(value, sx, sy, sz)
    if type(value) ~= 'table' then return end
    if type(value.x) == 'number' then value.x = value.x * sx end
    if type(value.y) == 'number' then value.y = value.y * sy end
    if type(value.z) == 'number' then value.z = value.z * sz end
end

local function transformVector(value, sx, sy, sz, dx, dy, dz)
    if type(value) ~= 'table' then return end
    if type(value.x) == 'number' then value.x = value.x * sx + dx end
    if type(value.y) == 'number' then value.y = value.y * sy + dy end
    if type(value.z) == 'number' then value.z = value.z * sz + dz end
end

local function transformPointList(points, sx, sy, sz, dx, dy, dz, translate)
    if type(points) ~= 'table' then return end
    for _, point in ipairs(points) do
        if translate then transformVector(point, sx, sy, sz, dx, dy, dz)
        else scaleVector(point, sx, sy, sz) end
    end
end

local function transformPhysicsColliders(shapes, sx, sy, sz, dx, dy, dz)
    local result = copyTable(shapes or {})
    dx, dy, dz = dx or 0, dy or 0, dz or 0
    local uniformScale = math.abs(math.abs(sx) - math.abs(sy)) <= 0.000001 and
        math.abs(math.abs(sx) - math.abs(sz)) <= 0.000001
    local radialScale = uniformScale and math.abs(sx) or
        math.max(math.abs(sx), math.abs(sy), math.abs(sz))

    for _, shape in ipairs(result) do
        local hasCenter = type(shape.center) == 'table'
        if hasCenter then transformVector(shape.center, sx, sy, sz, dx, dy, dz) end

        scaleVector(shape.half, math.abs(sx), math.abs(sy), math.abs(sz))
        scaleVector(shape.dimensions, math.abs(sx), math.abs(sy), math.abs(sz))
        for _, field in ipairs({'ray', 'radius', 'length'}) do
            if type(shape[field]) == 'number' then shape[field] = shape[field] * radialScale end
        end
        if type(shape.width) == 'number' then shape.width = shape.width * math.abs(sx) end
        if type(shape.height) == 'number' then shape.height = shape.height * math.abs(sy) end
        if type(shape.depth) == 'number' then shape.depth = shape.depth * math.abs(sz) end

        if type(shape.position) == 'table' then
            transformVector(shape.position, sx, sy, sz, dx, dy, dz)
        elseif not hasCenter and (shape.type == 'triangle' or shape.type == 'rectangle') then
            transformVector(shape, sx, sy, sz, dx, dy, dz)
        end

        transformPointList(shape.points, sx, sy, sz, dx, dy, dz, not hasCenter)
        for _, field in ipairs({'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'}) do
            transformVector(shape[field], sx, sy, sz, dx, dy, dz)
        end
        if type(shape.dimensions) == 'table' then
            transformPointList(shape.dimensions.points, sx, sy, sz, dx, dy, dz, false)
        end
    end
    return result
end

local function scalePhysicsRig(meshD, sx, sy, sz)
    if type(meshD.getPhysicsRig) ~= 'function' or type(meshD.setPhysicsRig) ~= 'function' then return end
    local rig = meshD:getPhysicsRig()
    if type(rig) ~= 'table' or type(rig.colliders) ~= 'table' then return end

    local uniformScale = math.abs(math.abs(sx) - math.abs(sy)) <= 0.000001 and
        math.abs(math.abs(sx) - math.abs(sz)) <= 0.000001
    local radialScale = uniformScale and math.abs(sx) or
        math.max(math.abs(sx), math.abs(sy), math.abs(sz))
    for _, collider in ipairs(rig.colliders) do
        scaleVector(collider.dimensions, math.abs(sx), math.abs(sy), math.abs(sz))
        scaleVector(collider.offset, sx, sy, sz)
        transformPointList(collider.points, sx, sy, sz, 0, 0, 0, false)
        if type(collider.dimensions) == 'table' then
            transformPointList(collider.dimensions.points, sx, sy, sz, 0, 0, 0, false)
            if type(collider.dimensions.radius) == 'number' then
                collider.dimensions.radius = collider.dimensions.radius * radialScale
            end
            if type(collider.dimensions.length) == 'number' then
                collider.dimensions.length = collider.dimensions.length * radialScale
            end
        end
        if type(collider.radius) == 'number' then collider.radius = collider.radius * radialScale end
        if type(collider.length) == 'number' then collider.length = collider.length * radialScale end
        for _, targetName in ipairs({'target', 'targetEnd'}) do
            local target = collider[targetName]
            if type(target) == 'table' then
                scaleVector(target.tailOffset, sx, sy, sz)
            end
        end
    end
    meshD:setPhysicsRig(rig)
end

local ROOT_BONE_ID = '0000000000000000'

local function translateCanonicalRoots(meshD, dx, dy, dz)
    if dx == 0 and dy == 0 and dz == 0 then return end
    local report = meshD:getSkeletonBindReport(false)
    if type(report) ~= 'table' or type(report.bones) ~= 'table' then return end

    local roots = {}
    for index, bone in ipairs(report.bones) do
        if bone.parentBoneId == ROOT_BONE_ID then
            roots[bone.boneId] = true
            local position = bone.localTranslation or {}
            local rotation = bone.localRotation or {}
            local scale = bone.localScale or {}
            meshD:setSkeletalBoneBind(index,
                (position.x or 0) + dx, (position.y or 0) + dy, (position.z or 0) + dz,
                rotation.x or 0, rotation.y or 0, rotation.z or 0, rotation.w or 1,
                scale.x or 1, scale.y or 1, scale.z or 1, bone.radius or 0, bone.length or 0)
        end
    end

    local clips = meshD:getSkeletalAnimationReport()
    for clipIndex, clip in ipairs(clips or {}) do
        for trackIndex, track in ipairs(clip.tracks or {}) do
            if roots[track.boneId] and ((tonumber(track.channelMask) or 0) & 1) ~= 0 then
                for keyIndex, key in ipairs(track.keys or {}) do
                    local position = key.translation or {}
                    local rotation = key.rotation or {}
                    local scale = key.scale or {}
                    local bezier = key.bezier or {}
                    meshD:updateSkeletalKey(clipIndex, trackIndex, keyIndex, key.time or 0,
                        (position.x or 0) + dx, (position.y or 0) + dy, (position.z or 0) + dz,
                        rotation.x or 0, rotation.y or 0, rotation.z or 0, rotation.w or 1,
                        scale.x or 1, scale.y or 1, scale.z or 1, key.easing or 0,
                        bezier.x1 or 0, bezier.y1 or 0, bezier.x2 or 1, bezier.y2 or 1)
                end
            end
        end
    end
end

local function translatePhysicsColliders(meshD, dx, dy, dz)
    if dx == 0 and dy == 0 and dz == 0 then return end
    if type(meshD.getPhysicsColliders) ~= 'function' or type(meshD.setPhysicsColliders) ~= 'function' then return end
    local shapes = meshD:getPhysicsColliders()
    if type(shapes) ~= 'table' or #shapes == 0 then return end
    meshD:setPhysicsColliders(transformPhysicsColliders(shapes, 1, 1, 1, dx, dy, dz))
end

M.transformPhysicsColliders = transformPhysicsColliders

local ratioAxes = {'', 'X', 'Y', 'Z'}
local ratioFields = {'', 'targetWidth', 'targetHeight', 'targetDepth'}
local ratioSizes = {'', 'width', 'height', 'depth'}

-- MESH_MBM_DEBUG:rotateFrame rotates around the asset origin. Transform-panel rotations need
-- the center of the selected geometry instead, so calculate the same AABB center used by the
-- editor's bounds/hover marker, temporarily offset the target vertices to the origin, rotate,
-- then restore the offset. A frame=0 operation is intentionally handled one frame at a time so
-- animated frames keep their own subset center.
local function getRotationPivot(meshD, frame, subset)
    local totalSubsets = meshD:getTotalSubset(frame)
    local firstSubset = subset > 0 and subset or 1
    local lastSubset = subset > 0 and subset or totalSubsets
    if firstSubset > totalSubsets then return nil end

    local minX, minY, minZ = nil, nil, nil
    local maxX, maxY, maxZ = nil, nil, nil
    for currentSubset = firstSubset, lastSubset do
        local totalVertices = meshD:getTotalVertex(frame, currentSubset)
        for vertexIndex = 1, totalVertices do
            local vertex = meshD:getVertex(frame, currentSubset, vertexIndex)
            if vertex then
                minX = (not minX or vertex.x < minX) and vertex.x or minX
                maxX = (not maxX or vertex.x > maxX) and vertex.x or maxX
                minY = (not minY or vertex.y < minY) and vertex.y or minY
                maxY = (not maxY or vertex.y > maxY) and vertex.y or maxY
                minZ = (not minZ or vertex.z < minZ) and vertex.z or minZ
                maxZ = (not maxZ or vertex.z > maxZ) and vertex.z or maxZ
            end
        end
    end
    if not minX then return nil end
    return {x = (minX + maxX) * 0.5, y = (minY + maxY) * 0.5, z = (minZ + maxZ) * 0.5}
end

local function rotateFrameAroundPivot(meshD, frame, subset, xf)
    local pivot = getRotationPivot(meshD, frame, subset)
    if not pivot then return end
    meshD:translateFrame(frame, -pivot.x, -pivot.y, -pivot.z, subset)
    meshD:rotateFrame(frame, xf.rx, xf.ry, xf.rz, subset)
    meshD:translateFrame(frame, pivot.x, pivot.y, pivot.z, subset)
end

local function rotateAroundSelectedCenter(meshD, frame, subset, xf)
    if frame > 0 then
        rotateFrameAroundPivot(meshD, frame, subset, xf)
        return
    end
    for currentFrame = 1, meshD:getTotalFrame() do
        rotateFrameAroundPivot(meshD, currentFrame, subset, xf)
    end
end

function M.ratioAxis(xf)
    return ratioAxes[xf.keepRatio or 1]
end

function M.syncRatio(xf, bounds)
    local mode = xf.keepRatio or 1
    if mode == 1 or not bounds then return end
    local size = bounds[ratioSizes[mode]]
    if size <= 1e-7 then return end
    local factor = xf[ratioFields[mode]] / size
    for i = 2, 4 do
        if i ~= mode then xf[ratioFields[i]] = bounds[ratioSizes[i]] * factor end
    end
end

function M.drawRatio(imgui, lang, xf, id, bounds, itemWidth)
    imgui.SetNextItemWidth(itemWidth or 140)
    local changed, mode = imgui.Combo(lang.L('transform_keep_ratio') .. '##' .. id,
        xf.keepRatio or 1, {lang.L('none'), lang.L('width'), lang.L('height'), lang.L('depth')}, -1)
    if changed then xf.keepRatio = mode end
    -- Bounds are cached by the caller. No vertex scan or mesh mutation in the idle loop.
    if changed or xf.ratioBounds ~= bounds then
        xf.ratioBounds = bounds
        M.syncRatio(xf, bounds)
    end
end

function M.drawInvert(imgui, lang, xf, id)
    imgui.Separator()
    xf.invertX = imgui.Checkbox(lang.L('transform_invert_x') .. '##' .. id .. '-X', xf.invertX == true)
    imgui.SameLine()
    xf.invertY = imgui.Checkbox(lang.L('transform_invert_y') .. '##' .. id .. '-Y', xf.invertY == true)
    imgui.SameLine()
    xf.invertZ = imgui.Checkbox(lang.L('transform_invert_z') .. '##' .. id .. '-Z', xf.invertZ == true)
    imgui.BeginDisabled(not (xf.invertX or xf.invertY or xf.invertZ))
    local apply = imgui.Button(lang.L('transform_apply_invert') .. '##' .. id)
    imgui.EndDisabled()
    return apply
end

-- Reflection changes handedness for one or three axes. Keep the original draw/cull
-- mode and repair only the selected triangles; changing global front-face state would
-- invert every untouched subset too. All work here runs only on Apply.
local function collectInvertTargets(meshD, xf)
    local sx, sy, sz = xf.invertX and -1 or 1, xf.invertY and -1 or 1, xf.invertZ and -1 or 1
    local reverse = sx * sy * sz < 0
    local mode = meshD:getModeDraw()
    if reverse and (mode == 'TRIANGLE_STRIP' or mode == 'TRIANGLE_FAN') then
        error('transform_invert_requires_triangles', 0)
    end
    local frame, subset = xf.frame or 0, xf.subset or 0
    local firstFrame, lastFrame = frame, frame
    local targets = {}
    -- Validate/read topology before mutation. A vertex swap on non-indexed skeletal
    -- geometry would detach the vertex from its skin influences, which Lua cannot swap.
    local report = meshD:getSkeletonBindReport(false)
    local skeletal = report and report.canonical and (report.boneCount or 0) > 0
    if skeletal and wholeMesh(xf) then error('bones_uniform_positive_scale_required', 0) end
    if frame == 0 then firstFrame, lastFrame = 1, meshD:getTotalFrame() end
    for f = firstFrame, lastFrame do
        local firstSubset, lastSubset = subset, subset
        if subset == 0 then firstSubset, lastSubset = 1, meshD:getTotalSubset(f) end
        for sub = firstSubset, lastSubset do
            local count = meshD:getTotalVertex(f, sub)
            local indices = reverse and mode == 'TRIANGLES' and meshD:getIndex(f, sub) or nil
            if reverse and mode == 'TRIANGLES' and not indices and skeletal then
                error('transform_invert_skin_order', 0)
            end
            targets[#targets+1] = {frame=f, subset=sub, count=count, indices=indices}
        end
    end
    return targets
end

-- Mesh Frame previews keep the reflection as a negative render scale. For an odd
-- number of reflected axes, the preview asset still needs its triangle order
-- repaired or back-face culling sees every selected triangle from behind. This
-- helper deliberately changes only winding; coordinates and normals remain under
-- the render object's signed scale, while the final MSH bake uses invertGeometry.
local function applyWindingTargets(meshD, targets)
    local mode = meshD:getModeDraw()
    for _, target in ipairs(targets) do
        local count = target.count
        if target.indices then
            local indices = target.indices
            for i = 1, #indices - 2, 3 do
                indices[i + 1], indices[i + 2] = indices[i + 2], indices[i + 1]
            end
            if #indices > 0 then meshD:addIndex(target.frame, target.subset, indices) end
        elseif mode == 'TRIANGLES' then
            for i = 1, count - 2, 3 do
                local b = meshD:getVertex(target.frame, target.subset, i + 1)
                local c = meshD:getVertex(target.frame, target.subset, i + 2)
                meshD:setVertex(target.frame, target.subset, i + 1, c)
                meshD:setVertex(target.frame, target.subset, i + 2, b)
            end
        end
    end
end

local function applyInvertTargets(meshD, xf, targets)
    local sx, sy, sz = xf.invertX and -1 or 1, xf.invertY and -1 or 1, xf.invertZ and -1 or 1
    for _, target in ipairs(targets) do
        local f, sub, count = target.frame, target.subset, target.count
        -- Preserve UVs and authored smooth/hard normals rather than recomputing them.
        for v = 1, count do
            local vertex = meshD:getVertex(f, sub, v)
            vertex.x, vertex.y, vertex.z = vertex.x*sx, vertex.y*sy, vertex.z*sz
            vertex.nx, vertex.ny, vertex.nz = vertex.nx*sx, vertex.ny*sy, vertex.nz*sz
            meshD:setVertex(f, sub, v, vertex)
        end
    end
    if sx * sy * sz < 0 then applyWindingTargets(meshD, targets) end
end

local function invertGeometry(meshD, xf)
    local targets = collectInvertTargets(meshD, xf)
    applyInvertTargets(meshD, xf, targets)
end

-- Read the canonical report only for explicit operations, never in the editor loop.
-- Dependency analysis is unnecessary for a whole-asset transform decision.
function M.apply(meshD, operation, xf)
    if operation == 'invert' then
        if not (xf.invertX or xf.invertY or xf.invertZ) then return end
        return invertGeometry(meshD, xf)
    end
    local frame, subset = xf.frame or 0, xf.subset or 0
    local combined = operation == 'combined'
    local rotate = operation == 'rotate' or (combined and (xf.rx ~= 0 or xf.ry ~= 0 or xf.rz ~= 0))
    local translate = operation == 'translate' or (combined and (xf.dx ~= 0 or xf.dy ~= 0 or xf.dz ~= 0))
    local rawSx, rawSy, rawSz = xf.sx or 1, xf.sy or 1, xf.sz or 1
    local scale = operation == 'scale' or (combined and (rawSx ~= 1 or rawSy ~= 1 or rawSz ~= 1))
    local scaleX, scaleY, scaleZ = math.abs(rawSx), math.abs(rawSy), math.abs(rawSz)
    local invertX, invertY, invertZ = rawSx < 0, rawSy < 0, rawSz < 0
    local reflection = scale and (invertX or invertY or invertZ)
    local positiveScale = scale and (scaleX ~= 1 or scaleY ~= 1 or scaleZ ~= 1)
    local centralize = operation == 'centralize' or operation == 'centralizeItself'
    -- centralize uses subset as an anchor but moves every subset in the selected frames.
    local whole = wholeMesh(xf) or (operation == 'centralize' and frame == 0)
    local skeletal = false
    local morph = false
    if whole then
        local report = meshD:getSkeletonBindReport(false)
        skeletal = report ~= nil and report.canonical == true and (report.boneCount or 0) > 0
        local morphData = meshD:getMorphExportData()
        morph = type(morphData) == 'table' and type(morphData.targets) == 'table' and
            #morphData.targets > 0 and (tonumber(morphData.vertexCount) or 0) > 0
    end
    local uniformScale = false
    if (skeletal or morph) and positiveScale then
        local tolerance = math.max(1, scaleX, scaleY, scaleZ) * 0.000001
        if scaleX ~= scaleX or scaleY ~= scaleY or scaleZ ~= scaleZ or scaleX == math.huge or
                scaleY == math.huge or scaleZ == math.huge or scaleX <= 0 or scaleY <= 0 or
                scaleZ <= 0 or math.abs(scaleX-scaleY) > tolerance or math.abs(scaleX-scaleZ) > tolerance then
            error('bones_uniform_positive_scale_required', 0)
        end
        uniformScale = true
    elseif positiveScale then
        local tolerance = math.max(1, scaleX, scaleY, scaleZ) * 0.000001
        uniformScale = math.abs(scaleX-scaleY) <= tolerance and math.abs(scaleX-scaleZ) <= tolerance
    end
    -- A whole uniform resize may include the offset required by the editor's
    -- current pivot. The scale operation updates the root bind/animation data;
    -- translation by itself and rotations remain unsafe for skeletal assets.
    local allowScaleTranslation = xf.allowSkeletalScaleTranslation == true and
        positiveScale and uniformScale
    if skeletal and (rotate or centralize or (translate and not allowScaleTranslation)) then
        error('mesh_debug_skeletal_transform_blocked', 0)
    end
    if morph and (rotate or translate) then
        error('mesh_debug_skeletal_transform_blocked', 0)
    end
    -- Read and validate the complete inversion target before any rotation or scale is
    -- applied. This preserves the MeshDebug atomic-failure guarantee for negative
    -- scales synthesized from Mesh Frame Editor's per-axis inversion flags.
    local invertTargets
    if reflection then
        invertTargets = collectInvertTargets(meshD, {
            frame = frame, subset = subset,
            invertX = invertX, invertY = invertY, invertZ = invertZ,
        })
    end
    if rotate then rotateAroundSelectedCenter(meshD, frame, subset, xf) end
    if positiveScale then
        if skeletal or morph then meshD:scaleSkeletalAsset(scaleX)
        else meshD:scaleFrame(frame, scaleX, scaleY, scaleZ, subset) end
        if whole then
            scaleArticulatedData(meshD, scaleX, scaleY, scaleZ, xf.dx or 0, xf.dy or 0, xf.dz or 0)
            scalePhysicsRig(meshD, scaleX, scaleY, scaleZ)
            if skeletal then
                translateCanonicalRoots(meshD, xf.dx or 0, xf.dy or 0, xf.dz or 0)
                translatePhysicsColliders(meshD, xf.dx or 0, xf.dy or 0, xf.dz or 0)
            elseif not morph then
                if type(meshD.getPhysicsColliders) == 'function' and type(meshD.setPhysicsColliders) == 'function' then
                    local physics = transformPhysicsColliders(meshD:getPhysicsColliders(),
                        scaleX, scaleY, scaleZ, xf.dx or 0, xf.dy or 0, xf.dz or 0)
                    if #physics > 0 then meshD:setPhysicsColliders(physics) end
                end
            end
        end
    end
    if reflection then
        applyInvertTargets(meshD, {
            invertX = invertX, invertY = invertY, invertZ = invertZ,
        }, invertTargets)
    end
    if translate then
        if whole and not positiveScale then
            if type(meshD.getPhysicsColliders) == 'function' and type(meshD.setPhysicsColliders) == 'function' then
                local physics = transformPhysicsColliders(meshD:getPhysicsColliders(),
                    1, 1, 1, xf.dx or 0, xf.dy or 0, xf.dz or 0)
                if #physics > 0 then meshD:setPhysicsColliders(physics) end
            end
        end
        meshD:translateFrame(frame, xf.dx, xf.dy, xf.dz, subset)
    end
    if centralize then meshD[operation](meshD, frame, subset) end
end

function M.applyPreviewWinding(meshD, xf)
    local sx = xf.invertX and -1 or 1
    local sy = xf.invertY and -1 or 1
    local sz = xf.invertZ and -1 or 1
    if sx * sy * sz >= 0 then return end
    local targets = collectInvertTargets(meshD, xf)
    applyWindingTargets(meshD, targets)
end

return M
