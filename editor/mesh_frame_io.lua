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

   Mesh Frame Editor project persistence.

]]--

local Model = require 'mesh_frame_model'
local ProjectIO = require 'editor_project_io'
local M = {}

local function readProject(path)
    local chunk, errorMessage = ProjectIO.loadFile(path, 't', {})
    assert(chunk, errorMessage)
    local ok, project = pcall(chunk)
    assert(ok, project)
    return project
end

function M.save(project, path, serializer)
    Model.validate(project)
    assert(type(serializer) == 'function', 'mesh_frame_serializer_missing')
    local saved = Model.copy(project)
    local lines = {}
    serializer('meshFrameProject', saved, lines)
    local file, errorMessage = io.open(path, 'wb')
    assert(file, errorMessage)
    local ok, writeError = file:write(table.concat(lines, '\n'), '\nreturn meshFrameProject\n')
    local closed, closeError = file:close()
    assert(ok, writeError)
    assert(closed, closeError)
    return true
end

function M.load(path)
    local project = readProject(path)
    Model.validate(project)
    return project
end

return ProjectIO.wrap(M, {'save', 'load'})
