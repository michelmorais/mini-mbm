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

   Mesh Frame Editor geometry operations.

]]--

local MeshTransform = require 'mesh_debug_transform'
local M = {}

function M.newTransform()
    return {
        frame = 0,
        subset = 0,
        rx = 0,
        ry = 0,
        rz = 0,
        sx = 1,
        sy = 1,
        sz = 1,
        dx = 0,
        dy = 0,
        dz = 0,
        invertX = false,
        invertY = false,
        invertZ = false,
    }
end

function M.copyTransform(transform)
    local result = {}
    for key, value in pairs(transform) do result[key] = value end
    return result
end

function M.isIdentity(transform)
    return transform.rx == 0 and transform.ry == 0 and transform.rz == 0 and
        transform.sx == 1 and transform.sy == 1 and transform.sz == 1 and
        transform.dx == 0 and transform.dy == 0 and transform.dz == 0 and
        not transform.invertX and not transform.invertY and not transform.invertZ
end

function M.apply(asset, transform)
    local effective = M.copyTransform(transform)
    if effective.invertX then effective.sx = -(effective.sx or 1) end
    if effective.invertY then effective.sy = -(effective.sy or 1) end
    if effective.invertZ then effective.sz = -(effective.sz or 1) end
    return MeshTransform.apply(asset, 'combined', effective)
end

function M.applyAll(asset, operations)
    for _, operation in ipairs(operations or {}) do M.apply(asset, operation) end
end

return M
