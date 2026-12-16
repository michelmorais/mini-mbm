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
    local ensureRenderBounds = options.ensureRenderBounds == true
    local calculateRenderBounds = options.calculateRenderBounds == true
    local preserve = options.preserveRenderBounds
    if preserve == nil then preserve = options.modified ~= true end
    if ensureRenderBounds then
        -- Treat a SECTION_RENDER_BOUNDS payload or legacy physics-derived bounds as existing data.
        local existingBounds = meshDebug:getRenderBounds() ~= nil
        if not existingBounds then
            calculateRenderBounds = true
            preserve = false
        -- With recalculation disabled, keep existing bounds even when geometry was edited.
        elseif not calculateRenderBounds and options.preserveRenderBounds == nil then
            preserve = true
        end
    end
    return meshDebug:save(path,
        options.recalculateNormal == true,
        options.recalculateUV == true,
        options.compress == true,
        options.relativeTextures == true,
        calculateRenderBounds,
        preserve)
end

function M.menu(tImGui, tLang, state, enabled, ensureMissingBounds)
    local changed, checked = tImGui.MenuItem(
        tLang.L('recalculate_render_bounds_on_save'), nil,
        state.calculateRenderBoundsOnSave == true, enabled ~= false)
    if changed then state.calculateRenderBoundsOnSave = checked end
    if tImGui.IsItemHovered(0) then
        local helpKey = ensureMissingBounds and 'recalculate_render_bounds_on_save_help_missing_only'
            or 'recalculate_render_bounds_on_save_help'
        tImGui.SetTooltip(tLang.L(helpKey))
    end
end

return M
