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
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   CPU atlas projection for a mesh morph transition.
]]--

local M = {}
local tCorrespondence=require 'mesh_morph_correspondence'
local PIXEL_BYTES = 4
local MAX_IMAGE_PIXELS = 4 * 1024 * 1024
local MAX_IMAGE_DIMENSION = 16384
local ROW_STEP_BYTES = 1024
local COVERAGE_EPSILON = 1e-7

local function finite(value)
    return type(value)=='number' and value==value and value~=math.huge and value~=-math.huge
end

local function clamp(value,minimum,maximum)
    return math.max(minimum,math.min(maximum,value))
end

local function roundByte(value)
    return clamp(math.floor(value+0.5),0,255)
end

local function imageValid(image)
    return type(image)=='table' and type(image.bytes)=='string' and
        type(image.width)=='number' and image.width>0 and image.width==math.floor(image.width) and
        type(image.height)=='number' and image.height>0 and image.height==math.floor(image.height) and
        image.width<=MAX_IMAGE_DIMENSION and image.height<=MAX_IMAGE_DIMENSION and
        image.width*image.height<=MAX_IMAGE_PIXELS and
        #image.bytes==image.width*image.height*PIXEL_BYTES
end

local function sourceMask(sourceRegionWeights,sourceVertex)
    if not sourceRegionWeights then return 1 end
    local weight=tonumber(sourceRegionWeights[sourceVertex])
    if not finite(weight) then return 0 end
    return clamp(weight,0,1)
end

local function sampleVolumePair(triangle,weightA,weightB,weightC)
    local idA,idB,idC=triangle.volumePairA,triangle.volumePairB,triangle.volumePairC
    local bestId,bestWeight=nil,0
    if idA then
        bestId=idA
        bestWeight=weightA+(idB==idA and weightB or 0)+(idC==idA and weightC or 0)
    end
    if idB and idB~=idA then
        local weight=weightB+(idC==idB and weightC or 0)
        if weight>bestWeight then bestId,bestWeight=idB,weight end
    end
    if idC and idC~=idA and idC~=idB and weightC>bestWeight then
        bestId,bestWeight=idC,weightC
    end
    if bestWeight>0.5 then return bestId end
    return nil
end

local function barycentric2d(x,y,triangle)
    local x1,y1=triangle.x1,triangle.y1
    local x2,y2=triangle.x2,triangle.y2
    local x3,y3=triangle.x3,triangle.y3
    local denominator=(y2-y3)*(x1-x3)+(x3-x2)*(y1-y3)
    if math.abs(denominator)<1e-10 then return nil end
    local a=((y2-y3)*(x-x3)+(x3-x2)*(y-y3))/denominator
    local b=((y3-y1)*(x-x3)+(x1-x3)*(y-y3))/denominator
    local c=1-a-b
    if a < -COVERAGE_EPSILON or b < -COVERAGE_EPSILON or c < -COVERAGE_EPSILON then
        return nil
    end
    return a,b,c
end

local function readImageRow(bytes,width,y)
    local first=y*width*PIXEL_BYTES+1
    local last=first+width*PIXEL_BYTES-1
    local row={}
    for chunkFirst=first,last,ROW_STEP_BYTES do
        local chunkLast=math.min(last,chunkFirst+ROW_STEP_BYTES-1)
        local values={bytes:byte(chunkFirst,chunkLast)}
        local offset=chunkFirst-first
        for index=1,#values do row[offset+index]=values[index] end
    end
    return row
end

local function writeImageRow(row)
    local chunks={}
    for first=1,#row,ROW_STEP_BYTES do
        local last=math.min(#row,first+ROW_STEP_BYTES-1)
        chunks[#chunks+1]=string.char(table.unpack(row,first,last))
    end
    return table.concat(chunks)
end

local function bilinearChannel(c00,c10,c01,c11,tx,ty)
    local top=c00+(c10-c00)*tx
    local bottom=c01+(c11-c01)*tx
    return top+(bottom-top)*ty
end

local function sampleBilinear(image,u,v)
    u=clamp(u,0,1)
    v=clamp(v,0,1)
    local x=u*(image.width-1)
    local y=v*(image.height-1)
    local x0,y0=math.floor(x),math.floor(y)
    local x1,y1=math.min(x0+1,image.width-1),math.min(y0+1,image.height-1)
    local tx,ty=x-x0,y-y0
    local i00=(y0*image.width+x0)*PIXEL_BYTES+1
    local i10=(y0*image.width+x1)*PIXEL_BYTES+1
    local i01=(y1*image.width+x0)*PIXEL_BYTES+1
    local i11=(y1*image.width+x1)*PIXEL_BYTES+1
    local r00,g00,b00,a00=image.bytes:byte(i00,i00+3)
    local r10,g10,b10,a10=image.bytes:byte(i10,i10+3)
    local r01,g01,b01,a01=image.bytes:byte(i01,i01+3)
    local r11,g11,b11,a11=image.bytes:byte(i11,i11+3)
    return bilinearChannel(r00,r10,r01,r11,tx,ty),
        bilinearChannel(g00,g10,g01,g11,tx,ty),
        bilinearChannel(b00,b10,b01,b11,tx,ty),
        bilinearChannel(a00,a10,a01,a11,tx,ty)
end

local function buildTriangleList(sourceTopology,mapping,sourceRegionWeights,
        selectedSubset,width,height)
    local mappedVertexCount=0
    for sourceVertex=1,#sourceTopology.vertices do
        if type(mapping[sourceVertex])=='table' and
                type(mapping[sourceVertex].point)=='table' then
            mappedVertexCount=mappedVertexCount+1
        end
    end
    local triangles,skipped= {},0
    for _,indices in ipairs(sourceTopology.triangles) do
        local refs={sourceTopology.refs[indices[1]],sourceTopology.refs[indices[2]],
            sourceTopology.refs[indices[3]]}
        local inSelectedSubset=refs[1]~=nil and refs[2]~=nil and refs[3]~=nil
        if inSelectedSubset and selectedSubset>1 then
            local subset=selectedSubset-1
            inSelectedSubset=refs[1].subset==subset and refs[2].subset==subset and
                refs[3].subset==subset
        end
        local a,b,c=indices[1],indices[2],indices[3]
        if inSelectedSubset then
            local maskA,maskB,maskC=sourceMask(sourceRegionWeights,a),sourceMask(sourceRegionWeights,b),
                sourceMask(sourceRegionWeights,c)
            local matchA,matchB,matchC=mapping[a],mapping[b],mapping[c]
            local targetA=type(matchA)=='table' and matchA.point or nil
            local targetB=type(matchB)=='table' and matchB.point or nil
            local targetC=type(matchC)=='table' and matchC.point or nil
            if not refs[1] or not refs[2] or not refs[3] or
                    (maskA<=0 and maskB<=0 and maskC<=0) or
                    not targetA or not targetB or not targetC or
                    not finite(targetA.x) or not finite(targetA.y) or not finite(targetA.z) or
                    not finite(targetB.x) or not finite(targetB.y) or not finite(targetB.z) or
                    not finite(targetC.x) or not finite(targetC.y) or not finite(targetC.z) then
                skipped=skipped+1
            else
                local sourceOffsetA=(a-1)*2+1
                local sourceOffsetB=(b-1)*2+1
                local sourceOffsetC=(c-1)*2+1
                local su1,su2,su3=tonumber(sourceTopology.uvs[sourceOffsetA]),
                    tonumber(sourceTopology.uvs[sourceOffsetB]),tonumber(sourceTopology.uvs[sourceOffsetC])
                local sv1,sv2,sv3=tonumber(sourceTopology.uvs[sourceOffsetA+1]),
                    tonumber(sourceTopology.uvs[sourceOffsetB+1]),tonumber(sourceTopology.uvs[sourceOffsetC+1])
                if not finite(su1) or not finite(su2) or not finite(su3) or
                        not finite(sv1) or not finite(sv2) or not finite(sv3) then
                    skipped=skipped+1
                else
                    local record={
                        x1=su1*(width-1),y1=sv1*(height-1),
                        x2=su2*(width-1),y2=sv2*(height-1),
                        x3=su3*(width-1),y3=sv3*(height-1),
                        p1x=sourceTopology.vertices[a].x+
                            (targetA.x-sourceTopology.vertices[a].x)*maskA,
                        p1y=sourceTopology.vertices[a].y+
                            (targetA.y-sourceTopology.vertices[a].y)*maskA,
                        p1z=sourceTopology.vertices[a].z+
                            (targetA.z-sourceTopology.vertices[a].z)*maskA,
                        p2x=sourceTopology.vertices[b].x+
                            (targetB.x-sourceTopology.vertices[b].x)*maskB,
                        p2y=sourceTopology.vertices[b].y+
                            (targetB.y-sourceTopology.vertices[b].y)*maskB,
                        p2z=sourceTopology.vertices[b].z+
                            (targetB.z-sourceTopology.vertices[b].z)*maskB,
                        p3x=sourceTopology.vertices[c].x+
                            (targetC.x-sourceTopology.vertices[c].x)*maskC,
                        p3y=sourceTopology.vertices[c].y+
                            (targetC.y-sourceTopology.vertices[c].y)*maskC,
                        p3z=sourceTopology.vertices[c].z+
                            (targetC.z-sourceTopology.vertices[c].z)*maskC,
                        m1=maskA,m2=maskB,m3=maskC,
                        volumePairA=matchA.volumePairIndex,
                        volumePairB=matchB.volumePairIndex,
                        volumePairC=matchC.volumePairIndex,
                    }
                    local area=math.abs((record.x2-record.x1)*(record.y3-record.y1)-
                        (record.x3-record.x1)*(record.y2-record.y1))
                    if area<1e-8 then
                        skipped=skipped+1
                    else
                        record.minX=math.max(0,math.floor(math.min(record.x1,record.x2,record.x3)))
                        record.maxX=math.min(width-1,math.ceil(math.max(record.x1,record.x2,record.x3)))
                        record.minY=math.max(0,math.floor(math.min(record.y1,record.y2,record.y3)))
                        record.maxY=math.min(height-1,math.ceil(math.max(record.y1,record.y2,record.y3)))
                        if record.minX<=record.maxX and record.minY<=record.maxY then
                            triangles[#triangles+1]=record
                        else
                            skipped=skipped+1
                        end
                    end
                end
            end
        end
    end
    return triangles,skipped,mappedVertexCount
end

function M.newJob(sourceTopology,destinationTopology,surfaceIndex,mapping,sourceRegionWeights,
        selectedSubset,sourceImage,destinationImage,regionSurfaceIndices,regionPointFilters)
    if type(sourceTopology)~='table' or type(destinationTopology)~='table' or
            type(sourceTopology.vertices)~='table' or type(sourceTopology.uvs)~='table' or
            type(destinationTopology.vertices)~='table' or type(destinationTopology.uvs)~='table' or
            type(surfaceIndex)~='table' or not surfaceIndex.root or
            type(sourceTopology.refs)~='table' or type(sourceTopology.triangles)~='table' or
            type(mapping)~='table' or not imageValid(sourceImage) or not imageValid(destinationImage) then
        return nil,'invalid-texture-transfer-input'
    end
    selectedSubset=math.max(1,math.floor(tonumber(selectedSubset) or 1))
    local triangles,skipped,mapped=buildTriangleList(sourceTopology,mapping,
        sourceRegionWeights,selectedSubset,sourceImage.width,sourceImage.height)
    if #triangles==0 then return nil,'no-mapped-source-uv-triangles' end
    return {
        destinationTopology=destinationTopology,
        surfaceIndex=surfaceIndex,
        regionSurfaceIndices=regionSurfaceIndices or {},
        regionPointFilters=regionPointFilters or {},
        queryContext={},
        sourceImage=sourceImage,
        destinationImage=destinationImage,
        triangles=triangles,
        outputRows={},
        width=sourceImage.width,
        height=sourceImage.height,
        nextRow=0,
        done=false,
        stats={triangles=#triangles,skippedTriangles=skipped,mappedVertices=mapped,
            coveredPixels=0,totalRows=sourceImage.height},
    }
end

M.MAX_IMAGE_PIXELS=MAX_IMAGE_PIXELS
M.MAX_IMAGE_DIMENSION=MAX_IMAGE_DIMENSION

function M.step(job,rowBudget)
    if not job then return false,0,nil,'invalid-texture-transfer-job' end
    if job.done then return true,1,job.stats end
    rowBudget=math.max(1,math.floor(tonumber(rowBudget) or 8))
    local stopRow=math.min(job.height-1,job.nextRow+rowBudget-1)
    local projectedPoint={x=0,y=0,z=0}
    for y=job.nextRow,stopRow do
        local row=readImageRow(job.sourceImage.bytes,job.width,y)
        local covered={}
        for _,triangle in ipairs(job.triangles) do
            if y>=triangle.minY and y<=triangle.maxY then
                local minX,maxX=triangle.minX,triangle.maxX
                for x=minX,maxX do
                    if not covered[x] then
                        local a,b,c=barycentric2d(x,y,triangle)
                        if a then
                            local mask=clamp(a*triangle.m1+b*triangle.m2+c*triangle.m3,0,1)
                            if mask>0 then
                                projectedPoint.x=a*triangle.p1x+b*triangle.p2x+c*triangle.p3x
                                projectedPoint.y=a*triangle.p1y+b*triangle.p2y+c*triangle.p3y
                                projectedPoint.z=a*triangle.p1z+b*triangle.p2z+c*triangle.p3z
                                local volumePairIndex=sampleVolumePair(triangle,a,b,c)
                                local surfaceIndex,pointFilter=job.surfaceIndex,nil
                                if volumePairIndex then
                                    surfaceIndex=job.regionSurfaceIndices[volumePairIndex]
                                    pointFilter=job.regionPointFilters[volumePairIndex]
                                end
                                local u,v
                                if surfaceIndex and surfaceIndex~=false then
                                    u,v=tCorrespondence.closestPointUv(surfaceIndex,
                                        projectedPoint,job.destinationTopology.uvs,nil,nil,
                                        job.queryContext,pointFilter)
                                end
                                if finite(u) and finite(v) then
                                    local r,g,blue,alpha=sampleBilinear(job.destinationImage,u,v)
                                    local offset=x*PIXEL_BYTES+1
                                    row[offset]=roundByte(row[offset]*(1-mask)+r*mask)
                                    row[offset+1]=roundByte(row[offset+1]*(1-mask)+g*mask)
                                    row[offset+2]=roundByte(row[offset+2]*(1-mask)+blue*mask)
                                    row[offset+3]=roundByte(row[offset+3]*(1-mask)+alpha*mask)
                                    covered[x]=true
                                    job.stats.coveredPixels=job.stats.coveredPixels+1
                                end
                            end
                        end
                    end
                end
            end
        end
        job.outputRows[y+1]=writeImageRow(row)
    end
    job.nextRow=stopRow+1
    if job.nextRow>=job.height then job.done=true end
    local progress=job.done and 1 or job.nextRow/job.height
    return job.done,progress,job.stats
end

function M.output(job)
    if not job or not job.done then return nil,'texture-transfer-incomplete' end
    if not job.outputBytes then job.outputBytes=table.concat(job.outputRows) end
    return job.outputBytes
end

return M
