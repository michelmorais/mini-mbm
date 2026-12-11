--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to     |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR        |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

   Paired source/destination polygon regions for mesh morph transition authoring.
]]--

local tRegions=require 'morph_surface_regions'
local tPolygon=require 'morph_surface_polygon'
local tTopology=require 'morph_surface_topology'
local M={}

local COLORS={
    source={0.1,0.85,1,1},
    destination={1,0.62,0.15,1}
}

local function makeRegion(name)
    local region=tRegions.new(name,'polygon')
    region.closed=false
    return region
end

local function destroy(object)
    if object then object:destroy() end
end

local function destroyCollection(collection)
    for _,object in ipairs(collection or {}) do destroy(object) end
end

local function updateLine(lineObject,segments,color,priority)
    if #segments==0 then
        destroy(lineObject)
        return nil
    end
    if not lineObject then
        lineObject=line:new('3d',0,0,0)
        lineObject:add(segments)
    else
        lineObject:set(segments,1)
    end
    lineObject.alwaysOnTop=true
    lineObject.alwaysRender=true
    lineObject.alwaysOnTopPriority=priority
    lineObject:setColor(table.unpack(color))
    lineObject.visible=true
    return lineObject
end

local function updateMarkers(markers,points,extent,color)
    markers=markers or {}
    local size=math.max(0.001,extent*0.006)
    for index,point in ipairs(points) do
        local p=point.position
        local segments={
            p.x-size,p.y,p.z,p.x,p.y,p.z,p.x+size,p.y,p.z,
            p.x,p.y,p.z,p.x,p.y-size,p.z,p.x,p.y+size,p.z,
            p.x,p.y,p.z,p.x,p.y,p.z-size,p.x,p.y,p.z+size
        }
        markers[index]=updateLine(markers[index],segments,color,4)
    end
    for index=#points+1,#markers do destroy(markers[index]); markers[index]=nil end
    return markers
end

function M.new()
    return {
        source=makeRegion('source_region'),
        destination=makeRegion('destination_region'),
        overlay={source={line=nil,markers={}},destination={line=nil,markers={}}}
    }
end

function M.get(pair,side)
    if not pair then return nil end
    return pair[side=='destination' and 'destination' or 'source']
end

function M.reset(pair,side)
    if not pair then return end
    local key=side=='destination' and 'destination' or 'source'
    local overlay=pair.overlay and pair.overlay[key]
    if overlay then
        destroy(overlay.line)
        destroyCollection(overlay.markers)
        overlay.line=nil
        overlay.markers={}
    end
    pair[key]=makeRegion(key..'_region')
end

function M.addPoint(region,topology,origin,direction)
    if not region or not topology then return false,'missing_topology' end
    local hit=tTopology.intersectRaySurface(topology,origin,direction)
    local vertex=tTopology.nearestVertexOnSurfaceHit(topology,hit)
    if not vertex then return false,'no_surface_hit' end
    for _,point in ipairs(region.points) do
        if point.index==vertex.index then return false,'duplicate_point' end
    end
    region.points[#region.points+1]={index=vertex.index}
    region.closed=false
    region.derivedVertexWeights={}
    region.topologySignature=topology.signature or ''
    region.geometryFingerprint=''
    return true
end

function M.removeLastPoint(region)
    if not region or #region.points==0 then return false end
    region.points[#region.points]=nil
    region.closed=false
    region.derivedVertexWeights={}
    region.geometryFingerprint=''
    return true
end

function M.close(region)
    if not region or #region.points<3 then return false,'too_few_points' end
    region.closed=true
    region.derivedVertexWeights={}
    region.geometryFingerprint=''
    return true
end

function M.clear(pair,side)
    M.reset(pair,side)
end

function M.rebuild(region,topology)
    return tRegions.rebuild(region,topology)
end

function M.status(region,topology)
    return tRegions.status(region,topology)
end

function M.copyWeights(region,topology)
    local status=tRegions.status(region,topology)
    if status~='ready' then return nil,status end
    local result={}
    for _,item in ipairs(region.derivedVertexWeights) do
        result[item.index]=item.weight
    end
    return result
end

function M.refreshOverlay(pair,topologies)
    if not pair or not topologies then return end
    for _,side in ipairs({'source','destination'}) do
        local topology=topologies[side]
        local region=pair[side]
        local overlay=pair.overlay[side]
        local points=topology and region and tPolygon.resolvePoints(region,topology) or {}
        local segments={}
        local edgeCount=region and region.closed and #points or #points-1
        for index=1,edgeCount do
            local nextIndex=index%#points+1
            local a,b=points[index].position,points[nextIndex].position
            segments[#segments+1]=a.x; segments[#segments+1]=a.y; segments[#segments+1]=a.z
            segments[#segments+1]=b.x; segments[#segments+1]=b.y; segments[#segments+1]=b.z
        end
        overlay.line=updateLine(overlay.line,segments,COLORS[side],3)
        local bounds=topology and topology.bounds
        local extent=bounds and math.sqrt(
            (bounds.maxX-bounds.minX)^2+(bounds.maxY-bounds.minY)^2+(bounds.maxZ-bounds.minZ)^2) or 1
        overlay.markers=updateMarkers(overlay.markers,points,extent,COLORS[side])
    end
end

function M.setVisible(pair,side)
    if not pair then return end
    for _,key in ipairs({'source','destination'}) do
        local visible=key==side
        local overlay=pair.overlay[key]
        if overlay.line then overlay.line.visible=visible end
        for _,marker in ipairs(overlay.markers or {}) do
            if marker then marker.visible=visible end
        end
    end
end

function M.destroy(pair)
    if not pair or not pair.overlay then return end
    for _,side in ipairs({'source','destination'}) do
        local overlay=pair.overlay[side]
        if overlay then
            destroy(overlay.line)
            destroyCollection(overlay.markers)
            overlay.line=nil
            overlay.markers={}
        end
    end
end

return M
