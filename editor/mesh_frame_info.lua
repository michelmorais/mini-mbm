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

   Mesh Frame Editor - Mesh Information

   Builds the read-only information table for the loaded mesh.
]]--

local M = {}

local function formatHumanCount(value)
    local count = math.max(0, math.floor(tonumber(value) or 0))
    local units = {
        {value = 1000000000000, suffix = 'T'},
        {value = 1000000000, suffix = 'B'},
        {value = 1000000, suffix = 'M'},
        {value = 1000, suffix = 'K'},
    }
    for _, unit in ipairs(units) do
        if count >= unit.value then
            local scaled = count / unit.value
            local human = scaled >= 100 and string.format('%.0f%s', scaled, unit.suffix)
                or scaled >= 10 and string.format('%.1f%s', scaled, unit.suffix)
                or string.format('%.2f%s', scaled, unit.suffix)
            human = human:gsub('(%..-)0+([KMBT])$', '%1%2'):gsub('%.([KMBT])$', '%1')
            return string.format('%s (%d)', human, count)
        end
    end
    return tostring(count)
end

function M.show(state, openWorktree, L, dpCall)
    if not openWorktree('meshinfo', L('mesh_info') .. '##mfeMeshInfoWorktree') then return end
    if not state.asset then
        tImGui.TextDisabled(L('mfe_no_source'))
        tImGui.TreePop()
        return
    end

    local asset = state.asset
    local cache = state.meshInfoCache
    if not cache or cache.asset ~= asset then
        local info = state.sourceInfo or {}
        local rows = {}

        local function addRow(property, value)
            if value ~= nil and value ~= '' then
                rows[#rows + 1] = {property, tostring(value)}
            end
        end

        local function totalVertices()
            local total = 0
            local okFrames, frameCount = dpCall(function() return asset:getTotalFrame() end)
            if not okFrames or not frameCount then return total end
            for frame = 1, frameCount do
                local okSubsets, subsetCount = dpCall(function()
                    return asset:getTotalSubset(frame)
                end)
                if okSubsets and subsetCount then
                    for subset = 1, subsetCount do
                        local okVertices, vertexCount = dpCall(function()
                            return asset:getTotalVertex(frame, subset)
                        end)
                        if okVertices and vertexCount then total = total + vertexCount end
                    end
                end
            end
            return total
        end

        local function totalTriangles()
            local total = 0
            local okFrames, frameCount = dpCall(function() return asset:getTotalFrame() end)
            if not okFrames or not frameCount then return total end
            for frame = 1, frameCount do
                local okSubsets, subsetCount = dpCall(function()
                    return asset:getTotalSubset(frame)
                end)
                if okSubsets and subsetCount then
                    for subset = 1, subsetCount do
                        local okIndices, indexCount = dpCall(function()
                            return asset:getTotalIndex(frame, subset)
                        end)
                        if okIndices and indexCount and indexCount > 0 then
                            total = total + math.floor(indexCount / 3)
                        else
                            local okVertices, vertexCount = dpCall(function()
                                return asset:getTotalVertex(frame, subset)
                            end)
                            if okVertices and vertexCount then
                                total = total + math.floor(vertexCount / 3)
                            end
                        end
                    end
                end
            end
            return total
        end

        local function textureList()
            local seen, textures = {}, {}
            local okFrames, frameCount = dpCall(function() return asset:getTotalFrame() end)
            if not okFrames or not frameCount then return textures end
            for frame = 1, frameCount do
                local okSubsets, subsetCount = dpCall(function()
                    return asset:getTotalSubset(frame)
                end)
                if okSubsets and subsetCount then
                    for subset = 1, subsetCount do
                        local okTexture, texture = dpCall(function()
                            return asset:getTexture(frame, subset)
                        end)
                        if okTexture and texture and texture ~= '' and not seen[texture] then
                            seen[texture] = true
                            textures[#textures + 1] = texture
                        end
                    end
                end
            end
            return textures
        end

        addRow('File version', info.version)
        local okVersion, loadedVersion = dpCall(function() return asset:getVersion() end)
        if okVersion and loadedVersion and loadedVersion > 0 then
            addRow('Loaded version', loadedVersion)
        end
        addRow('Type', info.type)

        local okFrames, frameCount = dpCall(function() return asset:getTotalFrame() end)
        frameCount = (okFrames and frameCount) or tonumber(info.totalFrames) or 0
        addRow('Total frames', frameCount > 0 and frameCount or nil)
        addRow('Has normals', info.hasNormal ~= nil and (info.hasNormal and 'yes' or 'no') or nil)

        local okTangents, hasTangents = dpCall(function()
            return asset:hasNormalMapTangents()
        end)
        if okTangents then addRow(L('mesh_has_tangents'), hasTangents and 'yes' or 'no') end
        addRow('Has texture', info.hasTexture ~= nil and (info.hasTexture and 'yes' or 'no') or nil)

        local vertexCount = totalVertices()
        if vertexCount > 0 then
            addRow('Total vertices', formatHumanCount(vertexCount))
            if frameCount > 0 then
                addRow('Average vertices/frame', string.format('%.2f', vertexCount / frameCount))
            end
        end

        local triangleCount = totalTriangles()
        if triangleCount > 0 then
            addRow(L('faces_count'), formatHumanCount(triangleCount))
            addRow('Total triangles', formatHumanCount(triangleCount))
            if frameCount > 0 then
                addRow('Average triangles/frame', string.format('%.2f', triangleCount / frameCount))
            end
        end

        local okIndexBuffer, indexBuffer = dpCall(function() return asset:isIndexBuffer() end)
        if okIndexBuffer then addRow('Index buffer', indexBuffer and 'yes' or 'no') end

        local textures = textureList()
        if #textures > 0 then addRow('Textures', table.concat(textures, ', ')) end
        state.meshInfoCache = {asset = asset, rows = rows}
        cache = state.meshInfoCache
    end

    if #cache.rows == 0 then
        tImGui.TextDisabled(L('mfe_no_source'))
        tImGui.TreePop()
        return
    end
    local tableFlags = tImGui.Flags('ImGuiTableFlags_Borders', 'ImGuiTableFlags_RowBg')
    if tImGui.BeginTable('mfeMeshInfoTable', 2, tableFlags) then
        tImGui.TableSetupColumn('Property')
        tImGui.TableSetupColumn('Value')
        tImGui.TableHeadersRow()
        for _, row in ipairs(cache.rows) do
            tImGui.TableNextRow()
            tImGui.TableNextColumn()
            tImGui.Text(row[1])
            if row[1] == L('mesh_has_tangents') then
                tImGui.SameLine()
                tImGui.HelpMarker(L('mesh_has_tangents_help'))
            end
            tImGui.TableNextColumn()
            tImGui.TextWrapped(row[2])
        end
        tImGui.EndTable()
    end
    tImGui.TreePop()
end

return M
