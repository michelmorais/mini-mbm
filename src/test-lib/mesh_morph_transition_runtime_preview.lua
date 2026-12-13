--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

    Interactive preview for an MSH V11 mesh morph transition descriptor.

    Run from the repository root with:
      MBM_MORPH_TRANSITION_RUNTIME_MSH=/path/to/transition.msh \
        ./bin/debug/linux_x86/mini-mbm --scene src/test-lib/mesh_morph_transition_runtime_preview.lua \
        --disable_select_monitor --nosplash
]]--

package.path = 'modules/?.lua;' .. package.path
tImGui = require 'ImGui'

local Runtime = require 'mesh_morph_transition_runtime'
local runtime
local runtimePath
local loadError
local progress = 0
local animateClips = false
local status = 'Load a runtime transition MSH.'

local function directory(path)
    local normalized = path:gsub('\\', '/')
    return normalized:match('^(.*)/[^/]*$') or '.'
end

local function fitCamera(path)
    local inspection = meshDebug:new()
    if not inspection:load(path) then
        return false, 'Could not inspect source mesh bounds.'
    end
    if inspection:getTotalFrame() < 1 then
        return false, 'The source mesh has no geometry frame.'
    end

    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    local total = 0
    for subset = 1, inspection:getTotalSubset(1) do
        for vertex = 1, inspection:getTotalVertex(1, subset) do
            local point = inspection:getVertex(1, subset, vertex)
            if point and point.x and point.y and point.z then
                minX, maxX = math.min(minX, point.x), math.max(maxX, point.x)
                minY, maxY = math.min(minY, point.y), math.max(maxY, point.y)
                minZ, maxZ = math.min(minZ, point.z), math.max(maxZ, point.z)
                total = total + 1
            end
        end
    end
    if total == 0 then return false, 'The source mesh has no readable vertices.' end

    local centerX = (minX + maxX) * 0.5
    local centerY = (minY + maxY) * 0.5
    local centerZ = (minZ + maxZ) * 0.5
    local width, height, depth = maxX - minX, maxY - minY, maxZ - minZ
    local diagonal = math.sqrt(width * width + height * height + depth * depth)
    local distance = math.max(diagonal * 1.8, 0.5)
    local azimuth, elevation = 0.3, 0.3
    local camera = mbm.getCamera('3d')
    camera:setPos(centerX + distance * math.cos(elevation) * math.sin(azimuth),
        centerY + distance * math.sin(elevation),
        centerZ + distance * math.cos(elevation) * math.cos(azimuth))
    camera:setFocus(centerX, centerY, centerZ)
    camera:setNear(math.max(distance * 0.001, 0.01))
    camera:setFar(math.max(distance * 20, 100))
    return true
end

local function loadRuntime()
    runtimePath = os.getenv('MBM_MORPH_TRANSITION_RUNTIME_MSH')
    if not runtimePath or runtimePath == '' then
        return false, 'Set MBM_MORPH_TRANSITION_RUNTIME_MSH to the exported runtime MSH path.'
    end
    runtimePath = runtimePath:gsub('\\', '/')
    mbm.addPath(directory(runtimePath))

    local created, err = Runtime.new(runtimePath, '3d')
    if not created then return false, err end
    runtime = created
    runtime.source:setPos(0, 0, 0)
    animateClips = runtime.animateClips == true
    local fitted, fitError = fitCamera(runtimePath)
    if not fitted then
        runtime:destroy()
        runtime = nil
        return false, fitError
    end
    local _, activeRole = runtime:getActiveMesh()
    status = 'Loaded: ' .. tostring(runtime.info.name) .. ' | Active: ' .. tostring(activeRole)
    return true
end

function onInitScene()
    local callOk, loaded, err = pcall(loadRuntime)
    if not callOk then
        loadError = tostring(loaded)
    elseif not loaded then
        loadError = tostring(err)
    end
end

function onLoop()
    if runtime then
        progress = runtime:getProgress()
        local runtimeError = runtime:getLastError()
        if runtimeError then
            status = tostring(runtimeError)
        elseif progress >= 1 then
            status = 'Completed; exact destination is active.'
        end
    end

    local opened = tImGui.Begin('Mesh Morph Transition Runtime Preview', false, 0)
    if opened then
        if loadError then
            tImGui.TextWrapped(loadError)
        elseif runtime then
            tImGui.TextWrapped('Runtime MSH: ' .. runtimePath)
            tImGui.Text('Active mesh: ' .. tostring(select(2, runtime:getActiveMesh())))
            tImGui.Text('Default duration: ' .. string.format('%.3f sec', runtime.info.defaultDuration))
            tImGui.Separator()

            if tImGui.Button('Play from start') then
                local ok, err = runtime:play(nil, animateClips)
                if ok then
                    progress = 0
                    status = 'Playing.'
                else
                    status = tostring(err)
                end
            end
            tImGui.SameLine()
            if tImGui.Button('Pause') then
                runtime:pause()
                status = 'Paused.'
            end
            tImGui.SameLine()
            if tImGui.Button('Resume') then
                local ok, err = runtime:resume()
                status = ok and 'Playing.' or tostring(err)
            end

            local nextAnimateClips = tImGui.Checkbox('Animate paired clips', animateClips)
            if nextAnimateClips ~= animateClips then
                animateClips = nextAnimateClips
                local ok, err = runtime:seek(progress, animateClips)
                status = ok and 'Clip preview updated.' or tostring(err)
            end

            local changed, value = tImGui.SliderFloat('Progress', progress, 0, 1, '%.3f')
            if changed then
                progress = value
                local ok, err = runtime:seek(progress, animateClips)
                status = ok and 'Progress scrubbed.' or tostring(err)
            end
            tImGui.Text('0 = exact source, 0.5 = carrier handoff, 1 = exact destination')
            tImGui.TextWrapped(status)
        else
            tImGui.TextWrapped(loadError or 'No runtime transition loaded.')
        end
    end
    tImGui.End()
end

function onEndScene()
    if runtime then
        runtime:destroy()
        runtime = nil
    end
end
