--[[---------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026 by Michel Braz de Morais <michel.braz.morais@gmail.com>                                              |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|-----------------------------------------------------------------------------------------------------------------------]]

package.path = './editor/?.lua;' .. package.path

local ProjectIO = require 'editor_project_io'
local MeshToSpriteProject = require 'mesh_to_sprite_project'
local MeshMorphTransitionProject = require 'mesh_morph_transition_project'
local NormalMapProject = require 'normal_map_project'
local AttachmentsExport = require 'attachments_runtime_export'
local MeshCgalObj = require 'mesh_cgal_obj'

local function assertClose(actual, expected, epsilon, message)
    assert(type(actual) == 'number' and math.abs(actual - expected) <= epsilon,
        message or (tostring(actual) .. ' ~= ' .. tostring(expected)))
end

local commaLocale
for _, candidate in ipairs({'pt_BR.utf8', 'pt_BR.UTF-8', 'de_DE.utf8', 'de_DE.UTF-8'}) do
    commaLocale = os.setlocale(candidate, 'numeric')
    if commaLocale then break end
end
if not commaLocale then
    print('EDITOR PROJECT IO SKIP: no comma-decimal LC_NUMERIC locale is available')
    return
end
assert(string.format('%.2f', 1.25) == '1,25', 'test locale does not use a comma decimal separator')

local initialLocale = os.setlocale(nil, 'numeric')
local first, second = ProjectIO.withNumericLocale(function()
    assert(os.setlocale(nil, 'numeric') == 'C')
    assert(string.format('%.2f', 1.25) == '1.25')
    return 'first', 'second'
end)
assert(first == 'first' and second == 'second')
assert(os.setlocale(nil, 'numeric') == initialLocale, 'numeric locale was not restored after success')

local protected = pcall(function()
    ProjectIO.withNumericLocale(function()
        assert(os.setlocale(nil, 'numeric') == 'C')
        error('injected project write failure')
    end)
end)
assert(not protected, 'expected the protected project operation to fail')
assert(os.setlocale(nil, 'numeric') == initialLocale, 'numeric locale was not restored after failure')

local legacy = [[return { value = 1,25, tuple = {1, 2, 3}, quoted = "1,25", long = [=[2,50]=] } -- 3,75
]]
local chunk, loadError = ProjectIO.loadSource(legacy, '@legacy-project.lua', 't', {})
assert(chunk, loadError)
local decoded = chunk()
assertClose(decoded.value, 1.25, 1e-12)
assert(decoded.tuple[1] == 1 and decoded.tuple[2] == 2 and decoded.tuple[3] == 3,
    'legacy decimal repair changed an ordinary numeric array')
assert(decoded.quoted == '1,25' and decoded.long == '2,50')
local legacyHexChunk, legacyHexError = ProjectIO.loadSource(
    'return {value = 0x1,8p+0}', '@legacy-hex-project.lua', 't', {})
assert(legacyHexChunk, legacyHexError)
assertClose(legacyHexChunk().value, 1.5, 1e-12)
local executionChunk, executionError = ProjectIO.loadSource(
    'return os.setlocale(nil, "numeric")', '@locale-check.lua', 't', _G)
assert(executionChunk, executionError)
assert(executionChunk() == 'C', 'project chunk did not execute under LC_NUMERIC=C')
assert(os.setlocale(nil, 'numeric') == initialLocale,
    'project chunk execution did not restore LC_NUMERIC')

local particleSource = 'tParticle:setMinOffset(1,0,123456,0,000000,0,750000)'
local normalizedParticle = ProjectIO.normalizeLegacyDecimalCommas(particleSource, 6)
assert(normalizedParticle == 'tParticle:setMinOffset(1,0.123456,0.000000,0.750000)',
    'legacy particle decimals were not repaired without changing stage indices')
local largeParticleValue = 'tParticle:setMinOffset(1,123456,000000,0,000000,0,750000)'
assert(ProjectIO.normalizeLegacyDecimalCommas(largeParticleValue, 6) ==
    'tParticle:setMinOffset(1,123456.000000,0.000000,0.750000)',
    'legacy particle parsing changed a stage or a large integer component')
assert(ProjectIO.normalizeLegacyDecimalCommas(
    'tParticle:setInvertedColor(1,0,5,1,0,25)', 6) ==
    'tParticle:setInvertedColor(1,0.5,1,0.25)',
    'legacy particle %.9g color values were not repaired by signature')

local projectPath = os.tmpname() .. '.mesh2sprite'
local project = MeshToSpriteProject.defaults()
project.position.x = -12.345678901234
project.camera.azimuth = 0.314159265358
project.pivotX = 0.375
MeshToSpriteProject.save(project, projectPath)
assert(os.setlocale(nil, 'numeric') == initialLocale, 'project save left LC_NUMERIC changed')
local roundTrip = MeshToSpriteProject.load(projectPath)
os.remove(projectPath)
assertClose(roundTrip.position.x, project.position.x, 1e-12)
assertClose(roundTrip.camera.azimuth, project.camera.azimuth, 1e-12)
assertClose(roundTrip.pivotX, project.pivotX, 1e-12)

local transitionPath = os.tmpname() .. '.mmtp'
local transitionProject = MeshMorphTransitionProject.defaults()
transitionProject.sourcePath = '/tmp/morph-source.msh'
transitionProject.destinationPath = '/tmp/morph-destination.msh'
transitionProject.maxDistance = 1.234567890123
transitionProject.timelineDuration = 2.345678901234
MeshMorphTransitionProject.save(transitionPath, transitionProject)
local loadedTransition = MeshMorphTransitionProject.load(transitionPath)
os.remove(transitionPath)
assertClose(loadedTransition.maxDistance, transitionProject.maxDistance, 1e-12)
assertClose(loadedTransition.timelineDuration, transitionProject.timelineDuration, 1e-12)

local normalMapPath = os.tmpname() .. '.normalmap'
local normalMapSource = '/tmp/editor-project-io-source.png'
NormalMapProject.save(normalMapPath, normalMapSource, {strength=3.141592653589793})
assert(os.setlocale(nil, 'numeric') == initialLocale, 'normal-map save left LC_NUMERIC changed')
local loadedSource, normalOptions = NormalMapProject.load(normalMapPath)
os.remove(normalMapPath)
assert(loadedSource == normalMapSource)
assertClose(normalOptions.strength, 3.141592653589793, 1e-15)

local objPath = os.tmpname() .. '.obj'
local cgalMesh = {}
function cgalMesh:getTotalSubset() return 1 end
function cgalMesh:getTotalVertex() return 3 end
function cgalMesh:getVertex()
    return {
        {x=0.25,y=0.5,z=0.75,u=0.125,v=0.25},
        {x=1,y=0,z=0,u=0.5,v=0.25},
        {x=0,y=1,z=0,u=0.125,v=0.75},
    }
end
function cgalMesh:getIndex() return {1,2,3} end
function cgalMesh:getTexture() return nil end
MeshCgalObj.export(cgalMesh, objPath, nil, true)
local objFile = assert(io.open(objPath, 'rb'))
local objText = assert(objFile:read('*a'))
assert(objFile:close())
assert(objText:find('v 0.25 0.5 0.75', 1, true), 'CGAL OBJ export used locale commas')
local cgalRoundTrip = MeshCgalObj.read(objPath)
os.remove(objPath)
os.remove(objPath:gsub('%.obj$', '.mtl'))
assertClose(cgalRoundTrip.groups[1].vertices[1].x, 0.25, 1e-12)
assertClose(cgalRoundTrip.groups[1].vertices[1].u, 0.125, 1e-12)
assert(os.setlocale(nil, 'numeric') == initialLocale, 'CGAL OBJ I/O left LC_NUMERIC changed')

local attachmentSource = {
    source = 'player',
    sourceType = 'root',
    influenceEnabled = true,
    targets = {{
        name = 'weapon',
        inherit = {position = true, rotation = true, scale = false},
        offset = {
            position = {x = 1.25, y = 0, z = 0},
            rotation = {x = 0, y = 0, z = 0},
            scale = {x = 1, y = 1, z = 1},
        },
        targetPivot = {x = 0.125, y = 0, z = 0},
    }},
}
local attachmentSourceText, attachmentError = AttachmentsExport.build(attachmentSource)
assert(attachmentSourceText, attachmentError)
assert(attachmentSourceText:find('x = 1.25', 1, true) and
    attachmentSourceText:find('x = 0.125', 1, true),
    'runtime attachment export did not keep dot decimal separators')
assert(not attachmentSourceText:find('x = 1,25', 1, true) and
    not attachmentSourceText:find('x = 0,125', 1, true),
    'runtime attachment export wrote locale decimal commas')
local attachmentChunk, attachmentCompileError = load(attachmentSourceText, '@attachment-runtime.lua', 't', {})
assert(attachmentChunk, attachmentCompileError)

os.setlocale(initialLocale, 'numeric')
print('EDITOR PROJECT IO PASS: comma-decimal save/load, legacy Lua, and locale restoration')
