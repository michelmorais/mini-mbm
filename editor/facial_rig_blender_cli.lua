--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.        |
|-------------------------------------------------------------------------------------------------------------------------|

   Blender command builders used by the Facial Rig Editor.
]]--

local tBlender=require 'blender_cli_wrapper'
local M={}

local function shellQuote(value)
    return '"' .. tostring(value):gsub('"', '\\"') .. '"'
end

local function getBlender()
    local blender=tBlender.detectBlender()
    if not blender or not blender.found then return nil end
    return blender
end

function M.buildPreviewCmd(sourcePath,addonScriptPath,bridgePath)
    local blender=getBlender()
    if not blender or not sourcePath or sourcePath=='' or
            not addonScriptPath or addonScriptPath=='' then return nil end
    local args={shellQuote(blender.path),shellQuote(sourcePath),'--python',shellQuote(addonScriptPath)}
    if bridgePath and bridgePath~='' then
        table.insert(args,'--')
        table.insert(args,'--bridge')
        table.insert(args,shellQuote(bridgePath))
    end
    return table.concat(args,' ')
end

function M.buildTargetGenerationCmd(sourcePath,addonScriptPath,bridgePath,outputPath)
    local blender=getBlender()
    if not blender or not sourcePath or sourcePath=='' or
            not addonScriptPath or addonScriptPath=='' or
            not bridgePath or bridgePath=='' or not outputPath or outputPath=='' then return nil end
    local args={shellQuote(blender.path),shellQuote(sourcePath),'--python',shellQuote(addonScriptPath),'--',
        '--bridge',shellQuote(bridgePath),'--generate-targets','--output',shellQuote(outputPath)}
    return table.concat(args,' ')
end

function M.buildTargetGenerationHeadlessCmd(sourcePath,addonScriptPath,bridgePath,outputPath)
    local blender=getBlender()
    if not blender or not sourcePath or sourcePath=='' or
            not addonScriptPath or addonScriptPath=='' or
            not bridgePath or bridgePath=='' or not outputPath or outputPath=='' then return nil end
    local args={shellQuote(blender.path),'-b',shellQuote(sourcePath),'--python',shellQuote(addonScriptPath),'--',
        '--bridge',shellQuote(bridgePath),'--generate-targets','--output',shellQuote(outputPath)}
    return table.concat(args,' ')
end

return M
