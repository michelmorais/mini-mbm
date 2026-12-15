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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|
]]--

local M = {}

function M.save(meshDebug, path, options)
    options = options or {}
    -- Blender-imported Mesh Debug entries keep render bounds even when the global save option is off.
    local forceImportedRenderBounds = options.forceImportedRenderBounds == true
    local preserve = options.preserveRenderBounds
    if preserve == nil then preserve = options.modified ~= true end
    if forceImportedRenderBounds then preserve = false end
    return meshDebug:save(path,
        options.recalculateNormal == true,
        options.recalculateUV == true,
        options.compress == true,
        options.relativeTextures == true,
        options.calculateRenderBounds == true or forceImportedRenderBounds,
        preserve)
end

function M.menu(tImGui, tLang, state, enabled)
    local changed, checked = tImGui.MenuItem(
        tLang.L('recalculate_render_bounds_on_save'), nil,
        state.calculateRenderBoundsOnSave == true, enabled ~= false)
    if changed then state.calculateRenderBoundsOnSave = checked end
    if tImGui.IsItemHovered(0) then
        tImGui.SetTooltip(tLang.L('recalculate_render_bounds_on_save_help'))
    end
end

return M
