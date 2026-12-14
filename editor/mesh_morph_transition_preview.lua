--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Generates a standalone Lua preview for a paired runtime mesh morph transition.
]]--

local M = {}

local function luaString(value)
    return string.format('%q', value)
end

local function commonLines(originPath, destinationPath, animateClips, assetPaths)
    local lines = {
        'local originPath = ' .. luaString(originPath),
        'local destinationPath = ' .. luaString(destinationPath),
        "local mesh_morph = require 'mesh_morph_transition'",
        'local assetPaths = {'
    }
    for _, path in ipairs(assetPaths or {}) do
        lines[#lines + 1] = '    ' .. luaString(path) .. ','
    end
    local setupLines = {
        '}',
        'local transition',
        'local progress = 0',
        'local animateClips = ' .. tostring(animateClips == true),
        '',
        'local function includeBounds(path, bounds)',
        '    local inspection = meshDebug:new()',
        "    if not inspection:load(path) then return false, 'Could not inspect MSH bounds.' end",
        "    if inspection:getTotalFrame() < 1 then return false, 'MSH has no geometry frame.' end",
        '    for subset = 1, inspection:getTotalSubset(1) do',
        '        for vertex = 1, inspection:getTotalVertex(1, subset) do',
        '            local point = inspection:getVertex(1, subset, vertex)',
        '            if point and point.x and point.y and point.z then',
        '                bounds.minX = math.min(bounds.minX, point.x)',
        '                bounds.minY = math.min(bounds.minY, point.y)',
        '                bounds.minZ = math.min(bounds.minZ, point.z)',
        '                bounds.maxX = math.max(bounds.maxX, point.x)',
        '                bounds.maxY = math.max(bounds.maxY, point.y)',
        '                bounds.maxZ = math.max(bounds.maxZ, point.z)',
        '                bounds.count = bounds.count + 1',
        '            end',
        '        end',
        '    end',
        '    if bounds.count == 0 then return false, "MSH has no readable vertices." end',
        '    return true',
        'end',
        '',
        'local function fitCamera()',
        '    local bounds = {minX = math.huge, minY = math.huge, minZ = math.huge,',
        '        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge, count = 0}',
        '    local ok, err = includeBounds(originPath, bounds)',
        '    if not ok then return false, err end',
        '    ok, err = includeBounds(destinationPath, bounds)',
        '    if not ok then return false, err end',
        '    local centerX = (bounds.minX + bounds.maxX) * 0.5',
        '    local centerY = (bounds.minY + bounds.maxY) * 0.5',
        '    local centerZ = (bounds.minZ + bounds.maxZ) * 0.5',
        '    local width = bounds.maxX - bounds.minX',
        '    local height = bounds.maxY - bounds.minY',
        '    local depth = bounds.maxZ - bounds.minZ',
        '    local diagonal = math.sqrt(width * width + height * height + depth * depth)',
        '    local distance = math.max(diagonal * 1.8, 0.5)',
        '    local azimuth, elevation = 0.3, 0.3',
        "    local camera = mbm.getCamera('3d')",
        '    camera:setPos(centerX + distance * math.cos(elevation) * math.sin(azimuth),',
        '        centerY + distance * math.sin(elevation),',
        '        centerZ + distance * math.cos(elevation) * math.cos(azimuth))',
        '    camera:setFocus(centerX, centerY, centerZ)',
        '    camera:setNear(math.max(distance * 0.001, 0.01))',
        '    camera:setFar(math.max(distance * 20, 100))',
        '    return true',
        'end',
        '',
        'local function prepareTransition()',
        '    for _, path in ipairs(assetPaths) do mbm.addPath(path) end',
        "    local created, err = mesh_morph.new(originPath, destinationPath, '3d')",
        '    if not created then return false, err end',
        '    transition = created',
        '    animateClips = animateClips and transition.info.sourceAnimationName ~= "" and',
        '        transition.info.destinationAnimationName ~= ""',
        '    transition.current:setPos(0, 0, 0)',
        '    local cameraOk, cameraError = fitCamera()',
        '    if not cameraOk then transition:destroy(); transition = nil; return false, cameraError end',
        '    return true',
        'end'
    }
    for _, line in ipairs(setupLines) do lines[#lines + 1] = line end
    return lines
end

function M.generateRunPreview(originPath, destinationPath, animateClips, assetPaths)
    local lines = commonLines(originPath, destinationPath, animateClips, assetPaths)
    local uiLines = {
        "local ImGui = require 'ImGui'",
        "local status = 'Ready. Click Play to start the transition.'",
        '',
        'function onInitScene()',
        '    local ok, err = prepareTransition()',
        "    if not ok then status = tostring(err or 'Could not load the runtime pair.') end",
        'end',
        '',
        'function onLoop()',
        '    if transition then',
        '        progress = transition:getProgress()',
        '        local runtimeError = transition:getLastError()',
        '        if runtimeError then status = tostring(runtimeError)',
        "        elseif progress >= 1 and not transition:isPlaying() then status = 'Completed.' end",
        '    end',
        "    local opened = ImGui.Begin('Mesh Morph Transition Preview', true, 0)",
        '    if opened then',
        '        ImGui.TextWrapped(originPath)',
        '        ImGui.TextWrapped(destinationPath)',
        '        if transition then',
        '            ImGui.Text(string.format("Duration: %.3f sec", transition.duration))',
        '            if ImGui.Button("Play") then',
        '                local ok, err = transition:play(nil, animateClips)',
        '                status = ok and "Playing." or tostring(err)',
        '            end',
        '            ImGui.SameLine()',
        '            if ImGui.Button("Pause") then',
        '                local ok, err = transition:pause()',
        '                status = ok and "Paused." or tostring(err)',
        '            end',
        '            ImGui.SameLine()',
        '            if ImGui.Button("Resume") then',
        '                local ok, err = transition:resume()',
        '                status = ok and "Playing." or tostring(err)',
        '            end',
        '            local hasPairedClips = transition.info.sourceAnimationName ~= "" and',
        '                transition.info.destinationAnimationName ~= ""',
        '            ImGui.BeginDisabled(not hasPairedClips)',
        '            local nextAnimateClips = ImGui.Checkbox("Animate paired clips", animateClips)',
        '            ImGui.EndDisabled()',
        '            if nextAnimateClips ~= animateClips then',
        '                local wasPlaying = transition:isPlaying()',
        '                animateClips = nextAnimateClips',
        '                local ok, err = transition:play(transition.duration, animateClips)',
        '                if ok then ok, err = transition:seek(progress, animateClips) end',
        '                if ok and wasPlaying then ok, err = transition:resume() end',
        '                status = ok and "Animation preview updated." or tostring(err)',
        '            end',
        '            local changed, value = ImGui.SliderFloat("Progress", progress, 0, 1, "%.3f")',
        '            if changed then',
        '                progress = value',
        '                local ok, err = transition:seek(progress, animateClips)',
        '                status = ok and "Progress scrubbed." or tostring(err)',
        '            end',
        '            ImGui.Text("0 = origin, 0.5 = endpoint switch, 1 = destination")',
        '        end',
        '        ImGui.TextWrapped(status)',
        '    end',
        '    ImGui.End()',
        'end',
        '',
        'function onKeyDown(key)',
        "    if key == mbm.getKeyCode('ESC') then mbm.quit() end",
        'end'
    }
    for _, line in ipairs(uiLines) do lines[#lines + 1] = line end
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'function onEndScene()'
    lines[#lines + 1] = '    if transition then transition:destroy(); transition = nil end'
    lines[#lines + 1] = 'end'
    return table.concat(lines, '\n') .. '\n'
end

function M.generateAutoPlayPreview(originPath, destinationPath, animateClips, assetPaths)
    local lines = commonLines(originPath, destinationPath, animateClips, assetPaths)
    local runtimeLines = {
        '',
        'function onInitScene()',
        '    local ok, err = prepareTransition()',
        '    assert(ok, err or "Could not load the runtime pair.")',
        '    local started, startError = transition:play(nil, animateClips)',
        '    assert(started, startError or "Could not start the transition.")',
        'end',
        '',
        'function onLoop() end',
        '',
        'function onEndScene()',
        '    if transition then transition:destroy(); transition = nil end',
        'end'
    }
    for _, line in ipairs(runtimeLines) do lines[#lines + 1] = line end
    return table.concat(lines, '\n') .. '\n'
end

local function writeSource(path, source)
    local file, err = io.open(path, 'w')
    if not file then return false, err end
    local wrote, writeError = file:write(source)
    local closed, closeError = file:close()
    if not wrote or not closed then
        os.remove(path)
        return false, writeError or closeError
    end
    return true
end

function M.writeRunPreview(path, originPath, destinationPath, animateClips, assetPaths)
    return writeSource(path, M.generateRunPreview(originPath, destinationPath, animateClips,
        assetPaths))
end

function M.writeAutoPlayPreview(path, originPath, destinationPath, animateClips, assetPaths)
    return writeSource(path, M.generateAutoPlayPreview(originPath, destinationPath, animateClips,
        assetPaths))
end

return M
