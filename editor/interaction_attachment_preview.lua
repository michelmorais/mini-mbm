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
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Interaction attachment preview support.
]]--

local M = {}

local function directoryOf(path)
    return tostring(path or ''):gsub('\\', '/'):match('^(.*)/[^/]*$') or '.'
end

function M.validateDefinition(definition)
    if type(definition) ~= 'table' or type(definition.source) ~= 'string' or
            definition.source == '' or type(definition.targets) ~= 'table' or #definition.targets == 0 then
        return false, 'attachment export has no source or target definitions'
    end
    local supportedSourceTypes = {
        root = true,
        bone = true,
        socket = true,
        articulated_part = true,
        frame = true,
    }
    if not supportedSourceTypes[definition.sourceType or 'root'] then
        return false, 'attachment export uses an unsupported source type'
    end
    if definition.sourceType == 'frame' and
            (type(definition.frameAnimation) ~= 'string' or definition.frameAnimation == '') then
        return false, 'attachment frame source is missing its animation name'
    end
    local targetNames = {}
    for _, target in ipairs(definition.targets) do
        if type(target) ~= 'table' or type(target.name) ~= 'string' or target.name == '' or
                target.name == definition.source or targetNames[target.name] then
            return false, 'attachment export has an invalid or duplicate target name'
        end
        if type(target.inherit) ~= 'table' or type(target.offset) ~= 'table' then
            return false, 'attachment export target is missing inherit or offset settings'
        end
        if target.source ~= nil and (type(target.source) ~= 'string' or target.source == '') then
            return false, 'attachment export target has an invalid source name'
        end
        targetNames[target.name] = true
    end
    for _, target in ipairs(definition.targets) do
        local sourceName = target.source or definition.source
        if sourceName ~= definition.source and not targetNames[sourceName] then
            return false, 'attachment export target source does not exist: ' .. tostring(sourceName)
        end
        if sourceName == target.name then
            return false, 'attachment export target cannot use itself as a source'
        end
    end
    return true
end

function M.validateExport(exported)
    if type(exported) ~= 'table' or type(exported.attach) ~= 'function' then
        return false, 'attachment export must return a table with attach(bindings)'
    end
    return M.validateDefinition(exported.definition)
end

function M.isComplete(record)
    if type(record) ~= 'table' or type(record.definition) ~= 'table' or
            type(record.definition.targets) ~= 'table' or type(record.targetMeshes) ~= 'table' then
        return false
    end
    for _, target in ipairs(record.definition.targets) do
        local path = record.targetMeshes[target.name]
        if type(path) ~= 'string' or path == '' then return false end
    end
    return #record.definition.targets > 0
end

function M.clear(runtime)
    if type(runtime) ~= 'table' then return end
    for _, relation in ipairs(runtime.relations or {}) do
        if relation then relation:detach({preserveWorldPose = true}) end
    end
    for _, object in pairs(runtime.objects or {}) do
        if object then object:destroy() end
    end
    runtime.relations = {}
    runtime.objects = {}
end

local function loadTargetMesh(path, name)
    mbm.addPath(directoryOf(path))
    local object = mesh:new('3d')
    if not object:load(path) then
        object:destroy()
        return nil, 'Could not load attachment preview mesh ' .. tostring(name) .. ': ' .. tostring(path)
    end
    object.alwaysRender = true
    object.visible = true
    return object
end

local function makeSpecification(definition, targetDefinition, bindings)
    local sourceName = targetDefinition.source or definition.source
    local usesOriginalSource = sourceName == definition.source
    local specification = {
        source = bindings[sourceName],
        target = bindings[targetDefinition.name],
        sourceType = usesOriginalSource and (definition.sourceType or 'root') or 'root',
        sourceAnimation = usesOriginalSource and definition.frameAnimation or nil,
        inherit = targetDefinition.inherit,
        aimAtSource = targetDefinition.aimAtSource == true,
        aimPoint = targetDefinition.aimPoint,
        influenceEnabled = definition.influenceEnabled ~= false,
        initialState = definition.initialState,
        states = definition.states,
        aimLimits = targetDefinition.aimLimits,
        spring = targetDefinition.spring,
        blend = targetDefinition.blend,
        offset = targetDefinition.offset,
        targetPivot = targetDefinition.targetPivot,
        frameOffsets = usesOriginalSource and targetDefinition.frameOffsets or nil,
    }
    if usesOriginalSource and targetDefinition.sourceBone then
        specification.sourceBone = targetDefinition.sourceBone
    end
    if usesOriginalSource and targetDefinition.sourceSocket then
        specification.sourceSocket = targetDefinition.sourceSocket
    end
    if usesOriginalSource and targetDefinition.sourcePart then
        specification.sourcePart = targetDefinition.sourcePart
    end
    return specification
end

function M.rebuild(record, sourceObject, attachmentApi, runtime, protectedCall)
    runtime = runtime or {objects = {}, relations = {}}
    M.clear(runtime)
    if not record or not sourceObject or type(attachmentApi) ~= 'table' or
            type(attachmentApi.attach) ~= 'function' then
        return false, 'attachment preview source or runtime is unavailable'
    end
    if not M.isComplete(record) then return false, 'choose a mesh for each attachment target' end

    local definition = record.definition
    local bindings = {[definition.source] = sourceObject}
    for _, targetDefinition in ipairs(definition.targets) do
        local path = record.targetMeshes[targetDefinition.name]
        local ok, object, errorMessage = protectedCall(function()
            return loadTargetMesh(path, targetDefinition.name)
        end)
        if not ok or not object then
            M.clear(runtime)
            return false, tostring(errorMessage or object or 'could not load attachment target mesh')
        end
        bindings[targetDefinition.name] = object
        runtime.objects[targetDefinition.name] = object
    end

    for _, targetDefinition in ipairs(definition.targets) do
        local specification = makeSpecification(definition, targetDefinition, bindings)
        local ok, relation, errorMessage = protectedCall(function()
            return attachmentApi.attach(specification)
        end)
        if not ok or not relation then
            M.clear(runtime)
            return false, tostring(errorMessage or relation or 'could not attach preview target')
        end
        runtime.relations[#runtime.relations + 1] = relation
    end
    return true
end

return M
