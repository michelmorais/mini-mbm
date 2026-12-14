--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to     |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Transfer canonical source skin weights to vertices mapped on the source surface.
]]--

local M = {}

local function finite(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

function M.readSourceWeights(meshDebug,topology)
    if not meshDebug or type(topology)~='table' or type(topology.refs)~='table' then
        return nil,'invalid-source-weight-input'
    end
    local hasOk,hasWeights=pcall(function() return meshDebug:hasSkeletalVertexWeights() end)
    if not hasOk or hasWeights~=true then return nil,'source-has-no-canonical-weights' end
    local rows={}
    for vertexIndex,ref in ipairs(topology.refs) do
        local result=table.pack(pcall(function()
            return meshDebug:getSkeletalVertexWeight(ref.vertex,ref.subset)
        end))
        if not result[1] or result.n<9 then return nil,'source-weight-read-failed' end
        local row,total={},0
        for slot=1,4 do
            local name=result[2+(slot-1)*2]
            local weight=result[3+(slot-1)*2]
            if name~=nil then
                weight=tonumber(weight)
                if type(name)~='string' or not finite(weight) or weight<=0 then
                    return nil,'source-weight-record-invalid'
                end
                row[name]=(row[name] or 0)+weight
                total=total+weight
            end
        end
        if total<=1e-8 then return nil,'source-vertex-unweighted' end
        for name,weight in pairs(row) do row[name]=weight/total end
        rows[vertexIndex]=row
    end
    return rows
end

function M.buildDestinationEdits(destinationTopology,mapping,sourceWeights)
    if type(destinationTopology)~='table' or type(destinationTopology.vertices)~='table' or
            type(mapping)~='table' or type(sourceWeights)~='table' then
        return nil,nil,'invalid-weight-transfer-input'
    end
    local edits,mapped,unmatched={},0,0
    for destinationIndex=1,#destinationTopology.vertices do
        local match=mapping[destinationIndex]
        local triangle=match and match.triangle
        local barycentric=match and match.barycentric
        if type(triangle)~='table' or type(barycentric)~='table' then
            unmatched=unmatched+1
        else
            local accumulated={}
            local valid=true
            for corner=1,3 do
                local sourceRow=sourceWeights[triangle[corner]]
                local coefficient=tonumber(barycentric[corner])
                if type(sourceRow)~='table' or not finite(coefficient) then
                    valid=false
                    break
                end
                for boneName,weight in pairs(sourceRow) do
                    accumulated[boneName]=(accumulated[boneName] or 0)+coefficient*weight
                end
            end
            local influences={}
            if valid then
                for boneName,weight in pairs(accumulated) do
                    if finite(weight) and weight>1e-8 then
                        influences[#influences+1]={name=boneName,weight=weight}
                    end
                end
                table.sort(influences,function(a,b)
                    if a.weight==b.weight then return a.name<b.name end
                    return a.weight>b.weight
                end)
            end
            local total=0
            for index=1,math.min(4,#influences) do total=total+influences[index].weight end
            if not valid or total<=1e-8 then
                unmatched=unmatched+1
            else
                local row={[1]=destinationIndex}
                for slot=1,4 do
                    local influence=influences[slot]
                    row[2+(slot-1)*2]=influence and influence.name or nil
                    row[3+(slot-1)*2]=influence and influence.weight/total or 0
                end
                edits[#edits+1]=row
                mapped=mapped+1
            end
        end
    end
    return edits,{mapped=mapped,unmatched=unmatched,total=#destinationTopology.vertices}
end

return M
