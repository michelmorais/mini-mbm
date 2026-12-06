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

local source = debug.getinfo(1, 'S').source
local directory = source:sub(1, 1) == '@' and source:sub(2):match('^(.*[/\\])') or ''
package.path = directory .. '../../modules/?.lua;' .. package.path

local runtimeModule = require 'rig_physics_runtime'
local box2dBackend = require 'rig_physics_box2d'

local function matrix(x, y, z)
    return {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1}
end

local pose = {
    {boneId=1, globalMatrix=matrix(0, 0, 0)},
    {boneId=2, globalMatrix=matrix(10, 0, 0)},
}
local poseTime = 0
local poseReads = 0
local mesh = {
    getSkeletalAnimationPose=function() poseReads=poseReads+1; return pose end,
    getSkeletalAnimationTime=function() return poseTime end,
    getSkeletalAnimationAbsoluteLayerTime=function() return nil end,
    getTotalArticulatedParts=function() return 0 end,
    getSkeletalSocketReport=function() return {} end,
    getPos=function() return {x=0, y=0, z=0} end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return {x=0, y=0, z=0} end,
}
local rig = {colliders={{
    id='arm', target={kind='bone', id=1}, targetEnd={kind='bone', id=2},
    shape='cube', dimensions={x=10, y=2, z=2}, projection='xy', motion='kinematic', sensor=true,
    offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1},
}}}
local events = {create=0, update=0, destroy=0}
local runtime = runtimeModule.new(mesh, rig, {
    create=function(_, state) events.create=events.create+1; return {state=state} end,
    update=function(handle, state) events.update=events.update+1; handle.state=state end,
    destroy=function() events.destroy=events.destroy+1 end,
})

assert(runtime:update() and events.create == 1)
assert(runtime:update() == false and events.update == 0 and poseReads == 1)
poseTime = 0.1
pose[2].globalMatrix[13] = 11
assert(runtime:update() and events.update == 1 and poseReads == 2)
rig.colliders[1] = {}
for key, value in pairs({id='arm', target={kind='bone', id=1}, shape='sphere',
    dimensions={radius=1}, projection='xy', motion='kinematic', sensor=true,
    offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1}}) do
    rig.colliders[1][key] = value
end
assert(runtime:update() and events.destroy == 1 and events.create == 2)
rig.colliders = {}
assert(runtime:update() and events.destroy == 2)
runtime:destroy()

local proxyEvents = {create=0, setPhysics=0, destroy=0}
local world = {added=0, transforms=0, destroyed=0}
function world:addKinematicBody() self.added=self.added+1; return true end
function world:setTransform() self.transforms=self.transforms+1 end
function world:destroyBody() self.destroyed=self.destroyed+1 end
local backend = box2dBackend.new(world, {
    shapeFactory=function()
        local proxy = {}
        function proxy:create() proxyEvents.create=proxyEvents.create+1 end
        function proxy:setPhysics() proxyEvents.setPhysics=proxyEvents.setPhysics+1 end
        function proxy:setPos() end
        function proxy:setAngle() end
        function proxy:destroy() proxyEvents.destroy=proxyEvents.destroy+1 end
        return proxy
    end,
})
local definition = rig.colliders[1]
definition = {id='arm', shape='cube', dimensions={x=4, y=2, z=2}, projection='xy',
    motion='kinematic', sensor=true, scale={x=1, y=1, z=1}}
local state = {projection='xy', start={x=0, y=0, z=0}, finish={x=4, y=0, z=0},
    center={x=2, y=0, z=0}, position={x=2, y=0, z=0}, angle=0, scale=definition.scale}
local handle = backend.create(definition, state)
assert(world.added == 1 and proxyEvents.create == 1 and proxyEvents.setPhysics == 1)
backend.update(handle, state, definition)
assert(world.transforms == 2)
definition.dimensions.x = 6
local replacement = backend.update(handle, state, definition)
assert(replacement and world.destroyed == 1 and proxyEvents.destroy == 1)
backend.destroy(replacement)
assert(world.destroyed == 2 and proxyEvents.destroy == 2)

print('rig physics runtime tests passed')
