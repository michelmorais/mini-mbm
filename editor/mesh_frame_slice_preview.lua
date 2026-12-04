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

   Temporary cap-only mesh used by the Mesh Frame Slice UV preview.
]]--

local M = {}

local function appendGroup(vertices, indices, group)
    local offset = #vertices
    for _, vertex in ipairs(group.capVertices or {}) do vertices[#vertices + 1] = vertex end
    for _, index in ipairs(group.capIndices or {}) do indices[#indices + 1] = index + offset end
end

function M.destroy(preview, meshDebug, dpCall)
    if not preview then return end
    if preview.shader then
        pcall(preview.shader.load, preview.shader, nil, nil)
    end
    if preview.object then
        dpCall(function() return meshDebug:loadMeshPreview(preview.object, nil) end)
        pcall(function() preview.object:destroy() end)
    end
    if preview.path then
        dpCall(function() return meshDebug:fakeRelease(preview.path) end)
        os.remove(preview.path)
    end
end

function M.build(analysis, material, meshDebug, meshFactory, savePreview, dpCall)
    if not analysis or not analysis.groups then return nil, 'slice_preview_no_analysis' end
    local vertices, indices = {}, {}
    appendGroup(vertices, indices, analysis.groups[1] or {})
    appendGroup(vertices, indices, analysis.groups[2] or {})
    if #vertices == 0 or #indices == 0 then return nil, 'slice_preview_no_caps' end

    local asset = meshDebug:new()
    asset:setType('mesh')
    asset:setModeDraw('TRIANGLES')
    local frame = asset:addFrame(3)
    local subset = asset:addSubSet(frame)
    if not frame or not subset or not asset:addVertex(frame, subset, vertices) or
            not asset:addIndex(frame, subset, indices) then
        return nil, 'slice_preview_build_failed'
    end
    if material then asset:setMaterial(material) end
    local texture = analysis.groups[1] and analysis.groups[1].texture or ''
    asset:setTexture(frame, subset, texture or '')
    local path = savePreview(asset)
    if not path then return nil, 'slice_preview_save_failed' end
    local object = meshFactory('3d')
    local loaded = dpCall(function() return meshDebug:loadMeshPreview(object, path, frame, subset) end)
    if not loaded then
        dpCall(function() return meshDebug:fakeRelease(path) end)
        os.remove(path)
        pcall(function() object:destroy() end)
        return nil, 'slice_preview_load_failed'
    end
    object.alwaysRender = true
    object.visible = true
    return {asset = asset, object = object, path = path, frame = frame, subset = subset}
end

return M
