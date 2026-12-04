--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,          |
| and to permit persons to whom the Software is furnished to do so, subject to the following conditions:                |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Temporary sliced mesh parts used by the Mesh Frame Slice UV preview.
]]--

local M = {}

local function addSubset(asset, frame, group, isCap)
    local vertices, indices = {}, {}
    if isCap then
        for _, vertex in ipairs(group.capVertices or {}) do vertices[#vertices + 1] = vertex end
        for _, index in ipairs(group.capIndices or {}) do indices[#indices + 1] = index end
    else
        local capVertexCount = (group.capFaces or 0) * 3
        local bodyVertexCount = math.max(0, #(group.vertices or {}) - capVertexCount)
        for index = 1, bodyVertexCount do vertices[index] = group.vertices[index] end
        local bodyIndexCount = math.max(0, #(group.indices or {}) - (group.capFaces or 0) * 3)
        for index = 1, bodyIndexCount do indices[index] = group.indices[index] end
    end
    if #vertices == 0 or #indices == 0 then return nil end
    local subset = asset:addSubSet(frame)
    if not subset or not asset:addVertex(frame, subset, vertices) or
            not asset:addIndex(frame, subset, indices) then return nil end
    asset:setTexture(frame, subset, group.texture or '')
    for role, value in pairs(group.materialTextures or {}) do
        asset:setMaterialTexture(frame, subset, role, value)
    end
    return subset
end

function M.destroy(preview, meshDebug, dpCall)
    if not preview then return end
    local shaders = preview.shaders or {}
    if preview.shaderObjects then
        for index = 1, #preview.shaderObjects do
            local shader = shaders[index]
            if shader then pcall(shader.load, shader, nil, nil) end
        end
    elseif preview.shader then
        pcall(preview.shader.load, preview.shader, nil, nil)
    end
    local objects = preview.objects or (preview.object and {preview.object} or {})
    for _, object in ipairs(objects) do
        dpCall(function() return meshDebug:loadMeshPreview(object, nil) end)
        pcall(function() object:destroy() end)
    end
    if preview.path then
        dpCall(function() return meshDebug:fakeRelease(preview.path) end)
        os.remove(preview.path)
    end
end

function M.build(analysis, material, meshDebug, meshFactory, savePreview, dpCall)
    if not analysis or not analysis.groups then return nil, 'slice_preview_no_analysis' end

    local asset = meshDebug:new()
    asset:setType('mesh')
    asset:setModeDraw('TRIANGLES')
    local frame = asset:addFrame(3)
    if not frame then return nil, 'slice_preview_build_failed' end
    local subsetKinds = {}
    for _, group in ipairs(analysis.groups) do
        if addSubset(asset, frame, group, false) then subsetKinds[#subsetKinds + 1] = 'body' end
        if addSubset(asset, frame, group, true) then subsetKinds[#subsetKinds + 1] = 'cap' end
    end
    if #subsetKinds == 0 then return nil, 'slice_preview_no_geometry' end
    if material then asset:setMaterial(material) end
    local path = savePreview(asset)
    if not path then return nil, 'slice_preview_save_failed' end
    local objects, shaderObjects = {}, {}
    for subset, kind in ipairs(subsetKinds) do
        local object = meshFactory:new('3d')
        local loaded = dpCall(function() return meshDebug:loadMeshPreview(object, path, frame, subset) end)
        if not loaded then
            for _, created in ipairs(objects) do
                dpCall(function() return meshDebug:loadMeshPreview(created, nil) end)
                pcall(function() created:destroy() end)
            end
            dpCall(function() return meshDebug:fakeRelease(path) end)
            os.remove(path)
            pcall(function() object:destroy() end)
            return nil, 'slice_preview_load_failed'
        end
        object.alwaysRender = true
        object.visible = true
        objects[#objects + 1] = object
        if kind == 'cap' then shaderObjects[#shaderObjects + 1] = object end
    end
    return {asset = asset, object = objects[1], objects = objects, shaderObjects = shaderObjects,
        shaders = {}, path = path, frame = frame, subsetKinds = subsetKinds}
end

return M
