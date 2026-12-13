--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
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

    Frame-time benchmark for MSH V11 mesh morph transition descriptors.

    Run from the repository root with:
      MBM_MORPH_TRANSITION_RUNTIME_MSH=/path/to/transition.msh \
      MBM_MORPH_TRANSITION_BENCH_COUNTS=1,2,4,8 \
        ./bin/release/linux_x86/mini-mbm --scene src/test-lib/mesh_morph_transition_runtime_benchmark.lua \
        --disable_select_monitor --nosplash -w 1400 -h 900

    Output reports total frame time/FPS, not separate CPU and GPU timings. VmRSS is sampled from
    /proc/self/status; run with one selected count for an isolated process-memory measurement.
]]--

package.path = 'modules/?.lua;' .. package.path

local Runtime = require 'mesh_morph_transition_runtime'
local instances = {}
local runtimePath
local directoryPath
local assetBytes = 0
local counts = {}
local countIndex = 1
local phaseIndex = 1
local warmupSeconds = math.max(tonumber(os.getenv('MBM_MORPH_TRANSITION_BENCH_WARMUP')) or 1.5, 0)
local sampleSeconds = math.max(tonumber(os.getenv('MBM_MORPH_TRANSITION_BENCH_SECONDS')) or 4, 0.5)
local activeBounds
local caseStart = 0
local setupMilliseconds = 0
local setupCpuMilliseconds = 0
local samples = {}
local sampling = false
local failed = false
local handoffMilliseconds = 0
local sampledPeakRssKiB = 0

local phases = {
    {name = 'source', progress = 0},
    {name = 'forward_morph', progress = 0.25},
    {name = 'carrier_handoff', progress = 0.5},
    {name = 'reverse_morph', progress = 0.75},
    {name = 'destination', progress = 1}
}

local function normalize(path)
    return path:gsub('\\', '/')
end

local function pathDirectory(path)
    return normalize(path):match('^(.*)/[^/]*$') or '.'
end

local function resolveAssetPath(path)
    if not path or path == '' then return '' end
    local normalized = normalize(path)
    if normalized:sub(1, 1) == '/' or normalized:match('^%a:/') then
        return mbm.getFullPath(normalized) or normalized
    end
    local relativeToDescriptor = directoryPath .. '/' .. normalized
    return mbm.getFullPath(relativeToDescriptor) or relativeToDescriptor
end

local function fileSize(path)
    if not path or path == '' or path:sub(1, 1) == '#' then return nil end
    local normalized = normalize(path)
    local candidates = {resolveAssetPath(normalized)}
    if normalized:sub(1, 1) == '/' or normalized:match('^%a:/') then
        local basename = normalized:match('[^/]+$')
        if basename then candidates[#candidates + 1] = directoryPath .. '/' .. basename end
    end
    for _, candidate in ipairs(candidates) do
        local file = io.open(candidate, 'rb')
        if file then
            local size = file:seek('end') or 0
            file:close()
            return candidate, size
        end
    end
    return nil
end

local function addPackageAsset(path, packageAssets)
    local full, size = fileSize(path)
    if full then
        packageAssets[full] = size
    elseif path and path ~= '' and path:sub(1, 1) ~= '#' then
        print('MORPH_BENCH_MISSING_ASSET,' .. normalize(path))
    end
end

local function scanMeshTextures(path, role, packageAssets)
    local inspector = meshDebug:new()
    if not inspector:load(path) then
        print('MORPH_BENCH_MESH_SCAN_FAILED,' .. normalize(path))
        return 0, 0
    end
    local materialSlots = {'normal', 'specular', 'emissive', 'mask'}
    local vertices = 0
    for frame = 1, inspector:getTotalFrame() do
        for subset = 1, inspector:getTotalSubset(frame) do
            if frame == 1 then vertices = vertices + inspector:getTotalVertex(frame, subset) end
            addPackageAsset(inspector:getTexture(frame, subset), packageAssets)
            for _, slot in ipairs(materialSlots) do
                addPackageAsset(inspector:getMaterialTexture(frame, subset, slot), packageAssets)
            end
        end
    end
    local morphTargets = inspector:getTotalMorphTargets()
    print(string.format('MORPH_BENCH_ASSET,%s,%d,%d,%s', role, vertices,
        morphTargets, normalize(path)))
    return vertices, morphTargets
end

local function getBounds(path)
    local inspection = meshDebug:new()
    if not inspection:load(path) or inspection:getTotalFrame() < 1 then
        return nil, 'Could not read source mesh bounds.'
    end
    local bounds = {minX = math.huge, minY = math.huge, minZ = math.huge,
        maxX = -math.huge, maxY = -math.huge, maxZ = -math.huge}
    local total = 0
    for subset = 1, inspection:getTotalSubset(1) do
        for vertex = 1, inspection:getTotalVertex(1, subset) do
            local point = inspection:getVertex(1, subset, vertex)
            if point and point.x and point.y and point.z then
                bounds.minX, bounds.maxX = math.min(bounds.minX, point.x), math.max(bounds.maxX, point.x)
                bounds.minY, bounds.maxY = math.min(bounds.minY, point.y), math.max(bounds.maxY, point.y)
                bounds.minZ, bounds.maxZ = math.min(bounds.minZ, point.z), math.max(bounds.maxZ, point.z)
                total = total + 1
            end
        end
    end
    if total == 0 then return nil, 'Source mesh has no readable vertices.' end
    bounds.centerX = (bounds.minX + bounds.maxX) * 0.5
    bounds.centerY = (bounds.minY + bounds.maxY) * 0.5
    bounds.centerZ = (bounds.minZ + bounds.maxZ) * 0.5
    bounds.width = bounds.maxX - bounds.minX
    bounds.height = bounds.maxY - bounds.minY
    bounds.depth = bounds.maxZ - bounds.minZ
    return bounds
end

local function configureCounts()
    local configured = os.getenv('MBM_MORPH_TRANSITION_BENCH_COUNTS') or '1,2,4,8'
    for token in configured:gmatch('[^,]+') do
        local value = tonumber(token:match('^%s*(.-)%s*$'))
        if value and value >= 1 and value <= 32 and value % 1 == 0 then
            counts[#counts + 1] = value
        end
    end
    assert(#counts > 0, 'Set benchmark counts, for example 1,2,4,8.')
end

local function positionInstances(bounds)
    local count = #instances
    local columns = math.ceil(math.sqrt(count))
    local rows = math.ceil(count / columns)
    local spacing = math.max(bounds.width, bounds.height, bounds.depth, 1) * 1.3
    for index, controller in ipairs(instances) do
        local zeroIndex = index - 1
        local column = zeroIndex % columns
        local row = math.floor(zeroIndex / columns)
        local offsetX = (column - (columns - 1) * 0.5) * spacing
        local offsetY = ((rows - 1) * 0.5 - row) * spacing
        controller.source:setPos(offsetX, offsetY, 0)
    end

    local groupWidth = (columns - 1) * spacing + bounds.width
    local groupHeight = (rows - 1) * spacing + bounds.height
    local diagonal = math.sqrt(groupWidth * groupWidth + groupHeight * groupHeight +
        bounds.depth * bounds.depth)
    local distance = math.max(diagonal * 1.8, 0.5)
    local azimuth, elevation = 0.3, 0.3
    local camera = mbm.getCamera('3d')
    camera:setPos(bounds.centerX + distance * math.cos(elevation) * math.sin(azimuth),
        bounds.centerY + distance * math.sin(elevation),
        bounds.centerZ + distance * math.cos(elevation) * math.cos(azimuth))
    camera:setFocus(bounds.centerX, bounds.centerY, bounds.centerZ)
    camera:setNear(math.max(distance * 0.001, 0.01))
    camera:setFar(math.max(distance * 20, 100))
end

local function releaseInstances()
    for _, controller in ipairs(instances) do
        if controller then controller:destroy() end
    end
    instances = {}
    collectgarbage('collect')
end

local function loadCount(bounds, count)
    releaseInstances()
    sampledPeakRssKiB = 0
    local startedWall = mbm.getTimeRun()
    local startedCpu = os.clock()
    for index = 1, count do
        local controller, err = Runtime.new(runtimePath, '3d', {autoUpdate = false})
        assert(controller, err)
        instances[#instances + 1] = controller
    end
    setupMilliseconds = (mbm.getTimeRun() - startedWall) * 1000
    setupCpuMilliseconds = (os.clock() - startedCpu) * 1000
    positionInstances(bounds)

    local startedHandoffCpu = os.clock()
    for _, controller in ipairs(instances) do
        local ok, err = controller:seek(0.49, true)
        assert(ok, err)
        if controller.animateClips then
            ok, err = controller:resume()
            assert(ok, err)
            ok, err = controller:update(controller.duration * 0.02)
        else
            ok, err = controller:setProgress(0.51)
        end
        assert(ok, err)
    end
    handoffMilliseconds = (os.clock() - startedHandoffCpu) * 1000
    print(string.format('MORPH_BENCH_SETUP,%d,%.3f,%.3f,%.3f,%d',
        count, setupMilliseconds, setupCpuMilliseconds, handoffMilliseconds, assetBytes))
end

local function preparePhase()
    local phase = phases[phaseIndex]
    for _, controller in ipairs(instances) do
        local ok, err = controller:seek(phase.progress, true)
        assert(ok, err)
        if controller.animateClips then
            local active = controller:getActiveMesh()
            assert(active and active:resumeSkeletalAnimation(),
                'Could not resume the active skeletal clip for benchmark phase ' .. phase.name)
        end
    end
    samples = {}
    sampling = false
    caseStart = mbm.getTimeRun()
    print(string.format('MORPH_BENCH_BEGIN,count=%d,phase=%s,progress=%.3f,warmup_s=%.1f,sample_s=%.1f',
        #instances, phase.name, phase.progress, warmupSeconds, sampleSeconds))
end

local function percentile95(values)
    local ordered = {}
    for index, value in ipairs(values) do ordered[index] = value end
    table.sort(ordered)
    return ordered[math.max(1, math.ceil(#ordered * 0.95))]
end

local function sampleProcessRss()
    local file = io.open('/proc/self/status', 'r')
    if not file then return end
    for line in file:lines() do
        local kilobytes = tonumber(line:match('^VmRSS:%s+(%d+)'))
        if kilobytes then
            sampledPeakRssKiB = math.max(sampledPeakRssKiB, kilobytes)
            break
        end
    end
    file:close()
end

local function finishPhase()
    if #samples == 0 then
        print('MORPH_BENCH_SKIP,no_frame_samples')
    else
        local total = 0
        for _, value in ipairs(samples) do total = total + value end
        local average = total / #samples
        local p95 = percentile95(samples)
        local phase = phases[phaseIndex]
        sampleProcessRss()
        print(string.format('MORPH_BENCH_RESULT,%d,%s,%.3f,%s,%d,%.3f,%.3f,%.2f,%.3f,%.3f,%.3f,%d,%d',
            #instances, phase.name, phase.progress, instances[1].animateClips and 'on' or 'off',
            #samples, average * 1000, p95 * 1000, average > 0 and 1 / average or 0,
            setupMilliseconds, setupCpuMilliseconds, handoffMilliseconds, assetBytes, sampledPeakRssKiB))
    end

    phaseIndex = phaseIndex + 1
    if phaseIndex > #phases then
        phaseIndex = 1
        countIndex = countIndex + 1
        if countIndex > #counts then
            print('MORPH_BENCH_COMPLETE')
            releaseInstances()
            mbm.quit()
            return
        end
        loadCount(activeBounds, counts[countIndex])
    end
    preparePhase()
end

function onInitScene()
    local ok, err = xpcall(function()
        runtimePath = os.getenv('MBM_MORPH_TRANSITION_RUNTIME_MSH')
        assert(runtimePath and runtimePath ~= '',
            'Set MBM_MORPH_TRANSITION_RUNTIME_MSH to the exported runtime MSH path.')
        runtimePath = normalize(runtimePath)
        directoryPath = pathDirectory(runtimePath)
        mbm.addPath(directoryPath)
        configureCounts()

        activeBounds = assert(getBounds(runtimePath))
        local descriptorMesh = meshDebug:new()
        assert(descriptorMesh:load(runtimePath), 'Could not load runtime descriptor for package sizing.')
        local info = assert(descriptorMesh:getMorphTransitionInfo(), 'Runtime descriptor is missing section 52.')
        local meshPaths = {
            {role = 'source', path = runtimePath},
            {role = 'forward', path = resolveAssetPath(info.forwardCarrierPath)},
            {role = 'reverse', path = resolveAssetPath(info.reverseCarrierPath)},
            {role = 'destination', path = resolveAssetPath(info.destinationPath)}
        }
        local packageAssets = {}
        print('MORPH_BENCH_ASSET_COLUMNS,role,frame1_vertices,morph_targets,path')
        for _, asset in ipairs(meshPaths) do
            addPackageAsset(asset.path, packageAssets)
            scanMeshTextures(asset.path, asset.role, packageAssets)
        end
        addPackageAsset(resolveAssetPath(info.forwardTextureAtlasPath), packageAssets)
        addPackageAsset(resolveAssetPath(info.reverseTextureAtlasPath), packageAssets)
        for _, size in pairs(packageAssets) do assetBytes = assetBytes + size end
        descriptorMesh = nil
        collectgarbage('collect')

        print('MORPH_BENCH_SETUP_COLUMNS,count,load_wall_ms,load_cpu_ms,handoff_cpu_ms_total,package_bytes')
        print('MORPH_BENCH_RESULT_COLUMNS,count,phase,progress,clips,frames,avg_frame_ms,p95_frame_ms,fps,load_wall_ms,load_cpu_ms,handoff_cpu_ms_total,package_bytes,sampled_peak_rss_kib')
        loadCount(activeBounds, counts[countIndex])
        preparePhase()
    end, debug.traceback)
    if not ok then
        failed = true
        print('MORPH_BENCH_FAIL: ' .. tostring(err))
        releaseInstances()
        mbm.quit()
    end
end

function onLoop(delta)
    if failed or #instances == 0 then return end
    local elapsed = mbm.getTimeRun() - caseStart
    if not sampling and elapsed >= warmupSeconds then
        sampling = true
        caseStart = mbm.getTimeRun()
        samples = {}
    elseif sampling then
        if type(delta) == 'number' and delta > 0 then samples[#samples + 1] = delta end
        if mbm.getTimeRun() - caseStart >= sampleSeconds then finishPhase() end
    end
end

function onEndScene()
    releaseInstances()
end
