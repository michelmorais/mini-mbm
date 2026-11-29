--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,           |
| and to permit persons to whom the Software is furnished to do so, subject to the following conditions:                |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|-------------------------------------------------------------------------------------------------------------------------|
]]--

local source = debug.getinfo(1, 'S').source
local directory = source:sub(1, 1) == '@' and source:sub(2):match('^(.*[/\\])') or ''
package.path = directory .. '../../editor/?.lua;' .. package.path

local conversion = require 'skeletal_articulated_conversion'

local function identityMatrix(tx)
    return {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, tx or 0, 0, 0, 1}
end

local headBone = {index=1, name='head', globalBindMatrix=identityMatrix(),
    inverseGlobalBindMatrix=identityMatrix()}
local shoulderBone = {index=2, name='shoulder', globalBindMatrix=identityMatrix(),
    inverseGlobalBindMatrix=identityMatrix()}
local bodyBone = {index=3, name='spine', globalBindMatrix=identityMatrix(),
    inverseGlobalBindMatrix=identityMatrix()}
local report = {
    valid=true, hasWeights=true,
    parts={
        {id=10, name='jaw', subset=1, vertexCount=1, radius=1, length=1, pivot={x=0, y=0, z=0},
            sourceBones={headBone, shoulderBone},
            vertexWeights={{{name='head', weight=0.98}, {name='shoulder', weight=0.02}}}, tracks={}},
        {id=20, name='body', subset=2, vertexCount=1, radius=1, length=1, pivot={x=0, y=0, z=0},
            sourceBones={bodyBone}, vertexWeights={{{name='spine', weight=1}}}, tracks={}},
    },
    clips={{index=1, name='jaw_open', duration=1, loop=true, times={0, 1}, tracks={}}},
}

local currentTime = 0
local preview = {}
function preview:disableArticulatedAnimation() return true end
function preview:playArticulatedAnimation() return true end
function preview:seekArticulatedAnimation(_, time) currentTime = time; return true end
function preview:getArticulatedPartTransform(name)
    local moved = name == 'jaw' and currentTime or 0
    return {matrix=identityMatrix(moved), pivotPosition={x=0, y=0, z=0},
        rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1}}
end

local plan, errorCode = conversion.buildPlan(report, preview, 1, 'jaw_open_skeletal')
assert(plan, errorCode)
assert(report.parts[1].articulatedAnimated == true, 'moving part must receive proxies')
assert(report.parts[2].articulatedAnimated == false, 'static part must remain untouched')
assert(#plan.bones == 1, 'only the moving part should create a proxy: ' .. tostring(#plan.bones))
assert(#plan.edits == 1, 'only the moving part should remap weights: ' .. tostring(#plan.edits))
assert(plan.edits[1].sourceWeights[1].name == 'head', 'source influence must be preserved')
assert(#plan.edits[1].sourceWeights == 1 and plan.edits[1].sourceWeights[1].weight == 1,
    'weak cross-part influence must be removed and remaining weight normalized')
print('Skeletal articulated conversion proxy filtering OK')
