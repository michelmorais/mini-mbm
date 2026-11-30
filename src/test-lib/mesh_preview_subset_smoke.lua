--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,           |
| and to permit persons to whom the Software is furnished to do so, subject to the following conditions:                |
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

   Mesh Frame Editor - static frame/subset preview binding smoke test.
]]--

local source = 'building_A.msh'
local ready = false

function onInitScene()
    mbm.addPath('src/test-lib')
    local debugMesh = meshDebug:new()
    assert(debugMesh:load(source), 'authoring mesh load failed')
    local preview = mesh:new('3d')
    preview.visible = false

    local totalCalls = 0
    for frame = 1, debugMesh:getTotalFrame() do
        for subset = 1, debugMesh:getTotalSubset(frame) do
            assert(meshDebug:loadMeshPreview(preview, source, frame, subset),
                'static frame/subset preview failed')
            assert(preview:getTotalAnim() == 1,
                'static frame/subset preview has no runtime animation')
            totalCalls = totalCalls + 1
        end
    end
    assert(totalCalls > 0, 'fixture has no frame/subset')
    local hasArgumentError = pcall(function()
        meshDebug:loadMeshPreview(preview, source, 1)
    end)
    assert(not hasArgumentError, 'missing subset did not raise an argument error')
    assert(not meshDebug:loadMeshPreview(preview, source, 999999, 1),
        'invalid frame unexpectedly loaded')
    assert(meshDebug:loadMeshPreview(preview, source), 'whole-mesh compatibility load failed')
    meshDebug:loadMeshPreview(preview, nil)
    preview:destroy()
    debugMesh = nil
    ready = true
    print('MESH PREVIEW FRAME/SUBSET / WHOLE-MESH COMPATIBILITY OK')
end

function onLoop()
    if ready then mbm.quit() end
end
