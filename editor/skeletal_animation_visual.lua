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
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|------------------------------------------------------------------------------------------------------------------------|

]]--

local M={}

function M.getJointDisplayRadius(authoredRadius,meshExtent)
    local extent=math.max(tonumber(meshExtent) or 1,0.000001)
    local minimum=math.max(extent*0.006,0.001)
    local maximum=math.max(extent*0.03,minimum)
    return math.min(math.max(tonumber(authoredRadius) or 0,minimum),maximum)
end

function M.getTailDisplayPoint(head,tailPoint,meshExtent)
    local dx=(tailPoint.x or 0)-(head.x or 0)
    local dy=(tailPoint.y or 0)-(head.y or 0)
    local dz=(tailPoint.z or 0)-(head.z or 0)
    local length=math.sqrt(dx*dx+dy*dy+dz*dz)
    local maximum=math.max((tonumber(meshExtent) or 1)*0.35,0.001)
    if length<=maximum or length<=0.000001 then return tailPoint end
    local scale=maximum/length
    return {x=head.x+dx*scale,y=head.y+dy*scale,z=head.z+dz*scale}
end

function M.unitSphereVertices(latSegments,lonSegments)
    latSegments,lonSegments=latSegments or 8,lonSegments or 12
    local vertices={}
    local function push(x,y,z)
        vertices[#vertices+1]=x
        vertices[#vertices+1]=y
        vertices[#vertices+1]=z
    end
    local function xyz(theta,phi)
        local sine=math.sin(theta)
        return sine*math.cos(phi),math.cos(theta),sine*math.sin(phi)
    end
    for latitude=0,latSegments-1 do
        local theta1,theta2=latitude/latSegments*math.pi,(latitude+1)/latSegments*math.pi
        for longitude=0,lonSegments-1 do
            local phi1,phi2=longitude/lonSegments*math.pi*2,(longitude+1)/lonSegments*math.pi*2
            local x1,y1,z1=xyz(theta1,phi1)
            local x2,y2,z2=xyz(theta1,phi2)
            local x3,y3,z3=xyz(theta2,phi1)
            local x4,y4,z4=xyz(theta2,phi2)
            push(x1,y1,z1); push(x3,y3,z3); push(x4,y4,z4)
            push(x1,y1,z1); push(x4,y4,z4); push(x2,y2,z2)
        end
    end
    return vertices
end

function M.orientedCylinderVertices(dx,dy,dz,radiusTop,radiusBottom,segments)
    segments=segments or 8
    local height=math.sqrt(dx*dx+dy*dy+dz*dz)
    if height<0.0001 then return {} end
    local ax,ay,az=dx/height,dy/height,dz/height
    local sx,sy,sz=0,1,0
    if math.abs(ay)>0.999 then sx,sy,sz=1,0,0 end
    local rx,ry,rz=ay*sz-az*sy,az*sx-ax*sz,ax*sy-ay*sx
    local rightLength=math.sqrt(rx*rx+ry*ry+rz*rz)
    rx,ry,rz=rx/rightLength,ry/rightLength,rz/rightLength
    local fx,fy,fz=ry*az-rz*ay,rz*ax-rx*az,rx*ay-ry*ax
    local vertices={}
    local function push(u,v,w)
        vertices[#vertices+1]=u*rx+v*ax+w*fx
        vertices[#vertices+1]=u*ry+v*ay+w*fy
        vertices[#vertices+1]=u*rz+v*az+w*fz
    end
    for index=0,segments-1 do
        local a1,a2=index/segments*math.pi*2,(index+1)/segments*math.pi*2
        local x1b,z1b=math.cos(a1)*radiusBottom,math.sin(a1)*radiusBottom
        local x2b,z2b=math.cos(a2)*radiusBottom,math.sin(a2)*radiusBottom
        local x1t,z1t=math.cos(a1)*radiusTop,math.sin(a1)*radiusTop
        local x2t,z2t=math.cos(a2)*radiusTop,math.sin(a2)*radiusTop
        push(x1b,0,z1b); push(x2t,height,z2t); push(x2b,0,z2b)
        push(x1b,0,z1b); push(x1t,height,z1t); push(x2t,height,z2t)
    end
    return vertices
end

return M
