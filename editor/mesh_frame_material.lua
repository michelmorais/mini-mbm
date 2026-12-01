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

   Mesh Frame Editor material state.

]]--

local M = {}

local function number(value, fallback)
    if type(value) == 'number' and value == value and math.abs(value) < math.huge then
        return math.max(0, math.min(1, value))
    end
    return fallback
end

local function color(value, fallback)
    return {
        r = number(value and value.r, fallback.r),
        g = number(value and value.g, fallback.g),
        b = number(value and value.b, fallback.b),
        a = number(value and value.a, fallback.a),
    }
end

function M.new()
    return {
        Diffuse = {r = 1, g = 1, b = 1, a = 1},
        Ambient = {r = 1, g = 1, b = 1, a = 1},
        Specular = {r = 60 / 255, g = 60 / 255, b = 60 / 255, a = 1},
        Emissive = {r = 0, g = 0, b = 0, a = 1},
        Power = 1,
    }
end

function M.copy(value)
    local defaults = M.new()
    return {
        Diffuse = color(value and value.Diffuse, defaults.Diffuse),
        Ambient = color(value and value.Ambient, defaults.Ambient),
        Specular = color(value and value.Specular, defaults.Specular),
        Emissive = color(value and value.Emissive, defaults.Emissive),
        Power = type(value and value.Power) == 'number' and math.max(0, value.Power) or defaults.Power,
    }
end

function M.validate(value)
    assert(type(value) == 'table', 'mesh_frame_invalid_material')
    local normalized = M.copy(value)
    for _, key in ipairs({'Diffuse', 'Ambient', 'Specular', 'Emissive'}) do
        for _, channel in ipairs({'r', 'g', 'b', 'a'}) do
            assert(type(value[key]) == 'table' and type(value[key][channel]) == 'number' and
                value[key][channel] == value[key][channel] and math.abs(value[key][channel]) < math.huge and
                value[key][channel] >= 0 and value[key][channel] <= 1, 'mesh_frame_invalid_material')
        end
    end
    assert(type(value.Power) == 'number' and value.Power == value.Power and
        math.abs(value.Power) < math.huge and value.Power >= 0, 'mesh_frame_invalid_material')
    return normalized
end

local function sameColor(left, right)
    for _, channel in ipairs({'r', 'g', 'b', 'a'}) do
        if math.abs((left[channel] or 0) - (right[channel] or 0)) > 0.0001 then return false end
    end
    return true
end

function M.equal(left, right)
    if type(left) ~= 'table' or type(right) ~= 'table' then return false end
    return sameColor(left.Diffuse, right.Diffuse) and
        sameColor(left.Ambient, right.Ambient) and
        sameColor(left.Specular, right.Specular) and
        sameColor(left.Emissive, right.Emissive) and
        math.abs(left.Power - right.Power) <= 0.0001
end

return M
