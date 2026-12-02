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

   Mesh Frame Editor undo/redo history.

]]--

local Model = require 'mesh_frame_model'
local M = {}

function M.new(limit)
    return {past = {}, future = {}, limit = limit or 40}
end

function M.commit(history, before)
    history.past[#history.past + 1] = Model.copy(before)
    while #history.past > history.limit do table.remove(history.past, 1) end
    history.future = {}
end

function M.canUndo(history)
    return #history.past > 0
end

function M.canRedo(history)
    return #history.future > 0
end

function M.undo(history, current)
    if not M.canUndo(history) then return nil end
    history.future[#history.future + 1] = Model.copy(current)
    return table.remove(history.past)
end

function M.redo(history, current)
    if not M.canRedo(history) then return nil end
    history.past[#history.past + 1] = Model.copy(current)
    return table.remove(history.future)
end

return M
