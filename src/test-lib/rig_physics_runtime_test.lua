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
package.path = directory .. '../../editor/?.lua;' .. directory .. '../../modules/?.lua;' .. package.path

local runtimeModule = require 'rig_physics_runtime'
local box2dBackend = require 'rig_physics_box2d'
local projectionModule = require 'rig_physics_runtime_projection'
local modelModule = require 'rig_physics_model'

local contractRig = modelModule.new()
local poseCollider = modelModule.newCollider(contractRig, {id='pose-collider',
    target={kind='bone', id=1}, shape='sphere', dimensions={radius=1}, motion='follow_pose'})
assert(poseCollider.authority == 'pose' and poseCollider.bodyType == 'kinematic')
local externalCollider = modelModule.newCollider(contractRig, {id='external-collider',
    target={kind='socket', id=1}, shape='sphere', dimensions={radius=1}, motion='kinematic'})
assert(externalCollider.authority == 'external' and externalCollider.bodyType == 'kinematic')
local solverCollider = modelModule.newCollider(contractRig, {id='solver-collider',
    target={kind='part', id=1}, shape='sphere', dimensions={radius=1}, motion='dynamic'})
assert(solverCollider.authority == 'solver' and solverCollider.bodyType == 'dynamic')
local motionDraft = {motion='follow_pose', authority='pose', bodyType='kinematic'}
modelModule.setMotion(motionDraft, 'kinematic')
assert(motionDraft.motion == 'kinematic' and motionDraft.authority == 'external' and
    motionDraft.bodyType == 'kinematic')
modelModule.setMotion(motionDraft, 'dynamic')
assert(motionDraft.motion == 'dynamic' and motionDraft.authority == 'solver' and
    motionDraft.bodyType == 'dynamic')
local inconsistentMotion = {motion='kinematic', authority='pose', bodyType='kinematic'}
modelModule.normalizeMotion(inconsistentMotion)
assert(inconsistentMotion.motion == 'follow_pose' and inconsistentMotion.authority == 'pose' and
    inconsistentMotion.bodyType == 'kinematic')

local asymmetricProjectionOk = projectionModule.validate({colliders={{id='front-cube', shape='cube',
    dimensions={x=10, y=14, z=1}, rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=0})
assert(asymmetricProjectionOk)
local frontProjectionOk = projectionModule.validate({colliders={{id='front-cube', shape='cube',
    dimensions={x=10, y=14, z=10}, rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=0})
assert(frontProjectionOk)
local sideProjectionOk, sideProjectionIssues = projectionModule.validate({colliders={{id='side-cube',
    shape='cube', dimensions={x=10, y=14, z=1}, rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=math.pi * 0.5})
assert(sideProjectionOk and #sideProjectionIssues == 0)
local invariantSideOk = projectionModule.validate({colliders={{id='side-sphere', shape='sphere',
    dimensions={radius=2}, rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=-math.pi * 0.5})
assert(invariantSideOk)
local backProjectionOk = projectionModule.validate({colliders={{id='back-cube', shape='cube',
    dimensions={x=10, y=14, z=10}, rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=math.pi})
assert(backProjectionOk)
local twoEndpointDepthOk = projectionModule.validate({colliders={{id='two-endpoint',
    target={kind='bone', id=1, tailOffset={x=0, y=1, z=9}},
    targetEnd={kind='bone', id=2, tailOffset={x=0, y=1, z=-9}}, shape='cube',
    dimensions={x=10, y=14, z=1}, offset={x=0, y=0, z=7},
    rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=0, boneDepths={['1']=40, ['2']=-18}})
assert(twoEndpointDepthOk)
local singleEndpointDepthOk = projectionModule.validate({colliders={{
    id='single-endpoint-depth', target={kind='bone', id=1, tailOffset={x=0, y=1, z=9}},
    shape='sphere', dimensions={radius=2}, offset={x=0, y=0, z=-4},
    rotation={x=0, y=0, z=0, w=1}, enabled=true}}},
    {angleY=0, boneDepths={['1']=33}})
assert(singleEndpointDepthOk)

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

local partTransform = {matrix=matrix(0, 0, 0), position={x=0, y=0, z=0},
    pivotPosition={x=20, y=30, z=4}}
local socketTransform = {matrix=matrix(50, 60, 8), position={x=50, y=60, z=8}}
local articulatedMesh = {
    getSkeletalAnimationPose=function() return {} end,
    getTotalArticulatedParts=function() return 1 end,
    getArticulatedPartInfo=function() return {partId='0000000000000007', name='arm_part'} end,
    getArticulatedPartTransform=function(_, name) assert(name == 'arm_part'); return partTransform end,
    getSkeletalSocketReport=function() return {{socketId=9, name='head_socket'}} end,
    getSkeletalSocketTransform=function(_, name) assert(name == 'head_socket'); return socketTransform end,
    getPos=function() return {x=0, y=0, z=0} end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return {x=0, y=0, z=0} end,
}
local articulatedRig = {colliders={
    {id='articulated-part', target={kind='part', id=7}, shape='cube',
        dimensions={x=2, y=4, z=2}, motion='follow_pose'},
    {id='skeletal-socket', target={kind='socket', id=9}, shape='sphere',
        dimensions={radius=2}, motion='follow_pose'},
}}
local articulatedRuntime = runtimeModule.new(articulatedMesh, articulatedRig)
assert(articulatedRuntime:update())
local partState = articulatedRuntime:getState('articulated-part')
local socketState = articulatedRuntime:getState('skeletal-socket')
assert(partState and partState.target.kind == 'part' and partState.target.id == 7)
assert(math.abs(partState.center.x - 20) < 0.00001 and math.abs(partState.center.y - 32) < 0.00001 and
    math.abs(partState.center.z - 4) < 0.00001)
assert(socketState and socketState.target.kind == 'socket' and socketState.target.id == 9)
assert(math.abs(socketState.center.x - 50) < 0.00001 and math.abs(socketState.center.y - 60) < 0.00001)
articulatedRuntime:destroy()

local rotatedPartMatrix = {1, 0, 0, 0, 0, math.sqrt(0.5), math.sqrt(0.5), 0,
    0, -math.sqrt(0.5), math.sqrt(0.5), 0, 0, 0, 0, 1}
local facingPartAngle = {x=0, y=-math.pi * 0.5, z=0}
local facingPartMesh = {
    getSkeletalAnimationPose=function() return {} end,
    getTotalArticulatedParts=function() return 1 end,
    getArticulatedPartInfo=function() return {partId='0000000000000007', name='arm_part'} end,
    getArticulatedPartTransform=function()
        return {matrix=rotatedPartMatrix, position={x=0, y=0, z=0},
            pivotPosition={x=0, y=0, z=0}}
    end,
    getSkeletalSocketReport=function() return {} end,
    getPos=function() return {x=0, y=0, z=0} end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return facingPartAngle end,
}
local facingPartRig = {colliders={articulatedRig.colliders[1]}}
local facingPartRuntime = runtimeModule.new(facingPartMesh, facingPartRig)
facingPartRuntime:setFacing(-1, facingPartAngle.y)
assert(facingPartRuntime:update())
local facingPartState = facingPartRuntime:getState('articulated-part')
assert(facingPartState and math.abs(facingPartState.angle - math.pi * 0.25) < 0.00001,
    'part angle must use the facing-projected endpoints')
facingPartRuntime:destroy()

local proxyEvents = {create=0, setPhysicsColliders=0, destroy=0}
local world = {added=0, dynamicAdded=0, transforms=0, destroyed=0}
function world:addKinematicBody() self.added=self.added+1; return true end
function world:addDynamicBody() self.dynamicAdded=self.dynamicAdded+1; return true end
function world:setTransform() self.transforms=self.transforms+1 end
function world:destroyBody() self.destroyed=self.destroyed+1 end
local backend = box2dBackend.new(world, {
    shapeFactory=function()
        local proxy = {}
        function proxy:create(_, width, height)
            proxyEvents.create=proxyEvents.create+1
            proxyEvents.width=width
            proxyEvents.height=height
        end
        function proxy:setPhysicsColliders() proxyEvents.setPhysicsColliders=proxyEvents.setPhysicsColliders+1 end
        function proxy:setPos() end
        function proxy:setAngle() end
        function proxy:destroy() proxyEvents.destroy=proxyEvents.destroy+1 end
        return proxy
    end,
})
local definition = {id='arm', shape='cube', dimensions={x=4, y=2, z=2}, projection='xy',
    motion='follow_pose', sensor=true, scale={x=1, y=1, z=1}}
local state = {projection='xy', start={x=0, y=0, z=0}, finish={x=4, y=0, z=0},
    center={x=2, y=0, z=0}, position={x=2, y=0, z=0}, angle=0, scale=definition.scale}
local handle = backend.create(definition, state)
assert(world.added == 1 and proxyEvents.create == 1 and proxyEvents.setPhysicsColliders == 1)
backend.update(handle, state, definition)
assert(world.transforms == 2)

local externalDefinition = {id='external-arm', shape='cube', dimensions={x=4, y=2, z=2},
    motion='kinematic', sensor=true, scale={x=1, y=1, z=1}}
local externalHandle = backend.create(externalDefinition, state)
local transformsAfterExternalCreate = world.transforms
backend.update(externalHandle, state, externalDefinition)
assert(world.transforms == transformsAfterExternalCreate)
backend.destroy(externalHandle)

local dynamicDefinition = {id='dynamic-arm', shape='cube', dimensions={x=4, y=2, z=2},
    motion='dynamic', sensor=false, scale={x=1, y=1, z=1}}
local dynamicState = {projection='xy', start={x=0, y=0, z=0}, finish={x=4, y=0, z=0},
    center={x=2, y=0, z=0}, position={x=2, y=0, z=0}, angle=0, scale=dynamicDefinition.scale,
    motion='dynamic', authority='solver', bodyType='dynamic'}
local dynamicHandle = backend.create(dynamicDefinition, dynamicState)
local transformsBeforeDynamicUpdate = world.transforms
backend.update(dynamicHandle, dynamicState, dynamicDefinition)
assert(world.dynamicAdded == 1 and world.transforms == transformsBeforeDynamicUpdate)
backend.destroy(dynamicHandle)

local shapeLikeWorld = {added=0, dynamicAdded=0, transforms=0, destroyed=0}
function shapeLikeWorld:addKinematicBody() self.added=self.added+1; return true end
function shapeLikeWorld:addDynamicBody() self.dynamicAdded=self.dynamicAdded+1; return true end
function shapeLikeWorld:setTransform() self.transforms=self.transforms+1 end
function shapeLikeWorld:destroyBody() self.destroyed=self.destroyed+1 end
local shapeLikeBackend = box2dBackend.new(shapeLikeWorld, {
    shapeFactory=function()
        local proxy = {}
        function proxy:create(_, width, height)
            proxyEvents.create=proxyEvents.create+1
            proxyEvents.width=width
            proxyEvents.height=height
        end
        function proxy:setPos() end
        function proxy:setAngle() end
        return proxy
    end,
})
local shapeLikeHandle = shapeLikeBackend.create(definition, state)
assert(shapeLikeHandle and shapeLikeWorld.added == 1)
shapeLikeBackend.destroy(shapeLikeHandle)
assert(shapeLikeWorld.destroyed == 1)
definition.dimensions.x = 6
local replacement = backend.update(handle, state, definition)
assert(replacement and world.destroyed == 3 and proxyEvents.destroy == 3)
backend.destroy(replacement)
assert(world.destroyed == 4 and proxyEvents.destroy == 4)

local xyDefinition = {id='xy-arm', shape='cube', dimensions={x=4, y=2, z=6}, projection='xz',
    motion='kinematic', sensor=true, scale={x=1, y=1, z=1}}
local xyState = {projection='xz', start={x=2, y=3, z=4}, finish={x=6, y=9, z=10},
    center={x=4, y=6, z=7}, position={x=4, y=6, z=7}, angle=math.pi * 0.25,
    scale=xyDefinition.scale}
local xyHandle = backend.create(xyDefinition, xyState)
assert(proxyEvents.create == 6 and proxyEvents.width == 4 and proxyEvents.height == 2)
backend.destroy(xyHandle)
assert(world.destroyed == 5 and proxyEvents.destroy == 5)

local xyPose = {
    {boneId=1, globalMatrix=matrix(2, 3, 4)},
    {boneId=2, globalMatrix=matrix(6, 9, 10)},
}
local xyMesh = {
    getSkeletalAnimationPose=function() return xyPose end,
    getSkeletalAnimationTime=function() return 0 end,
    getSkeletalAnimationAbsoluteLayerTime=function() return nil end,
    getTotalArticulatedParts=function() return 0 end,
    getSkeletalSocketReport=function() return {} end,
    getPos=function() return {x=0, y=0, z=0} end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return {x=0, y=0, z=0} end,
}
local xyRig = {colliders={{id='xy-runtime', target={kind='bone', id=1}, targetEnd={kind='bone', id=2},
    shape='cube', dimensions={x=4, y=2, z=6}, projection='zy', motion='kinematic', sensor=true,
    offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1}}}}
local xyRuntime = runtimeModule.new(xyMesh, xyRig)
assert(xyRuntime:update())
local resolvedXy = xyRuntime:getState('xy-runtime')
assert(resolvedXy and math.abs(resolvedXy.position.x - 4) < 0.00001 and
    math.abs(resolvedXy.position.y - 6) < 0.00001 and math.abs(resolvedXy.position.z - 7) < 0.00001 and
    math.abs(resolvedXy.physicsPosition.x - 4) < 0.00001 and
    math.abs(resolvedXy.physicsPosition.y - 6) < 0.00001 and
    math.abs(resolvedXy.renderRotation.x) < 0.00001 and
    math.abs(resolvedXy.renderRotation.y) < 0.00001 and
    math.abs(resolvedXy.renderRotation.z - (0.9827937 - math.pi * 0.5)) < 0.00001)
xyRuntime:destroy()

local singleBonePosition = {x=120, y=-40, z=7}
local singleBoneAngle = {x=0, y=0, z=0}
local singleBoneMesh = {
    getSkeletalAnimationPose=function() return {
        {boneId=1, globalMatrix=matrix(0, 0, 0)},
    } end,
    getSkeletalAnimationTime=function() return 0 end,
    getSkeletalAnimationAbsoluteLayerTime=function() return 0 end,
    getTotalArticulatedParts=function() return 0 end,
    getSkeletalSocketReport=function() return {} end,
    getPos=function() return singleBonePosition end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return singleBoneAngle end,
}
local singleBoneRig = {colliders={{id='single-bone', target={kind='bone', id=1},
    shape='capsule', dimensions={radius=1, length=4}, motion='kinematic', sensor=true,
    offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1}}}}
local singleBoneRuntime = runtimeModule.new(singleBoneMesh, singleBoneRig)
assert(singleBoneRuntime:update())
local singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.angle - math.pi * 0.5) < 0.00001)
singleBoneRig.colliders[1].target.tailOffset = {x=4, y=0, z=0}
singleBoneRuntime:invalidate()
assert(singleBoneRuntime:update())
singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.center.x - 2) < 0.00001 and
    math.abs(singleBoneState.center.y) < 0.00001 and math.abs(singleBoneState.angle) < 0.00001)
singleBoneRig.colliders[1].shape = 'cube'
singleBoneRig.colliders[1].dimensions = {x=2, y=4, z=2}
singleBoneRuntime:invalidate()
assert(singleBoneRuntime:update())
singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.angle + math.pi * 0.5) < 0.00001)
local initialPhysicsPosition = {
    x=singleBoneState.physicsPosition.x, y=singleBoneState.physicsPosition.y}
singleBonePosition.x = singleBonePosition.x + 13
singleBonePosition.y = singleBonePosition.y - 9
singleBoneRuntime:invalidate()
assert(singleBoneRuntime:update())
singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.physicsPosition.x - initialPhysicsPosition.x - 13) < 0.00001 and
    math.abs(singleBoneState.physicsPosition.y - initialPhysicsPosition.y + 9) < 0.00001)
singleBonePosition.x, singleBonePosition.y = 120, -40
singleBoneAngle.z = math.pi * 0.5
singleBoneRuntime:invalidate()
assert(singleBoneRuntime:update())
singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.physicsPosition.x - 120) < 0.00001 and
    math.abs(singleBoneState.physicsPosition.y + 38) < 0.00001 and
    math.abs(singleBoneState.angle) < 0.00001)
singleBoneRuntime:setFacing(-1)
assert(singleBoneRuntime:update())
singleBoneState = singleBoneRuntime:getState('single-bone')
assert(singleBoneState and math.abs(singleBoneState.physicsPosition.x - 120) < 0.00001 and
    math.abs(singleBoneState.physicsPosition.y + 42) < 0.00001)
singleBoneRuntime:destroy()

local facingMeshAngle = {x=0, y=0, z=0}
local facingMesh = {
    getSkeletalAnimationPose=function() return {
        {boneId=1, globalMatrix=matrix(10, 20, 2)},
        {boneId=2, globalMatrix=matrix(14, 20, 2)},
    } end,
    getSkeletalAnimationTime=function() return 0 end,
    getSkeletalAnimationAbsoluteLayerTime=function() return 0 end,
    getTotalArticulatedParts=function() return 0 end,
    getSkeletalSocketReport=function() return {} end,
    getPos=function() return {x=0, y=0, z=0} end,
    getScale=function() return {x=1, y=1, z=1} end,
    getAngle=function() return facingMeshAngle end,
}
local facingRig = {colliders={{id='facing-arm', target={kind='bone', id=1},
    targetEnd={kind='bone', id=2}, shape='cube', dimensions={x=4, y=2, z=1},
    offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1}, scale={x=1, y=1, z=1}}}}
local facingRuntime = runtimeModule.new(facingMesh, facingRig)
assert(facingRuntime:update())
local facingState = facingRuntime:getState('facing-arm')
assert(facingState and math.abs(facingState.center.x - 12) < 0.00001)
facingMeshAngle.y = -math.pi * 0.5
facingRuntime:setFacing(-1, facingMeshAngle.y)
assert(facingRuntime:update())
facingState = facingRuntime:getState('facing-arm')
assert(facingState and math.abs(facingState.center.x + 2) < 0.00001)
facingMeshAngle.z = math.pi
facingRuntime:setWorldRotationZ(math.pi)
assert(facingRuntime:update())
facingState = facingRuntime:getState('facing-arm')
assert(facingState and math.abs(facingState.center.x - 2) < 0.00001 and
    math.abs(facingState.center.y + 20) < 0.00001 and
    math.abs(facingState.angle - math.pi * 0.5) < 0.00001)
facingMeshAngle.y = math.pi * 0.5
facingRuntime:setFacing(1, facingMeshAngle.y)
assert(facingRuntime:update())
facingState = facingRuntime:getState('facing-arm')
assert(facingState and math.abs(facingState.center.x + 2) < 0.00001 and
    math.abs(facingState.center.y + 20) < 0.00001)
facingRuntime:destroy()

local function benchmarkRigPhysicsRuntime()
    local characterCount = 16
    local boneCount = 32
    local colliderCount = 24
    local cachedFrames = 60
    local changedFrames = 120
    local rig = {colliders={}}
    for index=1,colliderCount do
        local startBone = ((index - 1) % (boneCount - 1)) + 1
        rig.colliders[index] = {
            id='benchmark_collider_' .. tostring(index),
            target={kind='bone', id=startBone},
            targetEnd={kind='bone', id=startBone + 1},
            shape='cube', dimensions={x=1, y=0.5, z=0.5}, projection='xy',
            motion='kinematic', sensor=true,
            offset={x=0, y=0, z=0}, rotation={x=0, y=0, z=0, w=1},
            scale={x=1, y=1, z=1},
        }
    end

    local characters = {}
    local runtimes = {}
    for character=1,characterCount do
        local data = {time=0, poseReads=0, pose={}}
        for bone=1,boneCount do
            data.pose[bone] = {boneId=bone, globalMatrix=matrix(bone * 0.25, 0, 0)}
        end
        local mesh = {
            getSkeletalAnimationPose=function() data.poseReads=data.poseReads+1; return data.pose end,
            getSkeletalAnimationTime=function() return data.time end,
            getSkeletalAnimationAbsoluteLayerTime=function() return data.time end,
            getTotalArticulatedParts=function() return 0 end,
            getSkeletalSocketReport=function() return {} end,
            getPos=function() return {x=character * 10, y=0, z=0} end,
            getScale=function() return {x=1, y=1, z=1} end,
            getAngle=function() return {x=0, y=0, z=0} end,
        }
        characters[character] = data
        runtimes[character] = runtimeModule.new(mesh, rig)
    end

    for character=1,characterCount do assert(runtimes[character]:update()) end
    for character=1,characterCount do characters[character].poseReads=0 end
    collectgarbage('collect')

    local cachedStart = os.clock()
    for frame=1,cachedFrames do
        for character=1,characterCount do
            assert(runtimes[character]:update() == false)
        end
    end
    local cachedSeconds = os.clock() - cachedStart
    local cachedPoseReads = 0
    for character=1,characterCount do cachedPoseReads=cachedPoseReads+characters[character].poseReads end
    assert(cachedPoseReads == 0)

    local changedStart = os.clock()
    for frame=1,changedFrames do
        for character=1,characterCount do
            local data = characters[character]
            data.time = frame / 60
            local translation = math.sin(frame * 0.03 + character * 0.1) * 0.25
            for bone=1,boneCount do data.pose[bone].globalMatrix[13]=bone * 0.25 + translation end
            assert(runtimes[character]:update())
        end
    end
    local changedSeconds = os.clock() - changedStart
    local changedPoseReads = 0
    for character=1,characterCount do changedPoseReads=changedPoseReads+characters[character].poseReads end
    assert(changedPoseReads == characterCount * changedFrames)

    print(string.format(
        'rig physics benchmark: characters=%d bones=%d colliders=%d cached=%d frames %.3f ms, changed=%d frames %.3f ms (%.3f ms/frame), poseReads=%d',
        characterCount, boneCount, colliderCount, cachedFrames, cachedSeconds * 1000,
        changedFrames, changedSeconds * 1000, changedSeconds * 1000 / changedFrames, changedPoseReads))
end

benchmarkRigPhysicsRuntime()

print('rig physics runtime tests passed')
