--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026 by Michel Braz de Morais <michel.braz.morais@gmail.com>                                            |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|-------------------------------------------------------------------------------------------------------------------------|
]]--

local M = {}

function M.getNames(meshDebug, defaultName)
    local names = {defaultName or 'default'}
    local total = meshDebug:getTotalSkeletalWeightProfiles()
    for index = 1, total do
        names[#names + 1] = meshDebug:getSkeletalWeightProfileName(index) or
            ('Profile ' .. (index + 1))
    end
    return names, total
end

function M.getRuntimeNames(mesh, defaultName)
    local names = {defaultName or 'default'}
    if not mesh or type(mesh.getTotalSkeletalWeightProfiles) ~= 'function' or
            type(mesh.getSkeletalWeightProfileName) ~= 'function' then
        return names
    end
    local total = mesh:getTotalSkeletalWeightProfiles() or 0
    if total <= 1 then return names end
    for index = 2, total do
        names[index] = mesh:getSkeletalWeightProfileName(index) or
            ('Profile ' .. index)
    end
    return names
end

function M.findRuntimeIndex(mesh, name)
    local names = M.getRuntimeNames(mesh)
    for index, profileName in ipairs(names) do
        if profileName == name then return index, profileName, names end
    end
    return 1, names[1], names
end

function M.applyRuntime(mesh, name)
    if not mesh or type(mesh.setSkeletalWeightProfile) ~= 'function' then
        return true, 'default', 1
    end
    local names = M.getRuntimeNames(mesh)
    if #names == 1 and type(mesh.getTotalSkeletalWeightProfiles) == 'function' and
            (mesh:getTotalSkeletalWeightProfiles() or 0) < 1 then
        return true, 'default', 1, names
    end
    local index, profileName
    index, profileName, names = M.findRuntimeIndex(mesh, name)
    if not mesh:setSkeletalWeightProfile(index) then return false, profileName, index, names end
    return true, profileName, index, names
end

function M.getVertexWeight(meshDebug, profileIndex, vertexIndex, subsetIndex)
    if profileIndex and profileIndex > 1 then
        if subsetIndex ~= nil then
            return meshDebug:getSkeletalWeightProfileVertexWeight(profileIndex - 1,
                vertexIndex, subsetIndex)
        end
        return meshDebug:getSkeletalWeightProfileVertexWeight(profileIndex - 1, vertexIndex)
    end
    if subsetIndex ~= nil then
        return meshDebug:getSkeletalVertexWeight(vertexIndex, subsetIndex)
    end
    return meshDebug:getSkeletalVertexWeight(vertexIndex)
end

function M.setVerticesBatch(meshDebug, profileIndex, edits)
    if profileIndex and profileIndex > 1 then
        return meshDebug:setSkeletalWeightProfileVerticesBatch(profileIndex - 1, edits)
    end
    return meshDebug:setSkeletalVertexWeightsBatch(edits)
end

return M
