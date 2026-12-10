--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2020      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

   Sprite Maker Editor

   This is a script based on mbm engine.

   Sprite Maker meant to make animations based on image(s).

   More info at: https://mbm-documentation.readthedocs.io/en/latest/editors.html#sprite-maker

]]--

tImGui        =     require "ImGui"
tUtil         =     require "editor_utils"
tSpriterScml  =     require "spriter_scml_wrapper"
tRenderBoundsSave = require "render_bounds_save"


function onInitScene()
    
    tWindowsTitle        = {title_image_selector    = "title_image_selector",
                            title_add_frame         = "title_add_frame",
                            title_frame_edit        = "title_frame_edit",
                            title_frame_list        = "title_frame_list",
                            title_frame_preview     = "title_frame_preview",
                            title_frame_bulk_ops    = "title_frame_bulk_ops",
                            title_animation         = "title_animation",
                            title_edit_physics      = "title_edit_physics",
                            title_advanced_options  = "title_advanced_options"}

    camera2d		     = mbm.getCamera("2d")
    tLineSprite          = line:new("2dw",0,0)
    tLineCenterX         = line:new("2dw",0,0,50)
    tLineCenterY         = line:new("2dw",0,0,50)
    tLineCenterX:add({-9999999,0, 9999999,0})
    tLineCenterY:add({0,-9999999, 0,9999999})
    tLineSprite:add({0,-9999999, 0,9999999})
    tLineSprite:setColor(0,0,0)
    tLineSprite.visible = false
    tLineCenterX:setColor(1,0,0)
    tLineCenterY:setColor(0,1,0)
    bCollapseAllBut      = nil
    sLastSpriteOpenned   = ''
    sLastTextureOpenned  = ''
    sLastEditorFileName  = ''
    bTextureViewOpened   = false
    bShowAnimationEdit   = false
    bShowEditPhysics     = false
    bShowFrameBulkOps    = false
    iNumNickName         = 0
    keyControlPressed    = false
    tPreviewFrameColor   = {r=1,g=1,b=1,a=1}
    iStep_zoom           = 10
    tTexturesToEditor    = {}
    tUtil.sMessageOverlay= 'Welcome to Sprite Maker!\n\nFirst add an image from menu!'

    bShowAdvancedOptions = false

    tSaveBinaryOptions = {
                            tModeDrawList        = {'TRIANGLES','TRIANGLE_STRIP','TRIANGLE_FAN','LINES','LINE_LOOP','LINE_STRIP','POINTS'},
                            tCullFaceList        = {'FRONT', 'BACK', 'FRONT_AND_BACK'},
                            tFrontFaceList       = {'CW', 'CCW'},
                            indexFrontFace       = 1,
                            indexModeDraw        = 1,
                            indexCullFace        = 2,
                            stride               = 2,
                            indexStride          = 1} 
    tRenderBoundsSaveOptions = {calculateRenderBoundsOnSave = false}

    tFrameAddOptions     =  {iIndexPrimitiveType = 1, 
                            iNumElements = 2,
                            bShowAddFrame = false,
                            bShowFramePreview = false,
                            iMinNumElements = 1, 
                            iMaxNumElements = 999,
                            iNumLines = 1,
                            iNumColumn = 1,
                            iMarginX = 0,
                            iMarginY = 0,
                            iSpacingx = 0,
                            iSpacingy = 0,
                            bEditVertex = false,
                            iSizeFrameWidth = 100,
                            iSizeFrameHeight = 100,
                            iRatioSelection  = 1,
                            iSortBySelection = 1,
                            tFramesEnableSpriteSheet = {},
                            iFramesEnableSpriteSheetHover = 0,
                            bInvertUFrameOptions = false,
                            bInvertVFrameOptions = false,
                            tSelectedTexture = nil,
                            tShapeEdit = nil, --edit vertex
                            bAddAsSubset=false,
                            iIndexSelectedNode = 0}

    tFrameList           = {}

    tFrameBulkOptions    = {iFrameStart = 1,
                            iFrameStop = 1,
                            iOperation = 1,
                            tOperations = {'duplicate','transform_existing','resize','centralize','offset'},
                            bIncludeSubsets = true,
                            bInvertU = false,
                            bInvertV = false,
                            bMirrorX = false,
                            bMirrorY = false,
                            bCentralizeOnDuplicate = false,
                            bCopyAnimationsOnDuplicate = false,
                            bCommitUvAsReset = false,
                            iResizeMode = 1,
                            tResizeModes = {'set_size','scale'},
                            fWidth = 100,
                            fHeight = 100,
                            fScaleX = 1,
                            fScaleY = 1,
                            fOffsetX = 0,
                            fOffsetY = 0,
                            bKeepRatio = false,
                            iRatioDriver = 1,
                            bDebugDiagnostics = false,
                            bDebugPreviewVerbose = false,
                            sLastResult = nil}

    tFrameBulkOptions.resetRange = function(self)
        local total = #tFrameList
        self.iFrameStart = 1
        self.iFrameStop = total
        if total > 0 and
           tAnimationOptions and
           tAnimationOptions.iFrameStart and
           tAnimationOptions.iFrameStop and
           tAnimationOptions.iFrameStart >= 1 and
           tAnimationOptions.iFrameStop <= total and
           tAnimationOptions.iFrameStart <= tAnimationOptions.iFrameStop and
           tAnimationOptions.iFrameStart < tAnimationOptions.iFrameStop then
            self.iFrameStart = tAnimationOptions.iFrameStart
            self.iFrameStop = tAnimationOptions.iFrameStop
        end
    end

    tFrameBulkOptions.reset = function(self)
        self:resetRange()
        self.iOperation = 1
        self.bIncludeSubsets = true
        self.bInvertU = false
        self.bInvertV = false
        self.bMirrorX = false
        self.bMirrorY = false
        self.bCentralizeOnDuplicate = false
        self.bCopyAnimationsOnDuplicate = false
        self.bCommitUvAsReset = false
        self.iResizeMode = 1
        self.fWidth = 100
        self.fHeight = 100
        self.fScaleX = 1
        self.fScaleY = 1
        self.fOffsetX = 0
        self.fOffsetY = 0
        self.bKeepRatio = false
        self.iRatioDriver = 1
        self.bDebugDiagnostics = self.bDebugDiagnostics == true
        self.bDebugPreviewVerbose = self.bDebugPreviewVerbose == true
        self.sLastResult = nil
    end

    tAnimationList       = {}

    tPhysicsOptions      = {
                            iIndexPrimitiveType = 1,
                            tScalePhysics       = {sx = 1, sy = 1},
                            tLinesPhysics       = {}
                            }

    tPhysicsOptions.reset = function(self)
        self.iIndexPrimitiveType = 1
    end

    tFrameAddOptions.reset = function(self)
        self.tSelectedTexture     = nil
        self.iIndexPrimitiveType  = 1
        self.iNumElements         = 2
        self.iMinNumElements      = 2
        self.bShowAddFrame        = false
        self.bValidFrameSelected  = false
        self.bShowFramePreview    = false
        self.bAddAsSubset         = false
        self.iIndexSelectedNode   = 0
        self.iNumLines            = 1
        self.iNumColumn           = 1
        self.iMarginX             = 0
        self.iMarginY             = 0
        self.iSpacingx            = 0
        self.iSpacingy            = 0
        self.iSizeFrameWidth      = 100
        self.iSizeFrameHeight     = 100
        self.iRatioSelection      = 1
        self.bInvertUFrameOptions  = false
        self.bInvertVFrameOptions  = false
        self.bEditVertex          = false
        self.tShapeEdit           = nil
        self.tFramesEnableSpriteSheet = {}
        self.iFramesEnableSpriteSheetHover = 0
    end

    tAnimationOptions = {   iFrameStart         = 1,
                            iFrameStop          = 1,
                            tUvZoom             = {uv0 = {x=0,y=1},uv1 = {x=1,y=0}},
                            iTypeAnim           = 3,
                            tRenders            = {},
                            tShapeAnimations    = {},
                            tScaleAnim          = {sx = 1, sy = 1},
                            iCurrentFrame       = 1,
                            bDirectionGrowing   = true,
                            iTimeAnimSimulation = 0,
                            fTimeFrame          = 0.3,
                            tDynamicAnims       = {},
                            tPreviewDebugHashes = {},
                            iPreviewGeneration  = 0,
                            sNameAnim           = 'No name',
                            tAnimTypes          = {'PAUSED','GROWING','GROWING_LOOP', 'DECREASING', 'DECREASING_LOOP', 'RECURSIVE', 'RECURSIVE_LOOP'}
                        }
                            

    tAnimationOptions.reset = function (self)
        self.iFrameStart         = 1
        self.iFrameStop          = 1
        self.iCurrentFrame       = 1
        self.bDirectionGrowing   = true
        self.iTimeAnimSimulation = 0
        self.iTypeAnim           = 3
        self.fTimeFrame          = 0.3
        self.sNameAnim           = 'No name'
        for k,v in pairs(self.tRenders) do
            v:clear()
        end
        self:disableTextureAnimations()
    end

    tAnimationOptions.disableTextureAnimations = function(self)
        for k,v in pairs(self.tShapeAnimations) do
            v.visible = false
        end
        for k,v in pairs(self.tDynamicAnims) do
            v.visible = false
        end
        
    end

    tAnimationOptions.updateAnimation = function (self,delta)
        self.iTimeAnimSimulation = self.iTimeAnimSimulation + delta
        if self.iTimeAnimSimulation >= self.fTimeFrame then
            self.iTimeAnimSimulation = 0
            if self.tAnimTypes[self.iTypeAnim] == 'PAUSED' then
                self.iCurrentFrame = self.iFrameStart
            elseif self.tAnimTypes[self.iTypeAnim] == 'GROWING' then
                self.iCurrentFrame = self.iCurrentFrame + 1
                if self.iCurrentFrame > self.iFrameStop then
                    self.iCurrentFrame = self.iFrameStop
                end
            elseif self.tAnimTypes[self.iTypeAnim] == 'GROWING_LOOP' then
                self.iCurrentFrame = self.iCurrentFrame + 1
                if self.iCurrentFrame > self.iFrameStop then
                    self.iCurrentFrame = self.iFrameStart
                end
            elseif self.tAnimTypes[self.iTypeAnim] == 'DECREASING' then
                self.iCurrentFrame = self.iCurrentFrame - 1
                if self.iCurrentFrame < self.iFrameStart then
                    self.iCurrentFrame = self.iFrameStart
                end
            elseif self.tAnimTypes[self.iTypeAnim] == 'DECREASING_LOOP' then
                self.iCurrentFrame = self.iCurrentFrame - 1
                if self.iCurrentFrame < self.iFrameStart then
                    self.iCurrentFrame = self.iFrameStop
                end
            elseif self.tAnimTypes[self.iTypeAnim] == 'RECURSIVE' then
                if self.bDirectionGrowing then
                    self.iCurrentFrame = self.iCurrentFrame + 1
                    if self.iCurrentFrame > self.iFrameStop then
                        self.iCurrentFrame = self.iFrameStop - 1
                        if self.iCurrentFrame < self.iFrameStart then
                            self.iCurrentFrame = self.iFrameStart
                        end
                        self.bDirectionGrowing = false
                    end
                else
                    self.iCurrentFrame = self.iCurrentFrame - 1
                    if self.iCurrentFrame < self.iFrameStart then
                        self.iCurrentFrame = self.iFrameStart
                    end
                end
            elseif self.tAnimTypes[self.iTypeAnim] == 'RECURSIVE_LOOP' then
                if self.bDirectionGrowing then
                    self.iCurrentFrame = self.iCurrentFrame + 1
                    if self.iCurrentFrame > self.iFrameStop then
                        self.iCurrentFrame = self.iFrameStop - 1
                        if self.iCurrentFrame < self.iFrameStart then
                            self.iCurrentFrame = self.iFrameStart
                        end
                        self.bDirectionGrowing = false
                    end
                else
                    self.iCurrentFrame = self.iCurrentFrame - 1
                    if self.iCurrentFrame < self.iFrameStart then
                        self.bDirectionGrowing = true
                        self.iCurrentFrame = self.iFrameStart + 1
                        if self.iCurrentFrame > self.iFrameStop then
                            self.iCurrentFrame = self.iFrameStart
                        end
                    end
                end
            end
        end
        return self.iCurrentFrame
    end

    
    tAnimationOptions.restartAnim = function (self)
        
        if self.tAnimTypes[self.iTypeAnim] == 'PAUSED' then
            self.iCurrentFrame       = self.iFrameStart
        elseif self.tAnimTypes[self.iTypeAnim] == 'GROWING' then
            self.iCurrentFrame       = self.iFrameStart
        elseif self.tAnimTypes[self.iTypeAnim] == 'GROWING_LOOP' then
            self.iCurrentFrame       = self.iFrameStart
        elseif self.tAnimTypes[self.iTypeAnim] == 'DECREASING' then
            self.iCurrentFrame       = self.iFrameStop
        elseif self.tAnimTypes[self.iTypeAnim] == 'DECREASING_LOOP' then
            self.iCurrentFrame       = self.iFrameStop
        elseif self.tAnimTypes[self.iTypeAnim] == 'RECURSIVE' then
            self.iCurrentFrame       = self.iFrameStart
        elseif self.tAnimTypes[self.iTypeAnim] == 'RECURSIVE_LOOP' then
            self.iCurrentFrame       = self.iFrameStart
        end

        self.bDirectionGrowing   = true
        self.iTimeAnimSimulation = 0
    end
    
    local sTextureFileName = tUtil.createAlphaPattern(1024,768,32,{r=240,g=240,b=240},{r=125,g=125,b=125})
    if sTextureFileName ~= nil then
        local iW, iH      = mbm.getSizeScreen()
        tex_alpha_pattern  = texture:new('2dw')
        tex_alpha_pattern:load(sTextureFileName)
        tex_alpha_pattern:setSize(iW, iH)
        tex_alpha_pattern.z       = 99
        tex_alpha_pattern.visible = false
     else
        print('Could not create the alpha pattern!')
     end

     bEnableMoveWorld = false

     tPivotShape = shape:new('2dw')
     tPivotShape:create('circle',20,20)
     tPivotShape:setColor(1,1,0.5,1)
     tPivotShape.visible = false

     tUVShape = shape:new('2dw')
     tUVShape:create('circle',10,10)
     tUVShape:setColor(1,0,1,1)
     tUVShape.visible = false

     tUvLine = line:new('2dw')
     tUvLine.visible = false
     tUvLine:setColor(1,0,1,1)
end

function hasTextureSelected(tTexturesIn)
    for i=1, #tTexturesIn do
        if tTexturesIn[i].isSelected then
            return true
        end
    end
    return false
end

function getSelectedTexturesFromImageSelector(tTexturesIn)
    local tSelected = {}
    for i=1, #tTexturesIn do
        if tTexturesIn[i].isSelected then
            table.insert(tSelected,tTexturesIn[i])
        end
    end
    return tSelected
end

function onNewSprite()
    -- Cached targets must attach the new shapes even when frame sizes are unchanged.
    for _, target in pairs(tAnimationOptions.tDynamicAnims) do
        target:clear()
        target.bFrameObjectsPrepared = false
    end
    for i=1, #tFrameList do
        local tFrame = tFrameList[i]
        tFrame.tShape:destroy()
        for j=1, #tFrame.tSubsetList do
            local tSubset = tFrame.tSubsetList[j]
            tSubset.tShape:destroy()
        end
    end
    tFrameList = {}
    tTexturesToEditor    = {}
    tAnimationList = {}
    camera2d:setPos(0,0)
    tFrameAddOptions:reset()
    tAnimationOptions:reset()
    tPivotShape.visible = false
    tex_alpha_pattern.visible = false
    bEnableMoveWorld = false
    tUVShape.visible = false
    tUvLine.visible = false
    bShowAddFrameOnceWhenSelectedTexture = nil
    tFrameAddOptions.bShowAddFrame = false
    bShowFrameList = false
    bShowFrameEdit = false
    bShowFrameBulkOps = false
    tFrameAddOptions.bShowFramePreview = false
    bShowAnimationEdit = false
    closePhysicsWindow()
    bTextureViewOpened = false
    tLineSprite.visible = false

    tSaveBinaryOptions.indexFrontFace       = 1
    tSaveBinaryOptions.indexModeDraw        = 1
    tSaveBinaryOptions.indexCullFace        = 2
    tSaveBinaryOptions.stride               = 2
    tSaveBinaryOptions.indexStride          = 1
    tFrameBulkOptions:reset()
end

function onSaveUserData(name,value,tOut,saved)
    if name:match('tFrameList.*tShape') then
        --print('info',name)
        table.insert(tOut,name .. ' = shape:new(\'2dw\')')
        table.insert(tOut,name .. '.bFirstRender =  true')
        local vertex            = name .. '.vertex'
        local index_read_only   = name .. '.index_read_only'
        local uv                = name .. '.uv'
        local uv_bkp            = name .. '.uv_bkp'
        local index_buffer_edit = name .. '.index_buffer_edit'
        
        tUtil.save(uv,                 value.uv,                tOut, onSaveUserData, saved)
        tUtil.save(uv_bkp,             value.uv_bkp,            tOut, onSaveUserData, saved)
        tUtil.save(vertex,             value.vertex,            tOut, onSaveUserData, saved)
        tUtil.save(index_read_only,    value.index_read_only,   tOut, onSaveUserData, saved)
        tUtil.save(index_buffer_edit,  value.index_buffer_edit, tOut, onSaveUserData, saved)
        if value.normal then
            local normal = name .. '.normal'
            tUtil.save(normal,         value.normal,            tOut, onSaveUserData, saved)
        end
        
        if value.drawMode then
            tUtil.save(name .. '.drawMode', value.drawMode, tOut, onSaveUserData, saved)
        end
        local mode = value.drawMode or {}
        table.insert(tOut,string.format('%s:createDynamicIndexed(rawVertex(%s),%s,rawUv(%s),getUniqueNickName(),%q,%q,%q)',
            name,vertex,index_read_only,uv,mode.modeDraw or 'TRIANGLES',mode.modeCullFace or 'BACK',mode.modeFrontFace or 'CW'))
        local s,e                  = name:match('^().*%]%[()')
        local tFrameListAtIndex    = name:sub(s,e)
        local sCommand             = string.format('return %stTexture"]["file_name"]', tFrameListAtIndex ) -- return tFrameList[1]["tTexture"]["file_name"]
        local sTextureNameCommand  = load(sCommand)

        if value.tVertexEdited then
            local tVertexEdited       = name .. '.tVertexEdited'
            tUtil.save(tVertexEdited, value.tVertexEdited,              tOut, onSaveUserData, saved)
        end

        table.insert(tOut,string.format('%s:setTexture(%q)', name,sTextureNameCommand()))
        table.insert(tOut,string.format('%s:onRender(onRenderShape)',name))
    elseif name:match('tTexturesToEditor%[%d+%]%["id"%]') or 
           name:match('tFrameList%[%d+%]%["tTexture"%]%["id"%]') or
           name:match('tFrameList%[%d+%]%["tSubsetList"%]%[%d+%]%["tTexture"%]%["id"%]') then
        -- Recreate texture userdata from its file name
        local baseName = name:match('^(.*)%["id"%]$')
        local getter = load(string.format('return %s["file_name"]', baseName))
        if getter then
            local fileName = getter()
            if fileName then
                table.insert(tOut,string.format('%s = mbm.loadTexture(%q)', name, fileName))
            else
                print('warn', 'Could not resolve texture file name', name)
            end
        else
            print('warn', 'Could not resolve texture loader', name)
        end
    else
        print('warn', 'Userdata not expected',name)
    end
end

local tMaterialTextureSlotNames = {'normal', 'specular', 'emissive', 'mask'}

local function cloneMaterialTextureSlots(tSlots)
    local tOut = {}
    if type(tSlots) ~= 'table' then
        return tOut
    end
    for k, v in pairs(tSlots) do
        tOut[k] = v
    end
    return tOut
end

local function getMaterialTextureSlotsFromMesh(tMesh, indexFrame, indexSubset)
    local tSlots = {}
    for _, slotName in ipairs(tMaterialTextureSlotNames) do
        local ok, textureName = pcall(function()
            return tMesh:getMaterialTexture(indexFrame, indexSubset, slotName)
        end)
        if ok and type(textureName) == 'string' and textureName ~= '' then
            tSlots[slotName] = textureName
        end
    end
    return tSlots
end

local function applyMaterialTextureSlotsToMesh(tMesh, indexFrame, indexSubset, tSlots)
    if type(tSlots) ~= 'table' then
        return true
    end
    for _, slotName in ipairs(tMaterialTextureSlotNames) do
        local textureName = tSlots[slotName]
        if type(textureName) == 'string' and textureName ~= '' then
            local ok = tMesh:setMaterialTexture(indexFrame, indexSubset, slotName, textureName)
            if not ok then
                return false
            end
        end
    end
    return true
end

local function framePartHas3dData(tPart)
    if not tPart or not tPart.tShape then
        return false, false
    end
    local hasZ = false
    local hasNormal = false
    local tVertex = tPart.tShape.vertex or {}
    for i = 1, #tVertex do
        if tVertex[i].z and math.abs(tVertex[i].z) > 0.000001 then
            hasZ = true
            break
        end
    end
    local tNormal = tPart.tShape.normal or {}
    for i = 1, #tNormal do
        local n = tNormal[i]
        if n and (math.abs(n.x or 0) > 0.000001 or math.abs(n.y or 0) > 0.000001 or math.abs(n.z or 0) > 0.000001) then
            hasNormal = true
            break
        end
    end
    return hasZ, hasNormal
end

local function spriteFrameDataNeedsStride3()
    local hasAnyZ = false
    local hasAnyNormal = false
    for i = 1, #tFrameList do
        local tFrame = tFrameList[i]
        local hasZ, hasNormal = framePartHas3dData(tFrame)
        hasAnyZ = hasAnyZ or hasZ
        hasAnyNormal = hasAnyNormal or hasNormal
        for j = 1, #tFrame.tSubsetList do
            hasZ, hasNormal = framePartHas3dData(tFrame.tSubsetList[j])
            hasAnyZ = hasAnyZ or hasZ
            hasAnyNormal = hasAnyNormal or hasNormal
        end
    end
    return hasAnyZ or hasAnyNormal, hasAnyNormal
end

local function syncSaveBinaryStrideFromCurrentFrames()
    local needsStride3 = spriteFrameDataNeedsStride3()
    if needsStride3 then
        tSaveBinaryOptions.stride = 3
        tSaveBinaryOptions.indexStride = 2
    end
end

function onSaveEditionSprite(sFileName)

    local fp = io.open(sFileName,"w")
    if fp then
        local tLinesEditor = {}
        tUtil.save('tTexturesToEditor',tTexturesToEditor,  tLinesEditor,  onSaveUserData)
        for i =1, #tLinesEditor do
            local sLine = tLinesEditor[i]
            local s,e   = sLine:match('^()tTexturesToEditor%[%d+()%]%["id"%]') -- replace id for loadTexture in runtime
            if s and e then
                local sIdTexture           = sLine:sub(s,e)
                local sCommand             = string.format('return %s["file_name"]', sIdTexture ) -- return tTexturesToEditor[1]["file_name"]
                local sTextureNameCommand  = load(sCommand)
                tLinesEditor[i]            = string.format('%s["id"] = mbm.loadTexture(%q)',sIdTexture,sTextureNameCommand())
            end
        end

        local tLinesFrameList = {}
        tUtil.save('tFrameList',       tFrameList,         tLinesFrameList,  onSaveUserData)
        for i =1, #tLinesFrameList do
            local sLine = tLinesFrameList[i]
            local s,e   = sLine:match('^()tFrameList%[%d+%]%["tTexture"()%]%["id"%]') -- replace id for loadTexture in runtime
            if not s then
                s,e = sLine:match('^()tFrameList%[%d+%]%["tSubsetList"%]%[%d+%]%["tTexture"()%]%["id"%]') -- replace subset id for loadTexture in runtime
            end
            if s and e then
                local sIdTexture           = sLine:sub(s,e)
                local sCommand             = string.format('return %s["file_name"]', sIdTexture ) -- return tTexturesToEditor[1]["file_name"]
                local sTextureNameCommand  = load(sCommand)
                tLinesFrameList[i]         = string.format('%s["id"] = mbm.loadTexture(%q)',sIdTexture,sTextureNameCommand())
            end
        end
        
        local tLinesAnimationList = {}
        tUtil.save('tAnimationList',       tAnimationList,         tLinesAnimationList,  onSaveUserData)

        local tLinesSaveBinaryOptions = {}
        tUtil.save('tSaveBinaryOptions',   tSaveBinaryOptions,     tLinesSaveBinaryOptions, onSaveUserData)

        local tLinestPreviewFrameColor = {}
        tUtil.save('tPreviewFrameColor',   tPreviewFrameColor,     tLinestPreviewFrameColor,  onSaveUserData)
        
local sUtilEditor = [[
-- Generated Using Sprite Maker Version 2.0 + mbm engine
-- https://mbm-documentation.readthedocs.io/en/latest/editors.html#sprite-maker

local function rawVertex(vertex)
    local tVertex = {}
    for i=1, #vertex do
        table.insert(tVertex,vertex[i].x)
        table.insert(tVertex,vertex[i].y)
    end
    return tVertex
end

local function rawUv(uv)
    local tUv = {}
    for i=1, #uv do
        table.insert(tUv,uv[i].u)
        table.insert(tUv,uv[i].v)
    end
    return tUv
end

]]
        fp:write(sUtilEditor .. '\n')
        for i =1, #tLinesEditor do
            local sLine = tLinesEditor[i]
            fp:write(sLine .. '\n')
        end
        for i =1, #tLinesFrameList do
            local sLine = tLinesFrameList[i]
            fp:write(sLine .. '\n')
        end
        for i =1, #tLinesAnimationList do
            local sLine = tLinesAnimationList[i]
            fp:write(sLine .. '\n')
        end

        for i =1, #tLinesSaveBinaryOptions do
            local sLine = tLinesSaveBinaryOptions[i]
            fp:write(sLine .. '\n')
        end

        for i =1, #tLinestPreviewFrameColor do
            local sLine = tLinestPreviewFrameColor[i]
            fp:write(sLine .. '\n')
        end
        
        fp:close()
        return true
    else
        print('error',string.format('Could not open the file [%s] for write',sFileName))
        tUtil.showMessageWarn(string.format(tLang.L("could_not_open_write_fmt"), sFileName))
        return false
    end
end

function onSaveSprite(fileName)
    if #tFrameList == 0 then
        tUtil.showMessageWarn(tLang.L("no_frame_to_save_sprite"))
        return false
    end

    local function makeVertex(vertex, normal, uv, pivot, stride)
        local vertex_array = {}
        for i=1, #vertex do
            local single_vertex = { x  = vertex[i].x - pivot.x,
                                    y  = vertex[i].y - pivot.y,
                                    u  = uv[i].u,
                                    v  = uv[i].v,
                                }
            if stride == 3 then
                single_vertex.z = vertex[i].z or 0
                if type(normal) == 'table' and normal[i] then
                    single_vertex.nx = normal[i].x or 0
                    single_vertex.ny = normal[i].y or 0
                    single_vertex.nz = normal[i].z or 0
                end
            end
            table.insert(vertex_array,single_vertex)
        end
        return vertex_array
    end

    syncSaveBinaryStrideFromCurrentFrames()
    local preserveStride3, preserveNormals = spriteFrameDataNeedsStride3()
    local stride      = (tSaveBinaryOptions.stride == 3 or preserveStride3) and 3 or 2
    local tMesh       = meshDebug:new() --new mesh debug to store the information about our sprite
    tMesh:enableNormal(stride == 3 and preserveNormals)
    tMesh:setStride(stride)
    
    --First we must add the frames
    for i = 1, #tFrameList do
        local tFrame      = tFrameList[i]
        local tShape      = tFrame.tShape
        local indexFrame  = tMesh:addFrame(stride) -- Add one frame with stride 2 (x,y) or 3 (x,y,z)

        --To add vertex, first we need to add a subset
        local indexSubset = tMesh:addSubSet(indexFrame) --add one subset for the first frame
        --we are adding vertex to frame (next)
        --this vertex list has to have at least 3 vertex (one triangle) to be valid
        -- The table expected is : {{x,y,z,u,v,nx,ny,nz},{x,y,z,u,v,nx,ny,nz},{x,y,z,u,v,nx,ny,nz}, ...}
        -- If you want normal, include it in the vertex table and set stride to 3, if not set stride to 2 and do not include normal in the vertex table
        local vertex_array = makeVertex(tShape.vertex,tShape.normal,tShape.uv,tFrame.tPivot,stride)
        if not tMesh:addVertex(indexFrame,indexSubset,vertex_array) then
            print('error', "Error on add vertex buffer",i)
            tUtil.showMessageWarn(tLang.L("error_add_vertex_buffer"))
            return false
        end

        for j=1, #tFrame.tSubsetList do
            --Add each subset
            indexSubset        = tMesh:addSubSet(indexFrame) --add one subset
            local tSubSet      = tFrame.tSubsetList[j]
            tShape             = tSubSet.tShape
            vertex_array       = makeVertex(tShape.vertex,tShape.normal,tShape.uv,tSubSet.tPivot,stride)
            if not tMesh:addVertex(indexFrame,indexSubset,vertex_array) then
                print('error', "Error on add subset to vertex buffer",i,j)
                tUtil.showMessageWarn(tLang.L("error_add_subset_vertex_buffer"))
                return false
            end
        end
    end
    
    if not (stride == 3 and preserveNormals) then
        tMesh:removeNormals()
    end

    --Then we add the index buffer and set the texture
    for indexFrame = 1, #tFrameList do
        local tFrame = tFrameList[indexFrame]
        local indexSubset = 1
        if not tMesh:addIndex(indexFrame,indexSubset,tFrame.tShape.index_buffer_edit) then 
            print('error', "Error on add index buffer",i)
            tUtil.showMessageWarn(tLang.L("error_add_index_buffer"))
            return false
        end
        local tTexture = tFrame.tTexture
        --apply the texture to frame
        if not tMesh:setTexture(indexFrame,indexSubset,tTexture.base_file_name) then
            print('error', "Error on set texture!")
            tUtil.showMessageWarn(tLang.L("error_set_texture"))
            return false
        end
        if not applyMaterialTextureSlotsToMesh(tMesh, indexFrame, indexSubset, tFrame.tMaterialTextureSlots) then
            print('error', "Error on set material texture slot!", indexFrame, indexSubset)
            tUtil.showMessageWarn(tLang.L("error_set_texture"))
            return false
        end

        for j=1, #tFrame.tSubsetList do
            indexSubset = j + 1
            local tSubsetFrame = tFrame.tSubsetList[j]
            tTexture = tSubsetFrame.tTexture

            if not tMesh:addIndex(indexFrame,indexSubset,tSubsetFrame.tShape.index_buffer_edit) then 
                print('error', "Error on add index buffer",i)
                tUtil.showMessageWarn(tLang.L("error_add_index_buffer"))
                return false
            end

            --apply the texture to subset
            if not tMesh:setTexture(indexFrame,indexSubset,tTexture.base_file_name) then
                print('error', "Error on set texture to subset!",i,j)
                tUtil.showMessageWarn(tLang.L("error_set_texture_subset"))
                return false
            end
            if not applyMaterialTextureSlotsToMesh(tMesh, indexFrame, indexSubset, tSubsetFrame.tMaterialTextureSlots) then
                print('error', "Error on set material texture slot to subset!", indexFrame, indexSubset)
                tUtil.showMessageWarn(tLang.L("error_set_texture_subset"))
                return false
            end
        end
    end

    tMesh:setType('sprite')  -- set it to sprite type
    tMesh:setModeCullFace(tSaveBinaryOptions.tCullFaceList[tSaveBinaryOptions.indexCullFace])    --{'FRONT', 'BACK', 'FRONT_AND_BACK'}
    tMesh:setModeDraw(tSaveBinaryOptions.tModeDrawList[tSaveBinaryOptions.indexModeDraw])        --{'TRIANGLES','TRIANGLE_STRIP','TRIANGLE_FAN','LINES','LINE_LOOP','LINE_STRIP','POINTS'}
    tMesh:setModeFrontFace(tSaveBinaryOptions.tFrontFaceList[tSaveBinaryOptions.indexFrontFace]) --{'CW', 'CCW'}
    
    local tAnimTypesEngine = {
                        mbm.PAUSED,
                        mbm.GROWING,
                        mbm.GROWING_LOOP,
                        mbm.DECREASING,
                        mbm.DECREASING_LOOP,
                        mbm.RECURSIVE,
                        mbm.RECURSIVE_LOOP,
                        }
    --animation
    for i=1, #tAnimationList do
        local tAnim            = tAnimationList[i]
        if isAnimationValid(tAnim) then
            tMesh:addAnim(tAnim.sNameAnim,tAnim.iFrameStart,tAnim.iFrameStop,tAnim.fTimeFrame,tAnimTypesEngine[tAnim.iTypeAnim])
        else
            print('Skipped invalid animation(' .. tostring(i) .. '):' .. tAnim.sNameAnim)
        end
    end

    --set physics
    local tPhysics = {}
    for i=1, #tPhysicsOptions.tLinesPhysics do
        table.insert(tPhysics,tPhysicsOptions.tLinesPhysics[i].tPhysic)
    end
    if #tPhysics > 0 then
        tMesh:setPhysicsColliders(tPhysics)
    end

    local calcNormal,calcUv = false,false --Instruct to do not calculate normal and UV
    if tRenderBoundsSave.save(tMesh,fileName,{
            recalculateNormal=calcNormal,recalculateUV=calcUv,modified=true,
            calculateRenderBounds=tRenderBoundsSaveOptions.calculateRenderBoundsOnSave}) then
        tUtil.showMessage("Sprite Saved successfully ")
        return true
    else
        print("Failed to Save Sprite!")
        tUtil.showMessageWarn(tLang.L("failed_to_save_sprite"))
        return false
    end
end


function main_menu_sprite()
    if (tImGui.BeginMainMenuBar()) then
        if tImGui.BeginMenu(tLang.L("menu_file")) then
            
            local pressed,checked = tImGui.MenuItem(tLang.L("new_sprite"), "Ctrl+N", false)
            if pressed then
                onNewSpriteEditor()
            end

            local pressed,checked = tImGui.MenuItem(tLang.L("load_sprite"), "Ctrl+O", false)
            if pressed then
                onOpenSprite()
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("import_binary_sprite"), nil, false)
            if pressed then
                onImportBinarySprite()
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("import_spriter_scml"), nil, false)
            if pressed then
                onImportSpriterScml()
            end
            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("save_editor"), "Ctrl+S", false)
            if pressed then
                onSaveSpriteEditor()
            end

            local pressed,checked = tImGui.MenuItem(tLang.L("save_editor_as"), nil, false)
            if pressed then
                sLastEditorFileName = ''
                onSaveSpriteEditor()
            end

            local pressed,checked = tImGui.MenuItem(tLang.L("save_sprite"), "Ctrl+B", false)
            if pressed then
                onSaveSpriteBinary()
            end

            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("menu_quit"), "Alt+F4", false)
            if pressed then
                mbm.quit()
            end
            tImGui.EndMenu();
        end
        if tImGui.BeginMenu(tLang.L("menu_image")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("add_images"), "Ctrl+I", false)
            if pressed then
                onOpenImage()
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("add_images_from_folder"), nil, false)
            if pressed then
                tPivotShape.visible = false
                local file_name = mbm.openFolder(sLastTextureOpenned)
                if file_name then
                    tTexturesToEditor = tUtil.loadInfoImagesFromFolderToTable(file_name,tTexturesToEditor)
                    if type(file_name) == 'string' then
                        sLastTextureOpenned = file_name
                    elseif type(file_name) == 'table' and #file_name > 0 then
                        sLastTextureOpenned = file_name[1]
                    end
                    bTextureViewOpened = true
                    unCollapse(tWindowsTitle.title_image_selector)
                end
            end
            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("view_image_list"), nil, false)
            if pressed then
                bTextureViewOpened = checked
                tPivotShape.visible = false
                unCollapse(tWindowsTitle.title_image_selector)
            end
            tImGui.EndMenu()
        end
        if tImGui.BeginMenu(tLang.L("menu_frame")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("add_frame"), 'Ctrl+F', false)
            if pressed then
                onShowAddFrame()
            end
            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("view_frame_list"), nil, false)
            if pressed then
                closePhysicsWindow()
                bShowFrameList = true
                unCollapse(tWindowsTitle.title_frame_list)
            end

            local pressed,checked = tImGui.MenuItem(tLang.L("view_frame_edit"), nil, false)
            if pressed then
                closeAnimationWindow()
                bShowFrameEdit     = true
                if tFrameList.indexSelectedFrameNode and 
                   tFrameList.indexSelectedFrameNode <= #tFrameList and
                   tFrameList.indexSelectedFrameNode > 0 then
                    closePhysicsWindow()
                    setAllFrameAsNotVisible()
                    collapseAllBut(tWindowsTitle.title_frame_edit)
                end
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("bulk_frame_operations"), nil, false)
            if pressed then
                closeAnimationWindow()
                closePhysicsWindow()
                bShowFrameBulkOps = true
                tFrameBulkOptions:resetRange()
                unCollapse(tWindowsTitle.title_frame_bulk_ops)
            end
            tImGui.Separator()
            if tImGui.BeginMenu(tLang.L("frame_preview_bg_color")) then
                local sz        = tImGui.GetTextLineHeight()
                
                local rounding  =  0
                local flags     =  0

                local colors    = { {'white',      {r=1,g=1,b=1,a=1}},
                                    {'black',      {r=0,g=0,b=0,a=1}},
                                    {'red',        {r=1,g=0,b=0,a=1}},
                                    {'green',      {r=0,g=1,b=0,a=1}},
                                    {'blue',       {r=0,g=0,b=1,a=1}},
                                    {'cyan',       {r=0,g=1,b=1,a=1}},
                                    {'yellow',     {r=1,g=1,b=0,a=1}},
                                    {'magenta',    {r=1,g=0,b=1,a=1}},
                                    {'transparent',{r=0,g=0,b=0,a=0}},
                                  }

                
                
                for i=1, #colors do
                    local winPos  = tImGui.GetCursorScreenPos()
                    local p_max   = {x=winPos.x + sz,y=winPos.y + sz}
                    local name    = tLang.L(colors[i][1])
                    local color   = colors[i][2]
                    tImGui.AddRectFilled(winPos, p_max, color, rounding, flags)
                    tImGui.Dummy({x =sz, y = sz})
                    tImGui.SameLine()
                    local pressed,checked = tImGui.MenuItem(name)
                    if pressed then
                        tPreviewFrameColor = color
                    end
                end
                tImGui.EndMenu()
            end

            tImGui.EndMenu()
        end

        if tImGui.BeginMenu(tLang.L("menu_animation")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("edit_animations"), 'Ctrl+A', false)
            if pressed then
                onEditAnimations()
            end
            tImGui.EndMenu()
        end

        if tImGui.BeginMenu(tLang.L("menu_physics")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("edit_physics"), 'Ctrl+P', false)
            if pressed then
                onEditPhysics()
            end
            tImGui.EndMenu()
        end
        
        if tImGui.BeginMenu(tLang.L("menu_options")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("show_alpha_pattern"), true, tex_alpha_pattern.visible)
            if pressed then
                tex_alpha_pattern.visible = checked
            end

            tLang.renderLanguageSubmenu()

            tImGui.Separator()
            tRenderBoundsSave.menu(tImGui,tLang,tRenderBoundsSaveOptions,true)
            tImGui.Separator()
            local pressed,checked = tImGui.MenuItem(tLang.L("advanced_options_binary_sprite"), nil, false)
            if pressed then
                bShowAdvancedOptions = true
            end
            tImGui.EndMenu()
        end

        if tImGui.BeginMenu(tLang.L("menu_about")) then
            local pressed,checked = tImGui.MenuItem(tLang.L("sprite_maker"), nil, false)
            if pressed then
                tLang.openDocumentation("editors.html#sprite-maker")
            end
            local pressed,checked = tImGui.MenuItem(tLang.L("mbm_engine"), nil, false)
            if pressed then
                tLang.openDocumentation()
            end

            if tImGui.BeginMenu(tLang.L("menu_version")) then
                tImGui.TextDisabled(string.format('%s\nIMGUI: %s', mbm.get('version'),tImGui.GetVersion()))
                tImGui.EndMenu()
            end
            
            tImGui.EndMenu()
        end

        
        tImGui.EndMainMenuBar()
    end
end

function getRangeUV(uv)
    local uMax = -999999999
    local vMax = -999999999
    local uMin =  999999999
    local vMin =  999999999
    for i=1, #uv do
        uMax = math.max(uMax,uv[i].u)
        vMax = math.max(vMax,uv[i].v)
        uMin = math.min(uMin,uv[i].u)
        vMin = math.min(vMin,uv[i].v)
    end
    return uMin, vMin, uMax, vMax
end

function onRenderShape(self,vertex,uv,index_read_only)
    if self.mark_to_remove == true then
        self:destroy()
        --print(string.format('removed shape %s',self ))
        return nil
    end

    if self.bFirstRender then
        if self.bKeepVisibleOnFirstRender ~= true then
            self.visible  = false --stop render
        end
        self.bKeepVisibleOnFirstRender = nil
        self.bFirstRender = false
    end

    if self.tUvSpriteSheet then --uv calculated in the editor
        local xMin          = self.tUvSpriteSheet.xMin
        local xMax          = self.tUvSpriteSheet.xMax
        local yMin          = self.tUvSpriteSheet.yMin
        local yMax          = self.tUvSpriteSheet.yMax
        local textureWidth  = self.tUvSpriteSheet.textureWidth
        local textureHeight = self.tUvSpriteSheet.textureHeight
        local xRange        = xMax - xMin
        local yRange        = yMax - yMin
        self.tUvSpriteSheet = nil -- just once
        
        local uv_bkp = {}
        --print('New shape',xRange,yRange)
        for i=1, #uv do
            local u     = ((uv[i].u * xRange) + xMin) / textureWidth
            local v     = ((uv[i].v * yRange) + yMin) / textureHeight
            --print(uv[i].u,uv[i].v,u,v)
            uv[i].u     = u
            uv[i].v     = v
            uv_bkp[i]   = {u = u, v = v}
        end
        self.uv = uv
        self.uv_bkp = uv_bkp
    end

    if self.bInvertUFirst then
        self.bInvertUFirst = false
        local uMin, vMin, uMax, vMax = getRangeUV(uv)
        for i=1, #uv do
            if uv[i].u < uMax then
                uv[i].u = uMax - uv[i].u + uMin
            else
                uv[i].u = uMin
            end
        end
        self.uv = uv
    end

    if self.bInvertVFirst then
        self.bInvertVFirst = false
        local uMin, vMin, uMax, vMax = getRangeUV(uv)
        for i=1, #uv do
            if uv[i].v < vMax then
                uv[i].v = vMax - uv[i].v + vMin
            else
                uv[i].v = vMin
            end
        end
        self.uv = uv
    end
    
    if self.vertex == nil then
        self.vertex = vertex
    end
    if self.uv == nil then
        self.uv = uv
        local uv_bkp = {}
        for i=1, #uv do
            uv_bkp[i] = {}
            uv_bkp[i].u = uv[i].u
            uv_bkp[i].v = uv[i].v
        end
        self.uv_bkp = uv_bkp
    end
    if self.bNamedPrimitive then
        -- Named shapes append reversed back faces for rendering. Sprite authoring,
        -- UV outlines, copies and exports keep the original front topology only.
        -- Capture once: indices are immutable, while vertex/UV edits stay dynamic.
        if self.index_read_only == nil then
            self.index_read_only = {}
            for i=1, #index_read_only / 2 do
                self.index_read_only[i] = index_read_only[i]
            end
        end
    else
        self.index_read_only = index_read_only
    end
    if self.index_buffer_edit == nil then
        self.index_buffer_edit = {}
        for i=1, #self.index_read_only do
            self.index_buffer_edit[i] = self.index_read_only[i]
        end
    end
    return self.vertex, self.uv
end

function setShapeToRender(tShape,tFrame)
    if tShape.visible == false then
        tShape.visible           = true
        tLineSprite.visible      = true
        tex_alpha_pattern.visible = true
        bEnableMoveWorld         = true
        tPivotShape.tPivot       = tFrame.tPivot
        tLineSprite.z            = tShape.z - 1
        tUvLine.z                = tShape.z - 1.5
        tUVShape.z               = tShape.z - 2
        tShape:onRender(onRenderShape)
    end
end

function setAllFrameAsNotVisible()
    for i=1, #tFrameList do
        local tFrame = tFrameList[i]
        tFrame.tShape.visible = false
        for j=1, #tFrame.tSubsetList do
            local tSubset = tFrame.tSubsetList[j]
            tSubset.tShape.visible = false
        end
    end
end

function resetFrameAndSubsetsScale(tFrame)
    if tFrame == nil then
        return
    end
    tFrame.tShape:setScale(1,1)
    for i=1, #tFrame.tSubsetList do
        tFrame.tSubsetList[i].tShape:setScale(1,1)
    end
end

function getSelectedFrame()
    if tFrameList.indexSelectedFrameNode and 
      tFrameList.indexSelectedFrameNode <= #tFrameList and
      tFrameList.indexSelectedFrameNode > 0 then
        local tFrame = tFrameList[tFrameList.indexSelectedFrameNode]
        if tFrameList.iIndexSelectedSubsetNode and
            tFrameList.iIndexSelectedSubsetNode <= #tFrame.tSubsetList and
            tFrameList.iIndexSelectedSubsetNode > 0 then
                tFrame = tFrame.tSubsetList[tFrameList.iIndexSelectedSubsetNode]
        end
        return tFrame
    end
    return nil
end

function resizeShape(tFrame,width,height)
    local tShape           = tFrame.tShape
    local uv               = tShape.uv
    local uv_bkp           = tShape.uv_bkp
    tShape.vertex          = nil
    tShape.normal          = nil
    tShape.uv              = nil
    tShape.mark_to_remove  = true
    if tShape.tVertexEdited then
        tShape,width,height = newPrimitiveShape(tFrame.tTexture,tShape.tVertexEdited,width,height)
    else
        tShape              = newShape(tFrame.type,tFrame.tTexture,width,height,tFrame.iNumElements)
    end
    tFrame.width           = width
    tFrame.height          = height
    tFrame.tShape          = tShape
    tShape.uv              = uv -- copy old uv
    tShape.uv_bkp          = uv_bkp
    setShapeToRender(tShape,tFrame)
    return tShape
end

local function copyVertexList(tVertex)
    local tOut = {}
    if type(tVertex) == 'table' then
        for i=1, #tVertex do
            local v = tVertex[i]
            tOut[i] = {x = v.x or 0, y = v.y or 0, z = v.z}
        end
    end
    return tOut
end

local function copyNormalList(tNormal)
    local tOut = {}
    if type(tNormal) == 'table' then
        for i=1, #tNormal do
            local n = tNormal[i]
            tOut[i] = {x = n.x or 0, y = n.y or 0, z = n.z or 0}
        end
    end
    return tOut
end

local function copyUvList(tUv)
    local tOut = {}
    if type(tUv) == 'table' then
        for i=1, #tUv do
            local uv = tUv[i]
            tOut[i] = {u = uv.u or 0, v = uv.v or 0}
        end
    end
    return tOut
end

local function copyNumberList(tList)
    local tOut = {}
    if type(tList) == 'table' then
        for i=1, #tList do
            tOut[i] = tList[i]
        end
    end
    return tOut
end

local function rawVertexFromEditor(tVertex)
    local tOut = {}
    for i=1, #tVertex do
        table.insert(tOut, tVertex[i].x or 0)
        table.insert(tOut, tVertex[i].y or 0)
    end
    return tOut
end

local function rawNormalFromEditor(tNormal, totalVertex)
    local tOut = {}
    for i=1, totalVertex do
        local n = (type(tNormal) == 'table' and tNormal[i]) or {x = 0, y = 0, z = 0}
        table.insert(tOut, n.x or 0)
        table.insert(tOut, n.y or 0)
        table.insert(tOut, n.z or 0)
    end
    return tOut
end

local function rawUvFromEditor(tUv, totalVertex)
    local tOut = {}
    for i=1, totalVertex do
        local uv = tUv[i] or {u = 0, v = 0}
        table.insert(tOut, uv.u or 0)
        table.insert(tOut, uv.v or 0)
    end
    return tOut
end

local function reverseTriangleWinding(tIndex)
    if type(tIndex) ~= 'table' then
        return
    end
    for i=1, #tIndex - 2, 3 do
        tIndex[i + 1], tIndex[i + 2] = tIndex[i + 2], tIndex[i + 1]
    end
end

local function createShapeFromEditorData(tTexture, tVertex, tNormal, tUv, tUvBkp, tIndexRender, tIndexEdit, width, height, drawMode)
    local tShape = shape:new('2dw')
    local nickName = getUniqueNickName()
    local tVertexCopy = copyVertexList(tVertex)
    local tUvCopy = copyUvList(tUv)
    local tUvBkpCopy = copyUvList(tUvBkp)
    if #tUvBkpCopy == 0 then
        tUvBkpCopy = copyUvList(tUvCopy)
    end
    local tIndexRenderCopy = copyNumberList(tIndexRender)
    local tIndexEditCopy = copyNumberList(tIndexEdit)
    if #tIndexRenderCopy == 0 then
        tIndexRenderCopy = copyNumberList(tIndexEditCopy)
    end
    if #tIndexEditCopy == 0 then
        tIndexEditCopy = copyNumberList(tIndexRenderCopy)
    end
    tShape.drawMode = drawMode and tUtil.deepCopyTable(drawMode) or nil
    tShape:createDynamicIndexed(rawVertexFromEditor(tVertexCopy), tIndexRenderCopy, rawUvFromEditor(tUvCopy, #tVertexCopy), nickName,
        drawMode and drawMode.modeDraw, drawMode and drawMode.modeCullFace, drawMode and drawMode.modeFrontFace)
    tShape:setTexture(tTexture.file_name)
    tShape.vertex            = tVertexCopy
    tShape.normal            = copyNormalList(tNormal)
    tShape.uv                = tUvCopy
    tShape.uv_bkp            = tUvBkpCopy
    tShape.index_read_only   = copyNumberList(tIndexRenderCopy)
    tShape.index_buffer_edit = copyNumberList(tIndexEditCopy)
    tShape.visible           = true
    tShape.bFirstRender      = false
    tShape.bKeepVisibleOnFirstRender = nil
    tShape.tVertexEdited     = {vertex = rawVertexFromEditor(tVertexCopy),
                                index = copyNumberList(tIndexEditCopy),
                                old_width = width,
                                old_height = height}
    tShape:onRender(onRenderShape)
    return tShape
end

local function rebuildFramePartShape(tPart)
    local tOldShape = tPart.tShape
    local tVertex = copyVertexList(tOldShape.vertex)
    local tNormal = copyNormalList(tOldShape.normal)
    local tUv = copyUvList(tOldShape.uv)
    local tUvBkp = copyUvList(tOldShape.uv_bkp)
    local tIndexReadOnly = copyNumberList(tOldShape.index_read_only)
    local tIndexEdit = copyNumberList(tOldShape.index_buffer_edit)
    if tOldShape then
        tOldShape.visible = false
        pcall(function()
            tOldShape:destroy()
        end)
    end
    local tShape = createShapeFromEditorData(tPart.tTexture,
                                             tVertex,
                                             tNormal,
                                             tUv,
                                             tUvBkp,
                                             tIndexReadOnly,
                                             tIndexEdit,
                                             tPart.width,
                                             tPart.height,
                                             tOldShape.drawMode)
    tPart.tShape = tShape
    setShapeToRender(tShape,tPart)
    return tShape
end

local function cloneFramePart(tPart)
    local tShape = tPart.tShape
    local tClone = {}
    for k,v in pairs(tPart) do
        if k ~= 'tShape' and k ~= 'tSubsetList' and k ~= 'tPivot' then
            tClone[k] = v
        end
    end
    tClone.tTexture = tPart.tTexture
    tClone.tMaterialTextureSlots = cloneMaterialTextureSlots(tPart.tMaterialTextureSlots)
    tClone.tPivot = {x = tPart.tPivot.x, y = tPart.tPivot.y}
    tClone.tSubsetList = {}
    tClone.tShape = createShapeFromEditorData(tClone.tTexture,
                                              tShape.vertex,
                                              tShape.normal,
                                              tShape.uv,
                                              tShape.uv_bkp,
                                              tShape.index_read_only,
                                              tShape.index_buffer_edit,
                                              tClone.width,
                                              tClone.height,
                                              tShape.drawMode)
    return tClone
end

local function cloneFrame(tFrame, includeSubsets)
    local tClone = cloneFramePart(tFrame)
    if includeSubsets then
        for i=1, #tFrame.tSubsetList do
            table.insert(tClone.tSubsetList, cloneFramePart(tFrame.tSubsetList[i]))
        end
    end
    return tClone
end

local function eachFramePart(tFrame, includeSubsets, fn)
    fn(tFrame, 0)
    if includeSubsets then
        for i=1, #tFrame.tSubsetList do
            fn(tFrame.tSubsetList[i], i)
        end
    end
end

local function applyUvInvertToPart(tPart, invertU, invertV, commitUvAsReset)
    local tShape = tPart.tShape
    if tShape == nil or tShape.uv == nil then
        return false
    end
    local uMin, vMin, uMax, vMax = getRangeUV(tShape.uv)
    for i=1, #tShape.uv do
        if invertU then
            if tShape.uv[i].u < uMax then
                tShape.uv[i].u = uMax - tShape.uv[i].u + uMin
            else
                tShape.uv[i].u = uMin
            end
        end
        if invertV then
            if tShape.uv[i].v < vMax then
                tShape.uv[i].v = vMax - tShape.uv[i].v + vMin
            else
                tShape.uv[i].v = vMin
            end
        end
    end
    if commitUvAsReset then
        tShape.uv_bkp = copyUvList(tShape.uv)
    end
    return true
end

local function mirrorPartGeometry(tPart, mirrorX, mirrorY)
    local tShape = tPart.tShape
    if tShape == nil or tShape.vertex == nil then
        return false
    end
    for i=1, #tShape.vertex do
        if mirrorX then
            tShape.vertex[i].x = -tShape.vertex[i].x
        end
        if mirrorY then
            tShape.vertex[i].y = -tShape.vertex[i].y
        end
    end
    if mirrorX then
        tPart.tPivot.x = -tPart.tPivot.x
    end
    if mirrorY then
        tPart.tPivot.y = -tPart.tPivot.y
    end
    if mirrorX ~= mirrorY then
        reverseTriangleWinding(tShape.index_read_only)
        reverseTriangleWinding(tShape.index_buffer_edit)
    end
    rebuildFramePartShape(tPart)
    return true
end

local function getFrameCompositeBounds(tFrame, includeSubsets)
    local minX, minY, maxX, maxY
    eachFramePart(tFrame, includeSubsets, function(tPart)
        local tShape = tPart.tShape
        if tShape and tShape.vertex then
            for i=1, #tShape.vertex do
                local x = tShape.vertex[i].x - tPart.tPivot.x
                local y = tShape.vertex[i].y - tPart.tPivot.y
                minX = minX and math.min(minX, x) or x
                minY = minY and math.min(minY, y) or y
                maxX = maxX and math.max(maxX, x) or x
                maxY = maxY and math.max(maxY, y) or y
            end
        end
    end)
    if minX == nil then
        return nil
    end
    return {minX = minX, minY = minY, maxX = maxX, maxY = maxY}
end

local function centralizeFrameComposite(tFrame, includeSubsets, offsetX, offsetY)
    local tBounds = getFrameCompositeBounds(tFrame, includeSubsets)
    if tBounds == nil then
        return false
    end
    offsetX = offsetX or 0
    offsetY = offsetY or 0
    local centerX = (tBounds.minX + tBounds.maxX) * 0.5
    local centerY = (tBounds.minY + tBounds.maxY) * 0.5
    eachFramePart(tFrame, includeSubsets, function(tPart)
        local tShape = tPart.tShape
        for i=1, #tShape.vertex do
            tShape.vertex[i].x = tShape.vertex[i].x - tPart.tPivot.x - centerX + offsetX
            tShape.vertex[i].y = tShape.vertex[i].y - tPart.tPivot.y - centerY + offsetY
        end
        tPart.tPivot.x = 0
        tPart.tPivot.y = 0
        rebuildFramePartShape(tPart)
    end)
    return true
end

local function resizeFrameComposite(tFrame, includeSubsets, scaleX, scaleY, targetWidth, targetHeight)
    if scaleX <= 0 or scaleY <= 0 then
        return false
    end
    eachFramePart(tFrame, includeSubsets, function(tPart)
        local tShape = tPart.tShape
        for i=1, #tShape.vertex do
            tShape.vertex[i].x = tShape.vertex[i].x * scaleX
            tShape.vertex[i].y = tShape.vertex[i].y * scaleY
        end
        tPart.tPivot.x = tPart.tPivot.x * scaleX
        tPart.tPivot.y = tPart.tPivot.y * scaleY
        tPart.width = math.max(0.001, tPart.width * scaleX)
        tPart.height = math.max(0.001, tPart.height * scaleY)
        rebuildFramePartShape(tPart)
    end)
    if targetWidth and targetHeight then
        tFrame.width = targetWidth
        tFrame.height = targetHeight
    end
    return true
end

local function clampFrameBulkRange()
    local total = #tFrameList
    if total <= 0 then
        tFrameBulkOptions.iFrameStart = 1
        tFrameBulkOptions.iFrameStop = 1
        return false
    end
    if tFrameBulkOptions.iFrameStart < 1 then
        tFrameBulkOptions.iFrameStart = 1
    end
    if tFrameBulkOptions.iFrameStop < 1 then
        tFrameBulkOptions.iFrameStop = 1
    end
    if tFrameBulkOptions.iFrameStart > total then
        tFrameBulkOptions.iFrameStart = total
    end
    if tFrameBulkOptions.iFrameStop > total then
        tFrameBulkOptions.iFrameStop = total
    end
    if tFrameBulkOptions.iFrameStart > tFrameBulkOptions.iFrameStop then
        tFrameBulkOptions.iFrameStop = tFrameBulkOptions.iFrameStart
    end
    return true
end

local function getBulkResizeScale(tFrame)
    if tFrameBulkOptions.iResizeMode == 2 then
        local sx = tFrameBulkOptions.fScaleX
        local sy = tFrameBulkOptions.fScaleY
        if tFrameBulkOptions.bKeepRatio then
            if tFrameBulkOptions.iRatioDriver == 1 then
                sy = sx
            else
                sx = sy
            end
        end
        return sx, sy, tFrame.width * sx, tFrame.height * sy
    end

    local targetWidth = tFrameBulkOptions.fWidth
    local targetHeight = tFrameBulkOptions.fHeight
    if tFrameBulkOptions.bKeepRatio then
        if tFrameBulkOptions.iRatioDriver == 1 then
            targetHeight = targetWidth / tFrame.width * tFrame.height
        else
            targetWidth = targetHeight / tFrame.height * tFrame.width
        end
    end
    return targetWidth / tFrame.width, targetHeight / tFrame.height, targetWidth, targetHeight
end

local function bulkDiagnosticsEnabled()
    return tFrameBulkOptions ~= nil and tFrameBulkOptions.bDebugDiagnostics == true
end

local function bulkDiagnosticPrint(sFormat, ...)
    if not bulkDiagnosticsEnabled() then
        return
    end
    local ok, message = pcall(string.format, sFormat, ...)
    if not ok then
        message = tostring(sFormat)
    end
    print('[sprite_maker_diag] ' .. message)
end

local function diagnosticBool(value)
    return value and 'true' or 'false'
end

local function diagnosticCount(tValue)
    if type(tValue) == 'table' then
        return #tValue
    end
    return -1
end

local function diagnosticShapeSummary(tShape)
    if tShape == nil then
        return 'nil'
    end
    return string.format('ptr=%s visible=%s first=%s keep=%s mark=%s vertices=%d uv=%d idx=%d idx_edit=%d',
                         tostring(tShape),
                         diagnosticBool(tShape.visible),
                         diagnosticBool(tShape.bFirstRender),
                         diagnosticBool(tShape.bKeepVisibleOnFirstRender),
                         diagnosticBool(tShape.mark_to_remove),
                         diagnosticCount(tShape.vertex),
                         diagnosticCount(tShape.uv),
                         diagnosticCount(tShape.index_read_only),
                         diagnosticCount(tShape.index_buffer_edit))
end

local function diagnosticFrameSummary(label, indexFrame, tFrame)
    if not bulkDiagnosticsEnabled() then
        return
    end
    if tFrame == nil then
        bulkDiagnosticPrint('%s frame=%s nil', label, tostring(indexFrame))
        return
    end
    local pivotX = tFrame.tPivot and tFrame.tPivot.x or 0
    local pivotY = tFrame.tPivot and tFrame.tPivot.y or 0
    bulkDiagnosticPrint('%s frame=%s ptr=%s size=%.3fx%.3f pivot=(%.3f,%.3f) subsets=%d shape={%s}',
                        label,
                        tostring(indexFrame),
                        tostring(tFrame),
                        tFrame.width or -1,
                        tFrame.height or -1,
                        pivotX,
                        pivotY,
                        diagnosticCount(tFrame.tSubsetList),
                        diagnosticShapeSummary(tFrame.tShape))
end

local function diagnosticNumber(value)
    if type(value) == 'number' then
        return value
    end
    return 0
end

local function diagnosticVertexBounds(tVertex, tPivot)
    if type(tVertex) ~= 'table' or #tVertex == 0 then
        return nil
    end
    local minX, minY, maxX, maxY
    local pivotX = tPivot and tPivot.x or 0
    local pivotY = tPivot and tPivot.y or 0
    for i=1, #tVertex do
        local x = diagnosticNumber(tVertex[i].x)
        local y = diagnosticNumber(tVertex[i].y)
        local rx = x - pivotX
        local ry = y - pivotY
        minX = minX and math.min(minX, rx) or rx
        minY = minY and math.min(minY, ry) or ry
        maxX = maxX and math.max(maxX, rx) or rx
        maxY = maxY and math.max(maxY, ry) or ry
    end
    return minX, minY, maxX, maxY
end

local function diagnosticUvBounds(tUv)
    if type(tUv) ~= 'table' or #tUv == 0 then
        return nil
    end
    local minU, minV, maxU, maxV
    for i=1, #tUv do
        local u = diagnosticNumber(tUv[i].u)
        local v = diagnosticNumber(tUv[i].v)
        minU = minU and math.min(minU, u) or u
        minV = minV and math.min(minV, v) or v
        maxU = maxU and math.max(maxU, u) or u
        maxV = maxV and math.max(maxV, v) or v
    end
    return minU, minV, maxU, maxV
end

local function diagnosticTriangleWinding(tVertex, tIndex)
    if type(tVertex) ~= 'table' or type(tIndex) ~= 'table' then
        return 0, 0, 0, 0
    end
    local positive, negative, zero, sumArea = 0, 0, 0, 0
    for i=1, #tIndex - 2, 3 do
        local a = tVertex[tIndex[i]]
        local b = tVertex[tIndex[i + 1]]
        local c = tVertex[tIndex[i + 2]]
        if a and b and c then
            local area = ((diagnosticNumber(b.x) - diagnosticNumber(a.x)) * (diagnosticNumber(c.y) - diagnosticNumber(a.y)) -
                          (diagnosticNumber(c.x) - diagnosticNumber(a.x)) * (diagnosticNumber(b.y) - diagnosticNumber(a.y))) * 0.5
            sumArea = sumArea + area
            if area > 0.00001 then
                positive = positive + 1
            elseif area < -0.00001 then
                negative = negative + 1
            else
                zero = zero + 1
            end
        end
    end
    return positive, negative, zero, sumArea
end

local function diagnosticIndexPreview(tIndex)
    if type(tIndex) ~= 'table' then
        return 'nil'
    end
    local total = math.min(#tIndex, 6)
    local tOut = {}
    for i=1, total do
        tOut[#tOut + 1] = tostring(tIndex[i])
    end
    return table.concat(tOut, ',')
end

local function diagnosticPartGeometrySummary(label, indexFrame, subsetIndex, tPart)
    if not bulkDiagnosticsEnabled() or tPart == nil or tPart.tShape == nil then
        return
    end
    local tShape = tPart.tShape
    local minX, minY, maxX, maxY = diagnosticVertexBounds(tShape.vertex, tPart.tPivot)
    local minU, minV, maxU, maxV = diagnosticUvBounds(tShape.uv)
    local pos, neg, zero, area = diagnosticTriangleWinding(tShape.vertex, tShape.index_read_only)
    bulkDiagnosticPrint('%s frame=%s subset=%s tex=%s pivot=(%.3f,%.3f) pos=(%.3f,%.3f,%.3f) render_bounds=(%.3f,%.3f)..(%.3f,%.3f) uv=(%.6f,%.6f)..(%.6f,%.6f) winding=+%d/-%d/0%d area=%.3f idx=%s',
                        label,
                        tostring(indexFrame),
                        tostring(subsetIndex),
                        tostring(tPart.tTexture and tPart.tTexture.file_name or nil),
                        tPart.tPivot and tPart.tPivot.x or 0,
                        tPart.tPivot and tPart.tPivot.y or 0,
                        tShape.x or 0,
                        tShape.y or 0,
                        tShape.z or 0,
                        minX or 0,
                        minY or 0,
                        maxX or 0,
                        maxY or 0,
                        minU or 0,
                        minV or 0,
                        maxU or 0,
                        maxV or 0,
                        pos,
                        neg,
                        zero,
                        area,
                        diagnosticIndexPreview(tShape.index_read_only))
end

local function diagnosticFrameGeometrySummary(label, indexFrame, tFrame)
    if not bulkDiagnosticsEnabled() or tFrame == nil then
        return
    end
    diagnosticPartGeometrySummary(label, indexFrame, 0, tFrame)
    if #tFrame.tSubsetList > 0 then
        diagnosticPartGeometrySummary(label, indexFrame, 1, tFrame.tSubsetList[1])
        if #tFrame.tSubsetList > 1 then
            diagnosticPartGeometrySummary(label, indexFrame, #tFrame.tSubsetList, tFrame.tSubsetList[#tFrame.tSubsetList])
        end
    end
end

local function animationNameExists(sName)
    for i=1, #tAnimationList do
        if tAnimationList[i].sNameAnim == sName then
            return true
        end
    end
    return false
end

local function makeUniqueCopiedAnimationName(sName)
    local baseName = 'copy-' .. tostring(sName or 'animation')
    if baseName:len() > 32 then
        baseName = baseName:sub(1,32)
    end
    if not animationNameExists(baseName) then
        return baseName
    end
    local index = 2
    while index < 9999 do
        local suffix = string.format('-%d', index)
        local maxBase = 32 - suffix:len()
        local candidate = baseName:sub(1, maxBase) .. suffix
        if not animationNameExists(candidate) then
            return candidate
        end
        index = index + 1
    end
    return baseName
end

local function copyAnimationsForDuplicatedRange(startFrame, stopFrame, newStartFrame)
    local copied = 0
    local offset = newStartFrame - startFrame
    local totalAnimations = #tAnimationList
    bulkDiagnosticPrint('copy animations request source_range=%d..%d new_start=%d offset=%d existing_anims=%d',
                        startFrame, stopFrame, newStartFrame, offset, totalAnimations)
    for i=1, totalAnimations do
        local tAnim = tAnimationList[i]
        local overlapStart = math.max(tAnim.iFrameStart, startFrame)
        local overlapStop = math.min(tAnim.iFrameStop, stopFrame)
        if overlapStart <= overlapStop then
            local newName = makeUniqueCopiedAnimationName(tAnim.sNameAnim)
            local newAnim = {
                sNameAnim = newName,
                fTimeFrame = tAnim.fTimeFrame,
                iTypeAnim = tAnim.iTypeAnim,
                iFrameStart = overlapStart + offset,
                iFrameStop = overlapStop + offset,
            }
            table.insert(tAnimationList, newAnim)
            bulkDiagnosticPrint('copy animation src_index=%d src=%s src_range=%d..%d overlap=%d..%d new=%s new_range=%d..%d',
                                i,
                                tostring(tAnim.sNameAnim),
                                tAnim.iFrameStart,
                                tAnim.iFrameStop,
                                overlapStart,
                                overlapStop,
                                newAnim.sNameAnim,
                                newAnim.iFrameStart,
                                newAnim.iFrameStop)
            copied = copied + 1
        end
    end
    return copied
end

local function invalidateAnimationPreviewCache()
    if tAnimationOptions == nil then
        return
    end
    local shapeCacheCount = 0
    local dynamicCacheCount = 0
    if tAnimationOptions.tShapeAnimations then
        for k,v in pairs(tAnimationOptions.tShapeAnimations) do
            shapeCacheCount = shapeCacheCount + 1
        end
    end
    if tAnimationOptions.tDynamicAnims then
        for k,v in pairs(tAnimationOptions.tDynamicAnims) do
            dynamicCacheCount = dynamicCacheCount + 1
        end
    end
    bulkDiagnosticPrint('invalidate preview cache generation=%d shape_cache=%d dynamic_cache=%d',
                        tAnimationOptions.iPreviewGeneration or 0,
                        shapeCacheCount,
                        dynamicCacheCount)
    if tAnimationOptions.tShapeAnimations then
        for k,v in pairs(tAnimationOptions.tShapeAnimations) do
            pcall(function()
                v:destroy()
            end)
        end
        tAnimationOptions.tShapeAnimations = {}
    end
    if tAnimationOptions.tDynamicAnims then
        for k,v in pairs(tAnimationOptions.tDynamicAnims) do
            pcall(function()
                v:clear()
                v:release()
                v.visible = false
            end)
            pcall(function()
                v:destroy()
            end)
        end
        tAnimationOptions.tDynamicAnims = {}
    end
    tAnimationOptions.tPreviewDebugHashes = {}
    tAnimationOptions.iPreviewGeneration = (tAnimationOptions.iPreviewGeneration or 0) + 1
    tAnimationOptions:restartAnim()
    bulkDiagnosticPrint('preview cache invalidated new_generation=%d current_frame=%d range=%d..%d',
                        tAnimationOptions.iPreviewGeneration or 0,
                        tAnimationOptions.iCurrentFrame or -1,
                        tAnimationOptions.iFrameStart or -1,
                        tAnimationOptions.iFrameStop or -1)
end

local function applyBulkTransformsToFrame(tFrame, includeSubsets, commitUvAsReset)
    local changed = false
    if tFrameBulkOptions.bInvertU or tFrameBulkOptions.bInvertV then
        eachFramePart(tFrame, includeSubsets, function(tPart)
            changed = applyUvInvertToPart(tPart, tFrameBulkOptions.bInvertU, tFrameBulkOptions.bInvertV, commitUvAsReset) or changed
            rebuildFramePartShape(tPart)
        end)
    end
    if tFrameBulkOptions.bMirrorX or tFrameBulkOptions.bMirrorY then
        eachFramePart(tFrame, includeSubsets, function(tPart)
            changed = mirrorPartGeometry(tPart, tFrameBulkOptions.bMirrorX, tFrameBulkOptions.bMirrorY) or changed
        end)
    end
    return changed
end

local function applyFrameBulkOperation()
    if not clampFrameBulkRange() then
        tUtil.showMessageWarn(tLang.L("no_frame_to_save_sprite"))
        return
    end

    local startFrame = tFrameBulkOptions.iFrameStart
    local stopFrame = tFrameBulkOptions.iFrameStop
    local includeSubsets = tFrameBulkOptions.bIncludeSubsets
    local operation = tFrameBulkOptions.tOperations[tFrameBulkOptions.iOperation]
    local totalApplied = 0

    bulkDiagnosticPrint('bulk apply begin operation=%s range=%d..%d include_subsets=%s frames_before=%d animations_before=%d invert_u=%s invert_v=%s mirror_x=%s mirror_y=%s copy_anims=%s',
                        tostring(operation),
                        startFrame,
                        stopFrame,
                        diagnosticBool(includeSubsets),
                        #tFrameList,
                        #tAnimationList,
                        diagnosticBool(tFrameBulkOptions.bInvertU),
                        diagnosticBool(tFrameBulkOptions.bInvertV),
                        diagnosticBool(tFrameBulkOptions.bMirrorX),
                        diagnosticBool(tFrameBulkOptions.bMirrorY),
                        diagnosticBool(tFrameBulkOptions.bCopyAnimationsOnDuplicate))
    diagnosticFrameSummary('bulk source first before', startFrame, tFrameList[startFrame])
    if stopFrame ~= startFrame then
        diagnosticFrameSummary('bulk source last before', stopFrame, tFrameList[stopFrame])
    end

    invalidateAnimationPreviewCache()

    if operation == 'duplicate' then
        local oldTotal = #tFrameList
        for i=startFrame, stopFrame do
            local tClone = cloneFrame(tFrameList[i], includeSubsets)
            applyBulkTransformsToFrame(tClone, includeSubsets, true)
            if tFrameBulkOptions.bCentralizeOnDuplicate then
                centralizeFrameComposite(tClone, includeSubsets)
            end
            table.insert(tFrameList, tClone)
            totalApplied = totalApplied + 1
            if i == startFrame or i == stopFrame then
                diagnosticFrameSummary('bulk clone inserted', oldTotal + totalApplied, tClone)
            end
        end
        tFrameBulkOptions.iFrameStart = oldTotal + 1
        tFrameBulkOptions.iFrameStop = oldTotal + totalApplied
        tFrameList.indexSelectedFrameNode = oldTotal + 1
        tFrameList.iIndexSelectedSubsetNode = 0
        tFrameList.indexSelectedFrameNodeToExpand = oldTotal + 1
        bShowFrameList = true
        unCollapse(tWindowsTitle.title_frame_list)
        local copiedAnimations = 0
        if tFrameBulkOptions.bCopyAnimationsOnDuplicate then
            copiedAnimations = copyAnimationsForDuplicatedRange(startFrame, stopFrame, oldTotal + 1)
        end
        if copiedAnimations > 0 then
            tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_duplicate_anims_result_fmt"), totalApplied, oldTotal + 1, oldTotal + totalApplied, copiedAnimations)
        else
            tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_duplicate_result_fmt"), totalApplied, oldTotal + 1, oldTotal + totalApplied)
        end
    elseif operation == 'transform_existing' then
        for i=startFrame, stopFrame do
            if applyBulkTransformsToFrame(tFrameList[i], includeSubsets, tFrameBulkOptions.bCommitUvAsReset) then
                totalApplied = totalApplied + 1
            end
        end
        tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_transform_result_fmt"), totalApplied)
    elseif operation == 'resize' then
        for i=startFrame, stopFrame do
            local tFrame = tFrameList[i]
            if tFrame.width > 0 and tFrame.height > 0 then
                local sx, sy, targetWidth, targetHeight = getBulkResizeScale(tFrame)
                if resizeFrameComposite(tFrame, includeSubsets, sx, sy, targetWidth, targetHeight) then
                    totalApplied = totalApplied + 1
                end
            end
        end
        tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_resize_result_fmt"), totalApplied)
    elseif operation == 'centralize' then
        for i=startFrame, stopFrame do
            if centralizeFrameComposite(tFrameList[i], includeSubsets) then
                totalApplied = totalApplied + 1
            end
        end
        tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_centralize_result_fmt"), totalApplied)
    elseif operation == 'offset' then
        for i=startFrame, stopFrame do
            if centralizeFrameComposite(tFrameList[i], includeSubsets, tFrameBulkOptions.fOffsetX, tFrameBulkOptions.fOffsetY) then
                totalApplied = totalApplied + 1
            end
        end
        tFrameBulkOptions.sLastResult = string.format(tLang.L("bulk_offset_result_fmt"), totalApplied)
    end

    setAllFrameAsNotVisible()
    tPivotShape.visible = false
    invalidateAnimationPreviewCache()
    bulkDiagnosticPrint('bulk apply end operation=%s total_applied=%d frames_after=%d animations_after=%d selected_frame=%s selected_subset=%s result=%s',
                        tostring(operation),
                        totalApplied,
                        #tFrameList,
                        #tAnimationList,
                        tostring(tFrameList.indexSelectedFrameNode),
                        tostring(tFrameList.iIndexSelectedSubsetNode),
                        tostring(tFrameBulkOptions.sLastResult))
    tUtil.showMessage(tFrameBulkOptions.sLastResult, 3)
end

function showFrameBulkOperations()
    local width = 280
    local x_pos, y_pos = 220, 0
    local tSizeBtn = {x=width - 20,y=0}
    tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_frame_bulk_ops,x_pos,y_pos,width)
    shouldICollapse(tWindowsTitle.title_frame_bulk_ops)
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_frame_bulk_ops), true, 0)
    if is_opened then
        if #tFrameList == 0 then
            tImGui.Text(tLang.L("no_frame_to_save_sprite"))
        else
            clampFrameBulkRange()
            local step = 1
            local step_fast = 10
            tImGui.Text(tLang.L("operation"))
            tFrameBulkOptions.iOperation = tImGui.RadioButton(tLang.L("bulk_op_duplicate"), tFrameBulkOptions.iOperation, 1)
            tFrameBulkOptions.iOperation = tImGui.RadioButton(tLang.L("bulk_op_transform_existing"), tFrameBulkOptions.iOperation, 2)
            tFrameBulkOptions.iOperation = tImGui.RadioButton(tLang.L("bulk_op_resize"), tFrameBulkOptions.iOperation, 3)
            tFrameBulkOptions.iOperation = tImGui.RadioButton(tLang.L("bulk_op_centralize"), tFrameBulkOptions.iOperation, 4)
            tFrameBulkOptions.iOperation = tImGui.RadioButton(tLang.L("bulk_op_offset"), tFrameBulkOptions.iOperation, 5)

            tImGui.Separator()
            tImGui.Text(string.format(tLang.L("bulk_total_frames_fmt"), #tFrameList))
            local changed, iValue = tImGui.InputInt(tLang.L("start_frame"), tFrameBulkOptions.iFrameStart, step, step_fast)
            if changed then
                tFrameBulkOptions.iFrameStart = iValue
                clampFrameBulkRange()
            end
            local changed, iValue = tImGui.InputInt(tLang.L("stop_frame"), tFrameBulkOptions.iFrameStop, step, step_fast)
            if changed then
                tFrameBulkOptions.iFrameStop = iValue
                clampFrameBulkRange()
            end
            if tImGui.Button(tLang.L("bulk_use_all_frames"), tSizeBtn) then
                tFrameBulkOptions.iFrameStart = 1
                tFrameBulkOptions.iFrameStop = #tFrameList
            end
            tFrameBulkOptions.bIncludeSubsets = tImGui.Checkbox(tLang.L("bulk_include_subsets"), tFrameBulkOptions.bIncludeSubsets)
            tFrameBulkOptions.bDebugDiagnostics = tImGui.Checkbox(tLang.L("bulk_debug_diagnostics"), tFrameBulkOptions.bDebugDiagnostics)
            if tFrameBulkOptions.bDebugDiagnostics then
                tFrameBulkOptions.bDebugPreviewVerbose = tImGui.Checkbox(tLang.L("bulk_debug_preview_verbose"), tFrameBulkOptions.bDebugPreviewVerbose)
            end

            local operation = tFrameBulkOptions.tOperations[tFrameBulkOptions.iOperation]
            if operation == 'duplicate' or operation == 'transform_existing' then
                tImGui.Separator()
                tImGui.Text(tLang.L("bulk_transform_options"))
                tFrameBulkOptions.bInvertU = tImGui.Checkbox(tLang.L("invert_u"), tFrameBulkOptions.bInvertU)
                tFrameBulkOptions.bInvertV = tImGui.Checkbox(tLang.L("invert_v"), tFrameBulkOptions.bInvertV)
                tFrameBulkOptions.bMirrorX = tImGui.Checkbox(tLang.L("bulk_mirror_x"), tFrameBulkOptions.bMirrorX)
                tFrameBulkOptions.bMirrorY = tImGui.Checkbox(tLang.L("bulk_mirror_y"), tFrameBulkOptions.bMirrorY)
                if operation == 'duplicate' then
                    tFrameBulkOptions.bCentralizeOnDuplicate = tImGui.Checkbox(tLang.L("bulk_centralize_copies"), tFrameBulkOptions.bCentralizeOnDuplicate)
                    tFrameBulkOptions.bCopyAnimationsOnDuplicate = tImGui.Checkbox(tLang.L("bulk_copy_animations"), tFrameBulkOptions.bCopyAnimationsOnDuplicate)
                else
                    tFrameBulkOptions.bCommitUvAsReset = tImGui.Checkbox(tLang.L("bulk_commit_uv_reset"), tFrameBulkOptions.bCommitUvAsReset)
                end
            elseif operation == 'resize' then
                tImGui.Separator()
                tImGui.Text(tLang.L("bulk_resize_mode"))
                tFrameBulkOptions.iResizeMode = tImGui.RadioButton(tLang.L("bulk_resize_set_size"), tFrameBulkOptions.iResizeMode, 1)
                tFrameBulkOptions.iResizeMode = tImGui.RadioButton(tLang.L("bulk_resize_scale"), tFrameBulkOptions.iResizeMode, 2)
                local float_step = 1.0
                local float_step_fast = 10.0
                local format = "%.3f"
                local flags = 0
                if tFrameBulkOptions.iResizeMode == 1 then
                    local changed, fValue = tImGui.InputFloat(tLang.L("width"), tFrameBulkOptions.fWidth, float_step, float_step_fast, format, flags)
                    if changed and fValue > 0 then
                        tFrameBulkOptions.fWidth = fValue
                    end
                    local changed, fValue = tImGui.InputFloat(tLang.L("height"), tFrameBulkOptions.fHeight, float_step, float_step_fast, format, flags)
                    if changed and fValue > 0 then
                        tFrameBulkOptions.fHeight = fValue
                    end
                else
                    local changed, fValue = tImGui.InputFloat(tLang.L("axis_x"), tFrameBulkOptions.fScaleX, 0.1, 1.0, format, flags)
                    if changed and fValue > 0 then
                        tFrameBulkOptions.fScaleX = fValue
                    end
                    local changed, fValue = tImGui.InputFloat(tLang.L("axis_y"), tFrameBulkOptions.fScaleY, 0.1, 1.0, format, flags)
                    if changed and fValue > 0 then
                        tFrameBulkOptions.fScaleY = fValue
                    end
                end
                tFrameBulkOptions.bKeepRatio = tImGui.Checkbox(tLang.L("bulk_keep_ratio"), tFrameBulkOptions.bKeepRatio)
                if tFrameBulkOptions.bKeepRatio then
                    tFrameBulkOptions.iRatioDriver = tImGui.RadioButton(tLang.L("bulk_ratio_driver_width"), tFrameBulkOptions.iRatioDriver, 1)
                    tFrameBulkOptions.iRatioDriver = tImGui.RadioButton(tLang.L("bulk_ratio_driver_height"), tFrameBulkOptions.iRatioDriver, 2)
                end
            elseif operation == 'offset' then
                tImGui.Separator()
                tImGui.Text(tLang.L("bulk_offset_options"))
                local format = "%.3f"
                local flags = 0
                local changed, fValue = tImGui.InputFloat(tLang.L("axis_x"), tFrameBulkOptions.fOffsetX, 1.0, 10.0, format, flags)
                if changed then
                    tFrameBulkOptions.fOffsetX = fValue
                end
                local changed, fValue = tImGui.InputFloat(tLang.L("axis_y"), tFrameBulkOptions.fOffsetY, 1.0, 10.0, format, flags)
                if changed then
                    tFrameBulkOptions.fOffsetY = fValue
                end
            end

            tImGui.Separator()
            local affected = tFrameBulkOptions.iFrameStop - tFrameBulkOptions.iFrameStart + 1
            tImGui.Text(string.format(tLang.L("bulk_summary_fmt"), tFrameBulkOptions.iFrameStart, tFrameBulkOptions.iFrameStop, affected))
            if tImGui.Button(tLang.L("apply_btn"), tSizeBtn) then
                applyFrameBulkOperation()
            end
            tImGui.Separator()
            tImGui.Text(tLang.L("apply_all_last_result"))
            tImGui.Text(tFrameBulkOptions.sLastResult or tLang.L("apply_all_no_result"))
        end
    end
    if closed_clicked then
        bShowFrameBulkOps = false
    end
    tImGui.End()
end

function showFrameEdit()
    local tShape = nil
    local tFrame = getSelectedFrame()
    if tFrame then

        tShape      = tFrame.tShape
        resetFrameAndSubsetsScale(tFrame)
        if tPivotShape.visible then
            if tFrame.bCompositeFrame then
                tShape:setPos(tFrame.tPivot.x,tFrame.tPivot.y,0)
            else
                tShape:setPos(0,0,0) --reset pos
            end
            setShapeToRender(tShape,tFrame)
            for i=1, #tFrame.tSubsetList do
                local tSubset = tFrame.tSubsetList[i]
                tSubset.tShape.visible = true
                tSubset.tShape:onRender(nil)
                tSubset.tShape:setPos(-tSubset.tPivot.x + tFrame.tPivot.x,-tSubset.tPivot.y + tFrame.tPivot.y,getFrameSubsetZForDynamicPreview(i))
            end
        else
            tShape:setPos(-tFrame.tPivot.x,-tFrame.tPivot.y,0) -- position shape considering pivot
            setShapeToRender(tShape,tFrame)
            for i=1, #tFrame.tSubsetList do
                local tSubset = tFrame.tSubsetList[i]
                tSubset.tShape.visible = true
                tSubset.tShape:onRender(nil)
                tSubset.tShape:setPos(-tSubset.tPivot.x,-tSubset.tPivot.y,getFrameSubsetZForDynamicPreview(i))
            end
        end


        tLineSprite:drawBounding(tShape,false)
        local width        = 200
        local tSizeBtn     = {x=width - 20,y=0}
        local x_pos, y_pos = 200, 0
        tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_frame_edit,x_pos,y_pos,width)
        shouldICollapse(tWindowsTitle.title_frame_edit)
        local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_frame_edit), true, 0)
        if is_opened then
            local step       =  1.0
            local step_fast  =  100.0
            local format     = "%.3f"
            local flags      =  0

            if tFrameList.iIndexSelectedSubsetNode > 0 then
                tImGui.Text(string.format("%s: %d", tLang.L("subset"), tFrameList.iIndexSelectedSubsetNode))
                tImGui.Text(string.format("%s: %d/%d", tLang.L("frame"), tFrameList.indexSelectedFrameNode, #tFrameList))
            else
                tImGui.Text(string.format("%s: %d/%d", tLang.L("frame"), tFrameList.indexSelectedFrameNode, #tFrameList))
            end
            tImGui.Text(string.format("%s: %d", tLang.L("elements"), tFrame.iNumElements))
            tImGui.Text(string.format("%s: %d", tLang.L("subsets"), #tFrame.tSubsetList))
            tImGui.Text(string.format("%s: %s", tLang.L("type"), tFrame.type))

            local result, fValue = tImGui.InputFloat(tLang.L("width"), tFrame.width, step, step_fast, format, flags)
            if result then
                if fValue > 0 then
                    tShape = resizeShape(tFrame,fValue,tFrame.height)
                end
            end
            local result, fValue = tImGui.InputFloat(tLang.L("height"), tFrame.height, step, step_fast, format, flags)
            if result then
                if fValue > 0 then
                    tShape = resizeShape(tFrame,tFrame.width,fValue)
                end
                tPivotShape.visible      = false
            end

            bEnableResizeOnScroll = tImGui.Checkbox(tLang.L("resize_using_scroll"), bEnableResizeOnScroll)
            if bEnableResizeOnScroll then
                
                local label    = 'speed'
                local v_speed  =  1.0
                local v_min    =  1
                local v_max    =  100
                local format   =  "%d resize"

                local dragged, iValue = tImGui.DragInt(label,iStep_zoom, v_speed, v_min, v_max, format)
                if dragged then
                    iStep_zoom = iValue
                end
            end
            if tImGui.Button(tLang.L("reset_size"), tSizeBtn) then
                tShape = resizeShape(tFrame,tFrame.tTexture.width,tFrame.tTexture.height)
            end

            tImGui.Separator()
            tImGui.Text(tLang.L("pivot"))
            tPivotShape.visible  = tImGui.Checkbox(tLang.L("edit_pivot"), tPivotShape.visible)
            local result, fValue = tImGui.InputFloat(tLang.L("axis_x"), tFrame.tPivot.x, step, step_fast, format, flags)
            if result then
                tFrame.tPivot.x = fValue
                tPivotShape.visible = true
            end
            local result, fValue = tImGui.InputFloat(tLang.L("axis_y"), tFrame.tPivot.y, step, step_fast, format, flags)
            if result then
                tFrame.tPivot.y = fValue
                tPivotShape.visible = true
            end
            if tImGui.Button(tLang.L("reset_pivot"), tSizeBtn) then
                tFrame.tPivot.x = 0
                tFrame.tPivot.y = 0
            end

            tImGui.Separator()
            tPivotShape:setPos(tFrame.tPivot.x,tFrame.tPivot.y)
            tPivotShape.z = tShape.z - 2

            tImGui.Text(tLang.L("uv_map"))
            if tImGui.Button(tLang.L("invert_u"), tSizeBtn) then
                if tShape.uv then
                    local uv = tShape.uv
                    local uMin, vMin, uMax, vMax = getRangeUV(uv)
                    for i=1, #uv do
                        if uv[i].u < uMax then
                            uv[i].u = uMax - uv[i].u + uMin
                        else
                            uv[i].u = uMin
                        end
                    end
                end
            end

            if tImGui.Button(tLang.L("invert_v"), tSizeBtn) then
                if tShape.uv then
                    local uv = tShape.uv
                    local uMin, vMin, uMax, vMax = getRangeUV(uv)
                    for i=1, #uv do
                        if uv[i].v < vMax then
                            uv[i].v = vMax - uv[i].v + vMin
                        else
                            uv[i].v = vMin
                        end
                    end
                end
            end
            if tImGui.Button(tLang.L("invert_uv"), tSizeBtn) then
                if tShape.uv then
                    local uv = tShape.uv
                    local uMin, vMin, uMax, vMax = getRangeUV(uv)
                    for i=1, #uv do
                        if uv[i].u < uMax then
                            uv[i].u = uMax - uv[i].u + uMin
                        else
                            uv[i].u = uMin
                        end
                        if uv[i].v < vMax then
                            uv[i].v = vMax - uv[i].v + vMin
                        else
                            uv[i].v = vMin
                        end
                    end
                end
            end

            if tImGui.Button(tLang.L("reset_uv"), tSizeBtn) then
                if tShape.uv then
                    local uv     = tShape.uv
                    local uv_bkp = tShape.uv_bkp
                    for i=1, #uv do
                        uv[i].u = tShape.uv_bkp[i].u
                        uv[i].v = tShape.uv_bkp[i].v
                    end
                end
            end

            tImGui.Separator()
            local flag_node      = 0
            tUVShape.visible = false
            tUvLine.visible = false
            if tImGui.TreeNodeEx(tLang.L("individual_uvs"), flag_node, '##Uvs') then
                local step       =  0.01
                local step_fast  =  0.1
                local format     = "%.3f"

                local function showUvs(tFrame,tShape,uv,index)
                    local tLines = {}
                    for i=1, #tShape.index_read_only, 3 do
                        local tTRiangle      = {}
                        local index_buffer_1 = tShape.index_read_only[i  ] -- one based
                        local index_buffer_2 = tShape.index_read_only[i+1] -- one based
                        local index_buffer_3 = tShape.index_read_only[i+2] -- one based
                        local px_1,   py_1   = tShape.vertex[index_buffer_1].x, tShape.vertex[index_buffer_1].y
                        local px_2,   py_2   = tShape.vertex[index_buffer_2].x, tShape.vertex[index_buffer_2].y
                        local px_3,   py_3   = tShape.vertex[index_buffer_3].x, tShape.vertex[index_buffer_3].y
                        
                        table.insert(tTRiangle,px_1)
                        table.insert(tTRiangle,py_1)
                        table.insert(tTRiangle,px_2)
                        table.insert(tTRiangle,py_2)
                        table.insert(tTRiangle,px_3)
                        table.insert(tTRiangle,py_3)
                        table.insert(tTRiangle,px_1)
                        table.insert(tTRiangle,py_1)
                        
                        table.insert(tLines,tTRiangle)
                    end
                    
                    if tUvLine:size() > #tLines then
                        local z = tUvLine.z
                        tUvLine:destroy()
                        tUvLine    = line:new('2dw')
                        tUvLine.z  = z
                    end

                    for i=1, #tLines do
                        if i > tUvLine:size() then
                            tUvLine:add(tLines[i])
                        else
                            tUvLine:set(tLines[i],i)
                        end
                    end
                    tUvLine:setColor(1,0,1,1)
                    local x,   y   = tShape.vertex[index].x, tShape.vertex[index].y
                    if tPivotShape.visible then
                        tUVShape:setPos(x,y)
                        tUvLine:setPos(0,0)
                    else
                        tUVShape:setPos(x - tFrame.tPivot.x ,y - tFrame.tPivot.y)
                        tUvLine:setPos(-tFrame.tPivot.x,-tFrame.tPivot.y)
                    end
                    tUVShape.visible = true
                    tUvLine.visible = true
                end

                if tShape.uv then
                    local uv = tShape.uv
                    for i=1, #uv do
                        local result, fValue = tImGui.InputFloat(string.format('U #%d',i), uv[i].u,step, step_fast, format, flags)
                        if result then
                            uv[i].u = fValue
                        end
                        if tShape.vertex and tImGui.IsItemHovered(0) then
                            showUvs(tFrame,tShape,uv,i)
                        end
                        local result, fValue = tImGui.InputFloat(string.format('V #%d',i), uv[i].v,step, step_fast, format, flags)
                        if result then
                            uv[i].v = fValue
                        end
                        if tShape.vertex and tImGui.IsItemHovered(0) then
                            showUvs(tFrame,tShape,uv,i)
                        end
                    end
                end
                tImGui.TreePop()
            end

            tImGui.Separator()
            tImGui.Text(tLang.L("index_buffer_options"))
            tImGui.SameLine()
            tImGui.HelpMarker(tLang.L("help_advanced_index_buffer"))
            if tImGui.TreeNodeEx(tLang.L("advanced_size"), flag_node, '##AdvancedIndexBufferTree') then
                tImGui.Text(tLang.L("resize_label"))
                tPivotShape.visible      = false
                if clicked then
                    if iValue >= 3 and iValue <= 99999999 then
                        while #tShape.index_buffer_edit < iValue  do
                            table.insert(tShape.index_buffer_edit,tShape.index_buffer_edit[#tShape.index_buffer_edit])
                        end
                        while #tShape.index_buffer_edit > iValue  do
                            table.remove(tShape.index_buffer_edit,#tShape.index_buffer_edit)
                        end
                    end
                end
                
                if tImGui.Button(tLang.L("reset_index_buffer"), {x=0,y=0}) then
                    tShape.index_buffer_edit = {}
                    for i=1, #tShape.index_read_only do
                        tShape.index_buffer_edit[i] = tShape.index_read_only[i]
                    end 
                end
                tImGui.TreePop()
            end

            if tImGui.TreeNodeEx(tLang.L("advanced_edit_index"), flag_node, '##IndexBufferTree') then
                for i=1, #tShape.index_buffer_edit do
                    local sId = string.format('%d##indexBuffer_%d',i,i)
                    local clicked, iValue = tImGui.InputInt(sId, tShape.index_buffer_edit[i], 1, 1)
                    if clicked then
                        if iValue > 0 and iValue <= #tShape.vertex then
                            tShape.index_buffer_edit[i] = iValue
                        end
                    end
                end
                tImGui.TreePop()
            end
        end
        if closed_clicked then
            closeFrameEdit()
            unCollapseAll()
        end
        tImGui.End()
    else
        bShowFrameEdit = false
        tUtil.showMessageWarn(tLang.L("no_frame_selected"))
    end
end

function showFrameList()
    
    local width = 200
    local x_pos, y_pos = 0, 0
    local max_width = 200
    local tSizeBtn   = {x=width - 20,y=0} -- size button
    tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_frame_list,x_pos,y_pos,width,max_width)

    tAnimationOptions:disableTextureAnimations()
    bShowAnimationEdit = false
    
    local function onSelectedOtherFrame()
        bShowFrameEdit     = true
        
        if tFrameList.indexSelectedFrameNode and 
            tFrameList.indexSelectedFrameNode <= #tFrameList and
            tFrameList.indexSelectedFrameNode > 0 then
                collapseAllBut({tWindowsTitle.title_frame_edit,tWindowsTitle.title_frame_list})
                setAllFrameAsNotVisible()--force refresh calling setShapeToRender (not visible will reset the shape state)
                closeAnimationWindow()
                closePhysicsWindow()
        else
            bShowFrameEdit = false
        end
    end
    shouldICollapse(tWindowsTitle.title_frame_list)
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_frame_list), true, 0)
    if is_opened then
        if tFrameList.indexSelectedFrameNode ~= 0 and #tFrameList > 0 then
            if tImGui.IsWindowFocused(0) then
                if tImGui.IsKeyDown('ImGuiKey_DownArrow') then
                    if tFrameList.iIndexSelectedSubsetNode > 0 then --are we in the subset tree?
                        tFrameList.iIndexSelectedSubsetNode = tFrameList.iIndexSelectedSubsetNode + 1
                        local tFrame       = tFrameList[tFrameList.indexSelectedFrameNode]
                        if tFrameList.iIndexSelectedSubsetNode <= #tFrame.tSubsetList then
                            onSelectedOtherFrame()
                        else
                            tFrameList.iIndexSelectedSubsetNode = 0
                            if tFrameList.indexSelectedFrameNode < #tFrameList then
                                tFrameList.indexSelectedFrameNode = tFrameList.indexSelectedFrameNode + 1
                            end
                            onSelectedOtherFrame()
                        end
                    else
                        if tFrameList.indexSelectedFrameNode < #tFrameList then
                            tFrameList.indexSelectedFrameNode = tFrameList.indexSelectedFrameNode + 1
                            tFrameList.iIndexSelectedSubsetNode = 0
                            onSelectedOtherFrame()
                        end
                    end
                elseif tImGui.IsKeyDown('ImGuiKey_UpArrow') then
                    if tFrameList.iIndexSelectedSubsetNode > 0 then --are we in the subset tree?
                        tFrameList.iIndexSelectedSubsetNode = tFrameList.iIndexSelectedSubsetNode - 1
                        if tFrameList.iIndexSelectedSubsetNode > 0 then
                            onSelectedOtherFrame()
                        else
                            if tFrameList.indexSelectedFrameNode > 1 then
                                tFrameList.indexSelectedFrameNode = tFrameList.indexSelectedFrameNode - 1
                            end
                            onSelectedOtherFrame()
                        end
                    else
                        if tFrameList.indexSelectedFrameNode > 1 then
                            tFrameList.indexSelectedFrameNode = tFrameList.indexSelectedFrameNode - 1
                            tFrameList.iIndexSelectedSubsetNode = 0
                            onSelectedOtherFrame()
                        end
                    end
                end
            end
        end
        local label_frame    = string.format('Frames (%d)',#tFrameList)
        tImGui.Text(label_frame)
        local bUniquePopUpContext = true
        for i=1, #tFrameList do
            local tFrame       = tFrameList[i]
            local flag_node    = 0
            local id_nodeframe = string.format('##frame_%d',i)
            local frame_name   = string.format('frame %d',i)
            if tFrameList.indexSelectedFrameNode == i then
                flag_node  = tImGui.Flags('ImGuiTreeNodeFlags_Selected')
            end
            if tFrameList.indexSelectedFrameNodeToExpand == i then
                tFrameList.indexSelectedFrameNodeToExpand = nil
                tImGui.SetNextItemOpen(true)
            end
            local bIsOpen = tImGui.TreeNodeEx(frame_name,flag_node,id_nodeframe)
            if tImGui.IsItemClicked() then
                tFrameList.indexSelectedFrameNode = i
                tFrameList.iIndexSelectedSubsetNode = 0
                onSelectedOtherFrame()
            end
            if bUniquePopUpContext and tImGui.BeginPopupContextItem("Options Frame List") then
                bUniquePopUpContext = false
                if tImGui.Selectable("Duplicate frame") then
                    print('Duplicating not implemented')
                    
                end
                if tImGui.Selectable("Remove Frame") then
                    tFrame.tShape.mark_to_remove = true
                    table.remove(tFrameList,i)
                    tFrameList.iIndexSelectedSubsetNode = 0
                    if i > #tFrameList then
                        tFrameList.indexSelectedFrameNode = #tFrameList
                    end
                    if #tFrameList == 0 then
                        tFrameList.indexSelectedFrameNode = 0
                    end
                    onSelectedOtherFrame()
                    tImGui.EndPopup()
                    if bIsOpen then
                        tImGui.TreePop()
                    end
                    break
                end
                tImGui.EndPopup()
            end
            if bIsOpen then
                
                for j=1, #tFrame.tSubsetList do
                    local flags_subset = 0
                    local tSubset      = tFrame.tSubsetList[j]
                    local id_node      = string.format('##subset_%d_frame %d',j,i)
                    local subset_name  = string.format('subset %d',j)
                    if tFrameList.iIndexSelectedSubsetNode == j and tFrameList.indexSelectedFrameNode == i then
                        flags_subset  = tImGui.Flags('ImGuiTreeNodeFlags_Selected')
                    end
                    if tImGui.TreeNodeEx(subset_name,flags_subset,id_node) then
                        if tImGui.IsItemClicked() then
                            tFrameList.indexSelectedFrameNode = i
                            tFrameList.iIndexSelectedSubsetNode = j
                            onSelectedOtherFrame()
                        end
                        tImGui.TreePop()
                    else
                        if tImGui.IsItemClicked() then
                            tFrameList.indexSelectedFrameNode = i
                            tFrameList.iIndexSelectedSubsetNode = j
                            onSelectedOtherFrame()
                        end
                    end
                end
                tImGui.TreePop()
            end
        end

        if closed_clicked then
            bShowFrameList   = false
        end
    end
    tImGui.End()
end

function showFramePreview()
    
    local iW, iH       = mbm.getRealSizeScreen()
    local width        = iW - 400
    local x_pos, y_pos = 0, 0
    local max_width    = iW
    local tSizeBtn     = {x=width - 20,y=0} -- size button
    tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_frame_preview,x_pos,y_pos,width,max_width)
    tImGui.PushStyleColor(tImGui.Flags('ImGuiCol_WindowBg'), tPreviewFrameColor)
    tImGui.PushStyleVar('ImGuiStyleVar_WindowMinSize',{x = 200, y= 200})

    shouldICollapse(tWindowsTitle.title_frame_preview)
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_frame_preview), true, 0)
    if is_opened and tFrameAddOptions.tSelectedTexture then
        local padding        = tImGui.GetStyle('DisplayWindowPadding')
        local sy_visible     = select(2,tImGui.IsScrollVisible())
        if sy_visible then
            padding.x = padding.x + tImGui.GetStyle('ScrollbarSize')
        end
        local tSizeWindow    = tImGui.GetWindowSize()
        local tTexture       = tFrameAddOptions.tSelectedTexture
        local new_width      = math.min(tTexture.width,tSizeWindow.x - padding.x)
        local sy             = new_width / tTexture.width  * tTexture.height
        local size           = {x=new_width,y=sy}
        local uv0            = {x=0,y=0}
        local uv1            = {x=1,y=1}
        local bg_col         = {r=0,g=0,b=0,a=0}
        local tint_col       = {r=1,g=1,b=1,a=1}
        local tCursorPos     = tImGui.GetCursorPos()
        local color_rect     = {r=0,g=0,b=0,a=1.0}
        local thickness      = 1.5
        tImGui.Image(tTexture.id,size,uv0,uv1,bg_col,tint_col)
        local winPos         = tImGui.GetWindowPos()
        local originImg      = {x= winPos.x + tCursorPos.x , y = winPos.y + tCursorPos.y - tImGui.GetScrollY()}
        
        if tFrameAddOptions.bEditVertex then
            if tFrameAddOptions.tShapeEdit then

                local color_frame = {r=0, g = 0, b=1, a=1}

                for i=1, #tFrameAddOptions.tShapeEdit.index, 3 do
                    local index_1 = tFrameAddOptions.tShapeEdit.index[i]   --one based (meshDebug)
                    local index_2 = tFrameAddOptions.tShapeEdit.index[i+1] --one based (meshDebug)
                    local index_3 = tFrameAddOptions.tShapeEdit.index[i+2] --one based (meshDebug)
                    local v1      = tFrameAddOptions.tShapeEdit.vertex[index_1]  
                    local v2      = tFrameAddOptions.tShapeEdit.vertex[index_2]
                    local v3      = tFrameAddOptions.tShapeEdit.vertex[index_3]

                    --scale to screen
                    local p1      = {x = v1.x / tTexture.width * size.x + originImg.x, y = v1.y / tTexture.height * size.y + originImg.y}
                    local p2      = {x = v2.x / tTexture.width * size.x + originImg.x, y = v2.y / tTexture.height * size.y + originImg.y}
                    local p3      = {x = v3.x / tTexture.width * size.x + originImg.x, y = v3.y / tTexture.height * size.y + originImg.y}

                    tImGui.AddLine(p1, p2, color_frame, thickness)
                    tImGui.AddLine(p2, p3, color_frame, thickness)
                    tImGui.AddLine(p3, p1, color_frame, thickness)
                end
                local radius        = 5
                local num_segments  = 12
                for i=1, #tFrameAddOptions.tShapeEdit.vertex do
                    local vertex        = tFrameAddOptions.tShapeEdit.vertex[i]  
                    local point         = { x = vertex.x / tTexture.width * size.x + originImg.x, y = vertex.y / tTexture.height * size.y + originImg.y}
                    local point_1       = { x = point.x - 10  , y = point.y - 10}
                    local point_2       = { x = point.x + 10  , y = point.y + 10}
                    if tImGui.IsMouseHoveringRect(point_1,point_2) or tFrameAddOptions.tShapeEdit.index_over_vertex_input == i then
                        local color_circle  = {r=1,g=0,b=0,a=1}
                        tImGui.AddCircleFilled(point, radius, color_circle, num_segments)
                        if tFrameAddOptions.tShapeEdit.index_over_vertex_input == 0 and tImGui.IsMouseClicked(0) then
                            tFrameAddOptions.tShapeEdit.index_mouse_clicked = i
                        end
                    else
                        local color_circle  = {r=0,g=0,b=1,a=1}
                        tImGui.AddCircleFilled(point, radius, color_circle, num_segments)
                    end
                end
                if tImGui.IsMouseReleased(0) then
                    tFrameAddOptions.tShapeEdit.index_mouse_clicked = nil
                end
                if tFrameAddOptions.tShapeEdit.index_mouse_clicked and tFrameAddOptions.tShapeEdit.index_mouse_clicked <= #tFrameAddOptions.tShapeEdit.vertex then
                    local vertex        = tFrameAddOptions.tShapeEdit.vertex[tFrameAddOptions.tShapeEdit.index_mouse_clicked]
                    local point         = tImGui.GetMousePos()
                    local calculated    = { x = point.x - originImg.x, y = point.y - originImg.y}
                    local new_vertex    = { x = calculated.x * tTexture.width / size.x, y = calculated.y * tTexture.height / size.y}
                    if new_vertex.x > tFrameAddOptions.tShapeEdit.max_size_x then
                        new_vertex.x = tFrameAddOptions.tShapeEdit.max_size_x
                    elseif new_vertex.x < 0 then
                        new_vertex.x = 0
                    end
                    if new_vertex.y > tFrameAddOptions.tShapeEdit.max_size_y then
                        new_vertex.y = tFrameAddOptions.tShapeEdit.max_size_y
                    elseif new_vertex.y < 0 then
                        new_vertex.y = 0
                    end
                    tFrameAddOptions.tShapeEdit.vertex[tFrameAddOptions.tShapeEdit.index_mouse_clicked] = new_vertex
                    local color_circle  = {r=1,g=1,b=0,a=1}
                    tImGui.AddCircleFilled(point, radius, color_circle, num_segments)
                end
            end
        elseif tFrameAddOptions.iIndexPrimitiveType == 1 then --rectangle
            
            local tRects     = calcRectForSpriteSheet(tTexture)
            if tRects then
            
                local function draw_X(a1,a2,a3,a4,color_x)
                    local thickness_x = 2
                    tImGui.AddLine(a1, a4, color_x, thickness_x)
                    tImGui.AddLine(a2, a3, color_x, thickness_x)
                end

                for i=1, #tRects do
                    local tRect = tRects[i]
                    local tMin = {x = tRect.tMin.x / tTexture.width * size.x + originImg.x, y = tRect.tMin.y / tTexture.height * size.y + originImg.y}
                    local tMax = {x = tRect.tMax.x / tTexture.width * size.x + originImg.x, y = tRect.tMax.y / tTexture.height * size.y + originImg.y}
                    local a1   = {x = tMin.x, y = tMin.y} -- left up
                    local a2   = {x = tMax.x, y = tMin.y} -- right up
                    local a3   = {x = tMin.x, y = tMax.y} -- left down
                    local a4   = {x = tMax.x, y = tMax.y} -- right down

                    tImGui.AddLine(a1, a2, color_rect, thickness)
                    tImGui.AddLine(a1, a3, color_rect, thickness)
                    tImGui.AddLine(a3, a4, color_rect, thickness)
                    tImGui.AddLine(a2, a4, color_rect, thickness)

                    if tFrameAddOptions.tFramesEnableSpriteSheet[i] == false then
                        local color_x    = {r=1,g=0,b=0,a=0.8}
                        draw_X(a1,a2,a3,a4,color_x)
                    end
                    if tImGui.IsWindowFocused(0) and tImGui.IsMouseHoveringRect(a1,a4) then
                        local color_x    = {r=1,g=0,b=0,a=0.8}
                        if tFrameAddOptions.tFramesEnableSpriteSheet[i] then
                            color_x      = {r=1,g=1,b=0,a=0.8}
                        end
                        draw_X(a1,a2,a3,a4,color_x)
                        if tImGui.IsItemClicked() then
                            tFrameAddOptions.tFramesEnableSpriteSheet[i] = not tFrameAddOptions.tFramesEnableSpriteSheet[i]
                        end
                    end
                    if tFrameAddOptions.iFramesEnableSpriteSheetHover > 0 and tFrameAddOptions.iFramesEnableSpriteSheetHover <= #tRects then
                        local tRectHover = tRects[tFrameAddOptions.iFramesEnableSpriteSheetHover]
                        local tMin = {x = tRectHover.tMin.x / tTexture.width * size.x + originImg.x, y = tRectHover.tMin.y / tTexture.height * size.y + originImg.y}
                        local tMax = {x = tRectHover.tMax.x / tTexture.width * size.x + originImg.x, y = tRectHover.tMax.y / tTexture.height * size.y + originImg.y}
                        local a1   = {x = tMin.x, y = tMin.y} -- left up
                        local a2   = {x = tMax.x, y = tMin.y} -- right up
                        local a3   = {x = tMin.x, y = tMax.y} -- left down
                        local a4   = {x = tMax.x, y = tMax.y} -- right down

                        local color_x    = {r=1,g=1,b=0,a=0.8}
                        draw_X(a1,a2,a3,a4,color_x)
                    end
                end
            end
        elseif tFrameAddOptions.iIndexPrimitiveType == 2 then --circle
            local center        = {x=winPos.x + (size.x * 0.5) + tCursorPos.x,y=winPos.y + (size.y * 0.5) + tCursorPos.y}
            local radius        = math.min(size.x,size.y) * 0.5
            tImGui.AddCircle(center, radius, color_rect, tFrameAddOptions.iNumElements, thickness)
        elseif tFrameAddOptions.iIndexPrimitiveType == 3 then --triangle
            local origin     = {x = winPos.x + tCursorPos.x, y = winPos.y + tCursorPos.y}
            local p1         = {x= origin.x          , y = origin.y }
            local p3         = {x= origin.x          , y = origin.y + size.y}
            local p4         = {x= origin.x + size.x , y = origin.y + size.y}
            local p5         = {x= origin.x + (size.x * 0.5) , y = origin.y }
            tImGui.AddLine(p3, p4, color_rect, thickness) --down
            tImGui.AddLine(p3, p5, color_rect, thickness) --left
            tImGui.AddLine(p4, p5, color_rect, thickness) --right
        end
    end
    tImGui.End()
    tImGui.PopStyleColor(1)
    tImGui.PopStyleVar(1)
    if closed_clicked then
        tFrameAddOptions.bShowFramePreview   = false
    end
end

function calcRectForSpriteSheet(tTexture)
    -- Calc rects for sprite sheet
    local size       = {x = tTexture.width , y = tTexture.height}
    local origin     = {x = tFrameAddOptions.iMarginX, y = tFrameAddOptions.iMarginY}
    local p1         = {x= origin.x                                       , y = origin.y }
    local p2         = {x= origin.x + size.x - tFrameAddOptions.iMarginX  , y = origin.y }
    local p3         = {x= origin.x                                       , y = origin.y + size.y - tFrameAddOptions.iMarginY}
    local p4         = {x= origin.x + size.x - tFrameAddOptions.iMarginX  , y = origin.y + size.y - tFrameAddOptions.iMarginY}

    local tColumns = {}
    local tLines   = {}

    if tFrameAddOptions.iNumColumn > 1 then
        local width_column = 1.0 / tFrameAddOptions.iNumColumn * size.x
        local a1 = {x = p1.x, y = p1.y}
        local a3 = {x = p3.x, y = p3.y}
        while a1.x  < p2.x do
            a1.x = a1.x + width_column -- + tFrameAddOptions.iSpacingx
            a3.x = a3.x + width_column -- + tFrameAddOptions.iSpacingx
            table.insert(tColumns,math.min(a1.x, p4.x))
        end
    end

    if #tColumns == 0 then
        table.insert(tColumns,p4.x)
    end

    if tFrameAddOptions.iNumLines > 1 then
        local height_lines = 1.0 / tFrameAddOptions.iNumLines * size.y
        while p1.y  < p4.y do
            p1.y = p1.y + height_lines -- + tFrameAddOptions.iSpacingy
            p2.y = p2.y + height_lines -- + tFrameAddOptions.iSpacingy
            table.insert(tLines,math.min(p4.y, p1.y))
        end
    end

    if #tLines == 0 then
        table.insert(tLines,p4.y)
    end

    local tRects = {}
    local x = origin.x
    local y = origin.y
    for i =1, #tColumns do
        
        for j =1, #tLines do
            local tRect = {}
            tRect.tMin = {x = x           , y = y         }
            tRect.tMax = {x = tColumns[i] , y = tLines[j] }
            --tImGui.Text(string.format('Min (%.2f %.2f) Max (%.2f %.2f)',tRect.tMin.x,tRect.tMin.y, tRect.tMax.x,tRect.tMax.y ))
            table.insert(tRects,tRect)
            y = tRect.tMax.y
        end
        x = tColumns[i]
        y = origin.y
    end

    for i=1, #tRects do
        local tRect = tRects[i]
        tRect.tMin.x = tRect.tMin.x + tFrameAddOptions.iSpacingx
        tRect.tMax.x = tRect.tMax.x - tFrameAddOptions.iSpacingx
        tRect.tMin.y = tRect.tMin.y + tFrameAddOptions.iSpacingy
        tRect.tMax.y = tRect.tMax.y - tFrameAddOptions.iSpacingy
    end

    local function indexInvalidRects(tRects)
        for i=1, #tRects do --sanity check
            local tRect = tRects[i]
            if tRect.tMin.x >= tRect.tMax.x then
                return i
            end
            if tRect.tMin.y >= tRect.tMax.y then
                return i
            end
        end
        return 0
    end

    local index_invalid = indexInvalidRects(tRects)
    while (index_invalid > 0) do
        table.remove(tRects,index_invalid)
        index_invalid = indexInvalidRects(tRects)
    end

    if #tRects == 0 then
        return nil
    end

    return tRects

end

function showFrameAdd()
    local width = 200
    local x_pos, y_pos = -200, 0
    local max_width = 200
    tUtil.setInitialWindowPositionRight(tWindowsTitle.title_add_frame,x_pos,y_pos,width,max_width)

    shouldICollapse(tWindowsTitle.title_add_frame)
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_add_frame), true, 0)
    if is_opened then
        tImGui.Text(tLang.L("primitive_type"))
        local indexPrimitive = tImGui.RadioButton(tLang.L("rectangle"), tFrameAddOptions.iIndexPrimitiveType, 1)
        indexPrimitive       = tImGui.RadioButton(tLang.L("circle"), indexPrimitive, 2)
        indexPrimitive       = tImGui.RadioButton(tLang.L("triangle"), indexPrimitive, 3)
        local tSizeBtn       = {x=width - 20,y=0} -- size button
        
        local color             = {r=1,g=1,b=0.4,a=1}
        local thickness         =  5.0
        local winPos            = tImGui.GetCursorScreenPos()
        if indexPrimitive == 1 then
            local p_min             = {x = winPos.x + 75,  y = winPos.y + 15}
            local p_max             = {x = winPos.x + 125, y = winPos.y + 65}
            local rounding          =  2.0
            local rounding_corners  =  tImGui.Flags('ImDrawFlags_RoundCornersAll')
            tImGui.AddRect(p_min, p_max, color, rounding, rounding_corners, thickness)
            if tFrameAddOptions.iIndexPrimitiveType ~= indexPrimitive then
                tFrameAddOptions.iNumElements    = 2
                tFrameAddOptions.iMinNumElements = 2
                tFrameAddOptions.tShapeEdit      = nil
            end
        elseif indexPrimitive == 2 then
            local center        = {x=winPos.x + 100,y=winPos.y + 25 + 7.5}
            local radius        = 25
            if tFrameAddOptions.iIndexPrimitiveType ~= indexPrimitive then
                tFrameAddOptions.iNumElements    = 8
                tFrameAddOptions.iMinNumElements = 4
                tFrameAddOptions.tShapeEdit      = nil
            end
            tImGui.AddCircle(center, radius, color, math.max(tFrameAddOptions.iNumElements,4), thickness)
        elseif indexPrimitive == 3 then
            local p1     = {x=0 +  winPos.x + 75,y=50 + winPos.y + 15}
            local p2     = {x=25 + winPos.x + 75,y=0  + winPos.y + 15}
            local p3     = {x=50 + winPos.x + 75,y=50 + winPos.y + 15}
            tImGui.AddTriangle(p1, p2, p3, color, thickness + 5)
            if tFrameAddOptions.iIndexPrimitiveType ~= indexPrimitive then
                tFrameAddOptions.iNumElements    = 1
                tFrameAddOptions.iMinNumElements = 1
                tFrameAddOptions.tShapeEdit      = nil
            end
        end

        tFrameAddOptions.iIndexPrimitiveType = indexPrimitive

        local step       =  1
        local step_fast  =  10
        if tFrameAddOptions.iNumElements < tFrameAddOptions.iMinNumElements then
            tFrameAddOptions.iNumElements = tFrameAddOptions.iMinNumElements
        end
        if tFrameAddOptions.iNumElements > tFrameAddOptions.iMaxNumElements then
            tFrameAddOptions.iNumElements = tFrameAddOptions.iMaxNumElements
        end
        
        winPos.y = winPos.y + 100
        tImGui.SetCursorScreenPos(winPos)
        tImGui.Text(tLang.L("number_of_elements"))
        local result, iValue = tImGui.InputInt('##NumberElements', tFrameAddOptions.iNumElements, step, step_fast)
        if result then
            if indexPrimitive == 1 then -- only even for rectangles
                if (iValue % 2) == 1 then
                    if iValue < tFrameAddOptions.iNumElements then
                        iValue = iValue - 1
                        if iValue < 2 then
                            iValue = 2
                        end
                    else
                        iValue = iValue + 1
                    end
                end
            end
            tFrameAddOptions.iNumElements = iValue
            tFrameAddOptions.tShapeEdit   = nil
        end

        tFrameAddOptions.bEditVertex = tImGui.Checkbox(tLang.L("edit_primitive"), tFrameAddOptions.bEditVertex)

        if tFrameAddOptions.bEditVertex then
            if tFrameAddOptions.tSelectedTexture then
                local bValidConf = false
                if indexPrimitive == 1 then
                    local tRects = calcRectForSpriteSheet(tFrameAddOptions.tSelectedTexture)
                    if tRects == nil then
                        tUtil.showMessageWarn(tLang.L("invalid_primitive"), 2.5)
                        tFrameAddOptions.bEditVertex = false
                    elseif #tRects == 0 then
                        tUtil.showMessageWarn(tLang.L("zero_primitive_selected"), 2.5)
                        tFrameAddOptions.bEditVertex = false
                    elseif #tRects > 1 then
                        tUtil.showMessageWarn(tLang.L("more_than_one_primitive_selected"), 2.5)
                        tFrameAddOptions.bEditVertex = false
                    else
                        bValidConf = true
                    end
                else
                    bValidConf = true
                end
                if bValidConf then
                    if tFrameAddOptions.tShapeEdit == nil then
                        local sPrimitiveType
                        local tTexture = tFrameAddOptions.tSelectedTexture
                        if tFrameAddOptions.iIndexPrimitiveType  == 1 then
                            sPrimitiveType = 'rectangle'
                        elseif tFrameAddOptions.iIndexPrimitiveType  == 2 then
                            sPrimitiveType = 'circle'
                        else
                            sPrimitiveType = 'triangle'
                        end
                        tFrameAddOptions.tShapeEdit = newShape(sPrimitiveType,tTexture,tTexture.width,tTexture.height,tFrameAddOptions.iNumElements)
                        tFrameAddOptions.tShapeEdit.visible = false -- just in case
                        local tMesh = meshDebug:new()
                        if tMesh:load(tFrameAddOptions.tShapeEdit) then
                            local index_frame  = 1
                            local index_subset = 1
                            local index_vertex = 1
                            local total_vertex = tMesh:getTotalVertex(index_frame,index_subset)
                            tFrameAddOptions.tShapeEdit.index  = tMesh:getIndex(index_frame,index_subset)
                            tFrameAddOptions.tShapeEdit.vertex = tMesh:getVertex(index_frame,index_subset,index_vertex,total_vertex)

                            --put it in the 2d coordinate screen
                            local size_x,size_y = tFrameAddOptions.tShapeEdit:getSize()
                            half_size_x , half_size_y = size_x / 2, size_y / 2
                            for i=1, #tFrameAddOptions.tShapeEdit.vertex do
                                local vertex  = tFrameAddOptions.tShapeEdit.vertex[i]  
                                vertex.x      = vertex.x + half_size_x
                                vertex.y      = vertex.y + half_size_y
                            end
                            tFrameAddOptions.tShapeEdit.max_size_x = tTexture.width
                            tFrameAddOptions.tShapeEdit.max_size_y = tTexture.height
                            tFrameAddOptions.tShapeEdit.index_over_vertex_input = 0
                            --print('Created shape total_vertex:',total_vertex,#tFrameAddOptions.tShapeEdit.vertex)
                            tMesh = nil
                        else
                            tUtil.showMessageWarn(tLang.L("could_not_get_shape_from_memory"), 2.5)
                            tFrameAddOptions.tShapeEdit = nil
                            tFrameAddOptions.bEditVertex = false
                        end
                    end
                    local step       =  1.0
                    local step_fast  =  100.0
                    local format     = "%.3f"
                    local flags      =  0
                    tFrameAddOptions.tShapeEdit.index_over_vertex_input = 0
                    if tImGui.TreeNode('##vertex_for_frame', tLang.L("vertex_edit")) then
                        for i=1, #tFrameAddOptions.tShapeEdit.vertex do
                            local vertex  = tFrameAddOptions.tShapeEdit.vertex[i] 
                            local label_x    = string.format('X%d',i)
                            local label_y    = string.format('Y%d',i)
                            
                            local result, fValue = tImGui.InputFloat(label_x, vertex.x, step, step_fast, format, flags)
                            if result then
                                if fValue > tFrameAddOptions.tShapeEdit.max_size_x then
                                    fValue = tFrameAddOptions.tShapeEdit.max_size_x
                                elseif fValue < 0 then
                                    fValue = 0
                                end
                                vertex.x = fValue
                            end
                            if tImGui.IsItemHovered(0) then
                                tFrameAddOptions.tShapeEdit.index_over_vertex_input = i
                            end
                            local result, fValue = tImGui.InputFloat(label_y, vertex.y, step, step_fast, format, flags)
                            if result then
                                if fValue > tFrameAddOptions.tShapeEdit.max_size_y then
                                    fValue = tFrameAddOptions.tShapeEdit.max_size_y
                                elseif fValue < 0 then
                                    fValue = 0
                                end
                                vertex.y = fValue
                            end
                            if tImGui.IsItemHovered(0) then
                                tFrameAddOptions.tShapeEdit.index_over_vertex_input = i
                            end
                        end
                        tImGui.TreePop()
                    end
                    if tFrameAddOptions.bAddAsSubset then
                        if tImGui.Button(tLang.L("add_subset_edited"), tSizeBtn) then
                            tFrameList.indexSelectedFrameNodeToExpand = tFrameList.indexSelectedFrameNode
                            local tFrame   = tFrameList[tFrameList.indexSelectedFrameNode]
                            local tTexture = tFrameAddOptions.tSelectedTexture
                            local tSubset  = newPrimitiveFrameFromFrameAddOptions(tTexture,tTexture.width,tTexture.height)
                            table.insert(tFrame.tSubsetList,tSubset)
                            bShowFrameList = true
                            unCollapse(tWindowsTitle.title_frame_list)
                            tUtil.showMessage('Edited Subset Added!',3)
                        end
                    else
                        if tImGui.Button(tLang.L("add_frame_edited"), tSizeBtn) then
                            local tTexture = tFrameAddOptions.tSelectedTexture
                            local tFrame   = newPrimitiveFrameFromFrameAddOptions(tTexture,tTexture.width,tTexture.height)
                            bShowFrameList = true
                            table.insert(tFrameList,tFrame)
                            unCollapse(tWindowsTitle.title_frame_list)
                            tUtil.showMessage('Edited Frame Added!',3)
                        end
                    end
                end
            else
                tUtil.showMessageWarn(tLang.L("no_texture_selected_edit_disabled"), 2.5)
                tFrameAddOptions.bEditVertex = false
            end
        end

        tImGui.Separator()

        local tSelectedTextures = getSelectedTexturesFromImageSelector(tTexturesToEditor)
        local label_textures    = string.format(tLang.L("textures_count_fmt"), #tSelectedTextures)
        tFrameAddOptions.tSelectedTexture = nil
        if tImGui.TreeNode('##textures_for_frame', label_textures) then
            for i=1, #tSelectedTextures do
                local flag_node      = 0
                local id_node        = string.format('##tex_%d',i)
                local tTexture       = tSelectedTextures[i]
                local new_width      = 50
                local sy             = new_width / tTexture.width  * tTexture.height
                local size           = {x=new_width,y=sy}
                local uv0            = {x=0,y=0}
                local uv1            = {x=1,y=1}
                local base_file_name = tTexture.base_file_name
                if tFrameAddOptions.iIndexSelectedNode == i then
                    tFrameAddOptions.tSelectedTexture = tTexture
                    flag_node  = tImGui.Flags('ImGuiTreeNodeFlags_Selected')
                end
                if tImGui.TreeNodeEx(base_file_name,flag_node,id_node) then
                    local pushed_color     = 0
                    if tImGui.IsItemClicked() then
                        tFrameAddOptions.iIndexSelectedNode = i
                    end
                    local winPos = tImGui.GetCursorScreenPos()
                    tImGui.AddRectFilled(winPos,{x = winPos.x + size.x, y = winPos.y + size.y},{r=1,g=1,b=1,a=1})
                    if tFrameAddOptions.iIndexSelectedNode == i then
                        tImGui.PushStyleColor(tImGui.Flags('ImGuiCol_ButtonHovered'), {r=0,g=0.8,b=0,a=1})
                        tImGui.PushStyleColor(tImGui.Flags('ImGuiCol_Button'), {r=0,g=1,b=0,a=1})
                        pushed_color = 2
                    end
                    if tImGui.ImageButton(string.format('frame_tex_%d', i), tTexture.id, size,uv0,uv1) then
                        tFrameAddOptions.iIndexSelectedNode       = i
                        tFrameAddOptions.bValidFrameSelected      = true
                        tFrameAddOptions.bShowFramePreview        = true
                        tFrameAddOptions.tSelectedTexture         = tTexture
                        tFrameAddOptions.tFramesEnableSpriteSheet = {}
                        unCollapse(tWindowsTitle.title_frame_preview)
                        tFrameAddOptions.iSizeFrameWidth = tFrameAddOptions.tSelectedTexture.width / tFrameAddOptions.iNumColumn
                        tFrameAddOptions.iSizeFrameHeight = tFrameAddOptions.tSelectedTexture.height / tFrameAddOptions.iNumLines 
                    end
                    if pushed_color > 0 then
                        tImGui.PopStyleColor(pushed_color)
                    end
                    tImGui.TreePop()
                end
            end
            tImGui.TreePop()
        end

        tImGui.Separator()

        tImGui.Text(tLang.L("subset_options"))
        tFrameAddOptions.bAddAsSubset = tImGui.Checkbox(tLang.L("add_as_subset"), tFrameAddOptions.bAddAsSubset, tImGui.Flags('ImGuiSelectableFlags_Disabled'))
        tImGui.Separator()
        tImGui.Text(tLang.L("single_frame_options"))
        if tFrameAddOptions.bAddAsSubset then
            if tFrameList.indexSelectedFrameNode and tFrameList.indexSelectedFrameNode <= #tFrameList and tFrameList.indexSelectedFrameNode > 0 then
                if tImGui.Button(tLang.L("add_subset"), tSizeBtn) then
                    if tFrameAddOptions.tSelectedTexture then
                        tFrameList.indexSelectedFrameNodeToExpand = tFrameList.indexSelectedFrameNode
                        local tFrame =  tFrameList[tFrameList.indexSelectedFrameNode]
                        local tSubset = newFrameFromFrameAddOptions(tFrameAddOptions.tSelectedTexture)
                        table.insert(tFrame.tSubsetList,tSubset)
                        bShowFrameList = true
                        unCollapse(tWindowsTitle.title_frame_list)
                        tUtil.showMessage('Subset Added!',3)
                    else
                        tUtil.showMessageWarn(tLang.L("no_texture_selected_tree"), 2.5)
                    end
                end
            else
                tFrameAddOptions.bAddAsSubset = false
                tUtil.showMessageWarn(tLang.L("no_frame_selected_frame_list"), 2.5)
            end
        else
            if tImGui.Button(tLang.L("add_selected"), tSizeBtn) then
                if tFrameAddOptions.tSelectedTexture then
                    local tFrame = newFrameFromFrameAddOptions(tFrameAddOptions.tSelectedTexture)
                    table.insert(tFrameList,tFrame)
                    tFrameList.indexSelectedFrameNodeToExpand = #tFrameList
                    bShowFrameList = true
                    unCollapse(tWindowsTitle.title_frame_list)
                    tUtil.showMessage('Frame Added!',3)
                else
                    tUtil.showMessageWarn(tLang.L("no_texture_selected_tree"), 2.5)
                end
            end
            if tImGui.Button(tLang.L("add_all"), tSizeBtn) then
                if hasTextureSelected(tTexturesToEditor) then
                    local tTextures = getSelectedTexturesFromImageSelector(tTexturesToEditor)
                    for i=1, #tTextures do
                        local tFrame = newFrameFromFrameAddOptions(tTextures[i])
                        table.insert(tFrameList,tFrame)
                    end
                    bShowFrameList = true
                    unCollapse(tWindowsTitle.title_frame_list)
                    tUtil.showMessage(string.format('Added %d Frame(s)!',#tTextures),3)
                else
                    tUtil.showMessageWarn(tLang.L("no_texture_selected"), 2.5)
                end
            end
        end

        tImGui.Separator()
        tImGui.Text('UV Map Options')
tFrameAddOptions.bInvertUFrameOptions = tImGui.Checkbox(tLang.L("invert_u"), tFrameAddOptions.bInvertUFrameOptions)
            tFrameAddOptions.bInvertVFrameOptions = tImGui.Checkbox(tLang.L("invert_v"), tFrameAddOptions.bInvertVFrameOptions)
        
        tImGui.Separator()

        if tFrameAddOptions.tSelectedTexture and tFrameAddOptions.iIndexPrimitiveType == 1 then --rectangles
            local step       =  0.5
            local step_fast  =  10
            local format     = "%.3f"
            local flags      =  0

            tImGui.Text(tLang.L("sprite_sheet_mode"))

            local result, iValue = tImGui.InputFloat(tLang.L("column"), tFrameAddOptions.iNumColumn, step, step_fast, format, flags)
            if result and iValue >= 1 and iValue < tFrameAddOptions.tSelectedTexture.width then
                tFrameAddOptions.iNumColumn = iValue
                tFrameAddOptions.iSizeFrameWidth = tFrameAddOptions.tSelectedTexture.width / tFrameAddOptions.iNumColumn
                tFrameAddOptions.iSizeFrameHeight = tFrameAddOptions.tSelectedTexture.height / tFrameAddOptions.iNumLines 
            end
            local result, iValue = tImGui.InputFloat(tLang.L("lines"), tFrameAddOptions.iNumLines, step, step_fast, format, flags)
            if result and iValue >= 1 and iValue < tFrameAddOptions.tSelectedTexture.height then
                tFrameAddOptions.iNumLines = iValue
                tFrameAddOptions.iSizeFrameWidth = tFrameAddOptions.tSelectedTexture.width / tFrameAddOptions.iNumColumn
                tFrameAddOptions.iSizeFrameHeight = tFrameAddOptions.tSelectedTexture.height / tFrameAddOptions.iNumLines 
            end

            local result, iValue = tImGui.InputFloat(tLang.L("marg_x"), tFrameAddOptions.iMarginX, step, step_fast, format, flags)
            if result and iValue >= 0 and iValue < tFrameAddOptions.tSelectedTexture.width then
                tFrameAddOptions.iMarginX = iValue
            end
            local result, iValue = tImGui.InputFloat(tLang.L("marg_y"), tFrameAddOptions.iMarginY, step, step_fast, format, flags)
            if result and iValue >= 0 and iValue < tFrameAddOptions.tSelectedTexture.height then
                tFrameAddOptions.iMarginY = iValue
            end

            local result, iValue = tImGui.InputFloat(tLang.L("space_x_label"), tFrameAddOptions.iSpacingx, step, step_fast, format, flags)
            if result and iValue >= 0 and iValue < tFrameAddOptions.tSelectedTexture.width then
                tFrameAddOptions.iSpacingx = iValue
            end
            local result, iValue = tImGui.InputFloat(tLang.L("space_y_label"), tFrameAddOptions.iSpacingy, step, step_fast, format, flags)
            if result and iValue >= 0 and iValue < tFrameAddOptions.tSelectedTexture.height then
                tFrameAddOptions.iSpacingy = iValue
            end
            tImGui.Text(tLang.L("expected_size_of_frame"))
            tImGui.SameLine()
            tImGui.HelpMarker(tLang.L("help_rectangle_not_square"))

            tFrameAddOptions.iRatioSelection = tImGui.RadioButton(tLang.L("lock_ratio_on_x"), tFrameAddOptions.iRatioSelection, 1)
            tFrameAddOptions.iRatioSelection = tImGui.RadioButton(tLang.L("lock_ratio_on_y"), tFrameAddOptions.iRatioSelection, 2)
            tFrameAddOptions.iRatioSelection = tImGui.RadioButton(tLang.L("lock_ratio_disabled"), tFrameAddOptions.iRatioSelection, 3)

            local bRatioOnXTextureLocked = (tFrameAddOptions.iRatioSelection == 1)
            local bRatioOnYTextureLocked = (tFrameAddOptions.iRatioSelection == 2)
            local bNoLock = (tFrameAddOptions.iRatioSelection == 3)

            local step       =  1
            local step_fast  =  10
            local format     = "%.3f"
            if bNoLock or bRatioOnXTextureLocked then
                local result, iValue = tImGui.InputFloat(tLang.L("width"), tFrameAddOptions.iSizeFrameWidth, step, step_fast, format, flags)
                if result and iValue > 0 then
                    tFrameAddOptions.iSizeFrameWidth = iValue
                    if bRatioOnXTextureLocked then
                        local iSizeFrameWidth = tFrameAddOptions.tSelectedTexture.width / tFrameAddOptions.iNumColumn
                        local iSizeFrameHeight = tFrameAddOptions.tSelectedTexture.height / tFrameAddOptions.iNumLines
                        local ratio = iSizeFrameHeight / iSizeFrameWidth
                        tFrameAddOptions.iSizeFrameHeight = tFrameAddOptions.iSizeFrameWidth * ratio
                    end
                end
            else
                tImGui.Text(string.format("%s: %.3f", tLang.L("width"), tFrameAddOptions.iSizeFrameWidth))
            end

            if bNoLock or bRatioOnYTextureLocked then
                local result, iValue = tImGui.InputFloat(tLang.L("height"), tFrameAddOptions.iSizeFrameHeight, step, step_fast, format, flags)
                if result and iValue > 0 then
                    tFrameAddOptions.iSizeFrameHeight = iValue
                    if bRatioOnYTextureLocked then
                        local iSizeFrameWidth = tFrameAddOptions.tSelectedTexture.width / tFrameAddOptions.iNumColumn
                        local iSizeFrameHeight = tFrameAddOptions.tSelectedTexture.height / tFrameAddOptions.iNumLines
                        local ratio = iSizeFrameWidth / iSizeFrameHeight
                        tFrameAddOptions.iSizeFrameWidth = tFrameAddOptions.iSizeFrameHeight * ratio
                    end
                end
            else
                tImGui.Text(string.format("%s: %.3f", tLang.L("height"), tFrameAddOptions.iSizeFrameHeight))
            end

            
            local tRects = calcRectForSpriteSheet(tFrameAddOptions.tSelectedTexture)
            if tRects == nil then
                tUtil.showMessageWarn(tLang.L("invalid_rectangles"), 2.5)
            else
                -- e.g, 3 x9 = 27 rectangles
                -- tFrameAddOptions.tFramesEnableSpriteSheet = {true,true,true,...27 times
                if #tFrameAddOptions.tFramesEnableSpriteSheet ~= #tRects then
                    while #tFrameAddOptions.tFramesEnableSpriteSheet < #tRects do
                        table.insert(tFrameAddOptions.tFramesEnableSpriteSheet,true)
                    end
                    while #tFrameAddOptions.tFramesEnableSpriteSheet > #tRects do
                        tFrameAddOptions.tFramesEnableSpriteSheet[#tFrameAddOptions.tFramesEnableSpriteSheet] = nil
                    end
                end

                local iTotalSelected = 0
                for i=1, #tFrameAddOptions.tFramesEnableSpriteSheet do
                    if tFrameAddOptions.tFramesEnableSpriteSheet[i] then
                        iTotalSelected = iTotalSelected + 1
                    end
                    tRects[i].index = i
                end

                local sFrameSubset = 'Frames'
                if tFrameAddOptions.bAddAsSubset then
                    sFrameSubset   = 'Subsets'
                end
                local sSelectedFrames  = string.format('%s (%d/%d) %s', tLang.L("add_label"), iTotalSelected, #tFrameAddOptions.tFramesEnableSpriteSheet, sFrameSubset)
                
                if tFrameAddOptions.bAddAsSubset then
                    if tImGui.Button(sSelectedFrames, tSizeBtn) then
                        if tFrameAddOptions.tSelectedTexture then
                            local iTotalSubsetAdded = 0
                            local tTexture  = tFrameAddOptions.tSelectedTexture
                            local tFrame    = tFrameList[tFrameList.indexSelectedFrameNode]
                            tFrameList.indexSelectedFrameNodeToExpand = tFrameList.indexSelectedFrameNode

                            local tRectsSorted = {}
                            if tFrameAddOptions.iSortBySelection == 1 then
                                --sort by X and Y
                                for i=1, #tRects do
                                    if tFrameAddOptions.tFramesEnableSpriteSheet[tRects[i].index] then
                                        table.insert(tRectsSorted,tRects[i])
                                    end
                                end
                                table.sort(tRectsSorted, function(a,b) 
                                    if a.tMin.x == b.tMin.x then
                                        return a.tMin.y < b.tMin.y
                                    end
                                    return a.tMin.x < b.tMin.x 
                                end)
                            elseif tFrameAddOptions.iSortBySelection == 2 then
                                --sort by Y and X
                                for i=1, #tRects do
                                    if tFrameAddOptions.tFramesEnableSpriteSheet[tRects[i].index] then
                                        table.insert(tRectsSorted,tRects[i])
                                    end
                                end
                                table.sort(tRectsSorted, function(a,b)
                                    if a.tMin.y == b.tMin.y then
                                        return a.tMin.x < b.tMin.x
                                    end 
                                    return a.tMin.y < b.tMin.y
                                end)
                            end

                            for i=1, #tRectsSorted do
                                if tFrameAddOptions.tFramesEnableSpriteSheet[tRectsSorted[i].index] then -- sanity check, already checked while sorting
                                    local tSubset = newRectFrameFromFrameAddOptions(tTexture,tRectsSorted[i].tMin,tRectsSorted[i].tMax)
                                    table.insert(tFrame.tSubsetList,tSubset)
                                    iTotalSubsetAdded = iTotalSubsetAdded + 1
                                end
                            end
                            if iTotalSubsetAdded > 0 then
                                bShowFrameList = true
                                unCollapse(tWindowsTitle.title_frame_list)
                                tUtil.showMessage(string.format('Added %d Subset(s)!',iTotalSubsetAdded),3)
                            else
                                tUtil.showMessageWarn(tLang.L("no_subset_enabled"), 2.5)
                            end
                        end
                    end
                elseif tImGui.Button(sSelectedFrames, tSizeBtn) then
                    if tFrameAddOptions.tSelectedTexture then
                        local iTotalFrameAdded = 0
                        local tTexture = tFrameAddOptions.tSelectedTexture
                        local tRectsSorted = {}
                        if tFrameAddOptions.iSortBySelection == 1 then
                            --sort by X and Y
                            for i=1, #tRects do
                                if tFrameAddOptions.tFramesEnableSpriteSheet[tRects[i].index] then
                                    table.insert(tRectsSorted,tRects[i])
                                end
                            end
                            table.sort(tRectsSorted, function(a,b) 
                                if a.tMin.x == b.tMin.x then
                                    return a.tMin.y < b.tMin.y
                                end
                                return a.tMin.x < b.tMin.x 
                            end)
                        elseif tFrameAddOptions.iSortBySelection == 2 then
                            --sort by Y and X
                            for i=1, #tRects do
                                if tFrameAddOptions.tFramesEnableSpriteSheet[tRects[i].index] then
                                    table.insert(tRectsSorted,tRects[i])
                                end
                            end
                            table.sort(tRectsSorted, function(a,b)
                                if a.tMin.y == b.tMin.y then
                                    return a.tMin.x < b.tMin.x
                                end 
                                return a.tMin.y < b.tMin.y
                            end)
                        end

                        for i=1, #tRectsSorted do
                            if tFrameAddOptions.tFramesEnableSpriteSheet[tRectsSorted[i].index] then -- sanity check, already checked while sorting
                                local tFrame = newRectFrameFromFrameAddOptions(tTexture,tRectsSorted[i].tMin,tRectsSorted[i].tMax)
                                table.insert(tFrameList,tFrame)
                                iTotalFrameAdded = iTotalFrameAdded + 1
                            end
                        end
                        if iTotalFrameAdded > 0 then
                            bShowFrameList = true
                            unCollapse(tWindowsTitle.title_frame_list)
                            tUtil.showMessage(string.format('Added %d Frame(s)!',iTotalFrameAdded),3)
                        else
                            tUtil.showMessageWarn(tLang.L("no_frame_enabled"), 2.5)
                        end
                    else
                        tUtil.showMessageWarn(tLang.L("no_texture_selected_tree"), 2.5)
                    end
                end

                tFrameAddOptions.iSortBySelection = tImGui.RadioButton(string.format(tLang.L("add_sorted_by_x_fmt"), sFrameSubset), tFrameAddOptions.iSortBySelection, 1)
                tFrameAddOptions.iSortBySelection = tImGui.RadioButton(string.format(tLang.L("add_sorted_by_y_fmt"), sFrameSubset), tFrameAddOptions.iSortBySelection, 2)

                if tImGui.TreeNode('##select_frames_from_sprite_sheet', string.format("%s %s", sFrameSubset, tLang.L("options"))) then
                    tFrameAddOptions.iFramesEnableSpriteSheetHover = 0
                    if tImGui.Button(tLang.L("include_all"), tSizeBtn) then
                        for i=1, #tFrameAddOptions.tFramesEnableSpriteSheet do
                            tFrameAddOptions.tFramesEnableSpriteSheet[i] = true
                        end
                        tFrameAddOptions.bShowFramePreview        = true
                        unCollapse(tWindowsTitle.title_frame_preview)
                    end
                    if tImGui.Button(tLang.L("exclude_all"), tSizeBtn) then
                        for i=1, #tFrameAddOptions.tFramesEnableSpriteSheet do
                            tFrameAddOptions.tFramesEnableSpriteSheet[i] = false
                        end
                        tFrameAddOptions.bShowFramePreview        = true
                        unCollapse(tWindowsTitle.title_frame_preview)
                    end
                    if tImGui.Button(tLang.L("invert_selection"), tSizeBtn) then
                        for i=1, #tFrameAddOptions.tFramesEnableSpriteSheet do
                            tFrameAddOptions.tFramesEnableSpriteSheet[i] = not tFrameAddOptions.tFramesEnableSpriteSheet[i]
                        end
                        tFrameAddOptions.bShowFramePreview        = true
                        unCollapse(tWindowsTitle.title_frame_preview)
                    end
                    
                    for i=1, #tFrameAddOptions.tFramesEnableSpriteSheet do
                        local str = string.format('%s #%d',sFrameSubset,i)
                        tFrameAddOptions.tFramesEnableSpriteSheet[i] = tImGui.Checkbox(str,tFrameAddOptions.tFramesEnableSpriteSheet[i])
                        if tImGui.IsItemHovered(0) then
                            tFrameAddOptions.iFramesEnableSpriteSheetHover = i
                        end
                    end
                    tImGui.TreePop()
                end
            end
        end
    end
    tImGui.End()
    if closed_clicked then
        tFrameAddOptions:reset()
    end
end

function getShapeViewForAnim(tFrame)
    local sTexHash
    if mbm.get('USE_DIRECTX9') then
        sTexHash = string.format('view:%s', makeHashStringForAnimImage(tFrame, 0))
    else
        sTexHash = string.format('%dx%d', math.floor(tFrame.width),math.floor(tFrame.height))
    end
    local cached = tAnimationOptions.tShapeAnimations[sTexHash]
    if cached and cached.bRender2TexturePreview ~= true then
        cached:destroy()
        tAnimationOptions.tShapeAnimations[sTexHash] = nil
    end
    if tAnimationOptions.tShapeAnimations[sTexHash] == nil then
        local x,y      = tFrame.width / 0.5, tFrame.height / 0.5
        local tVertex  = {-x,-y,  -x,y,  x,-y,  x,y}
        local tIndex   = {1,2,3, 3,2,4}
        local tUv
        if mbm.get('USE_DIRECTX9') or mbm.get('USE_DIRECTX11') or mbm.get('USE_METAL') then
            tUv = {0,1, 0,0, 1,1, 1,0}
        else
            tUv = {0,0, 0,1, 1,0, 1,1}
        end
        local nickName = getUniqueNickName()
        local tShape   = shape:new('2dw')
        tShape:createIndexed(tVertex,tIndex,tUv,nickName)
        tShape:setPos(0,0,0)
        tShape.bRender2TexturePreview = true
        tShape.sPreviewTextureNick = nil
        tAnimationOptions.tShapeAnimations[sTexHash] = tShape
    end
    return tAnimationOptions.tShapeAnimations[sTexHash]
end

function getFrameIndexForAnimImage(tFrame)
    for i=1, #tFrameList do
        if tFrameList[i] == tFrame then
            return i
        end
    end
    return 0
end

function makeHashStringForAnimImage(tFrame, iNumImage)
    local generation = tAnimationOptions.iPreviewGeneration or 0
    local indexFrame = getFrameIndexForAnimImage(tFrame)
    local sTexHash = string.format('%d:%d:%d:%dx%d', generation, iNumImage, indexFrame, math.floor(tFrame.width),math.floor(tFrame.height))
    return sTexHash
end

function prepareShapeForDynamicPreview(tShape)
    if tShape == nil then
        return
    end
    if tShape.bFirstRender then
        tShape.bKeepVisibleOnFirstRender = true
    end
    tShape.visible = true
    tShape:onRender(onRenderShape)
    tShape.visible = true
end

function setFramePartPosForDynamicPreview(tPart, zOrder)
    if tPart == nil or tPart.tShape == nil then
        return
    end
    -- Keep transparent preview quads at distinct depths inside render2texture.
    tPart.tShape:setPos(-tPart.tPivot.x, -tPart.tPivot.y, zOrder or 0)
end

function getFrameSubsetZForDynamicPreview(indexSubset)
    return -indexSubset * 0.01
end

function getTextureInfoForAnimImage(tFrame, iNumImage)
    local sTexHash = makeHashStringForAnimImage(tFrame, iNumImage)
    local tRender  = tAnimationOptions.tDynamicAnims[sTexHash]
    local verbosePreview = tFrameBulkOptions and tFrameBulkOptions.bDebugPreviewVerbose == true
    local shouldLogPreview = bulkDiagnosticsEnabled() and
                             (verbosePreview or tAnimationOptions.tPreviewDebugHashes[sTexHash] ~= true)
    --it will not render the frame twice, thats why we return the same previous frame
    if iNumImage == 2 and tAnimationOptions.iFrameStart == tAnimationOptions.iFrameStop then
        sTexHash = makeHashStringForAnimImage(tFrame, 1)
        tRender  = tAnimationOptions.tDynamicAnims[sTexHash]
        if tRender == nil then
            return getTextureInfoForAnimImage(tFrame, 1)
        end
        return tRender.tTextureInfo, tRender.nick_name
    elseif iNumImage == 3 and tAnimationOptions.iFrameStart == tAnimationOptions.iCurrentFrame then
        sTexHash = makeHashStringForAnimImage(tFrame, 1)
        tRender  = tAnimationOptions.tDynamicAnims[sTexHash]
        if tRender == nil then
            return getTextureInfoForAnimImage(tFrame, 1)
        end
        return tRender.tTextureInfo, tRender.nick_name
    elseif iNumImage == 3 and tAnimationOptions.iFrameStop == tAnimationOptions.iCurrentFrame then
        sTexHash = makeHashStringForAnimImage(tFrame, 2)
        tRender  = tAnimationOptions.tDynamicAnims[sTexHash]
        if tRender == nil then
            return getTextureInfoForAnimImage(tFrame, 2)
        end
        return tRender.tTextureInfo, tRender.nick_name
    end

    if shouldLogPreview then
        local indexFrame = getFrameIndexForAnimImage(tFrame)
        bulkDiagnosticPrint('preview request image=%d hash=%s frame=%d generation=%d existing_render=%s current_anim_frame=%d anim_range=%d..%d',
                            iNumImage,
                            sTexHash,
                            indexFrame,
                            tAnimationOptions.iPreviewGeneration or 0,
                            diagnosticBool(tRender ~= nil),
                            tAnimationOptions.iCurrentFrame or -1,
                            tAnimationOptions.iFrameStart or -1,
                            tAnimationOptions.iFrameStop or -1)
        diagnosticFrameSummary('preview frame before add', indexFrame, tFrame)
        diagnosticFrameGeometrySummary('preview geometry', indexFrame, tFrame)
    end

    if tRender == nil then
        tRender = render2texture:new('2dw')
        local bSuccess,nick_name, tTextureInfo = tRender:create(math.floor(tFrame.width),math.floor(tFrame.height),true,sTexHash)
        if bSuccess and tTextureInfo then
            tRender.tTextureInfo = tTextureInfo
            tRender.nick_name = nick_name
            bulkDiagnosticPrint('preview render created hash=%s nick=%s size=%dx%d',
                                sTexHash,
                                tostring(nick_name),
                                math.floor(tFrame.width),
                                math.floor(tFrame.height))
        else
            print('error','Could not create dynamic texture!',sTexHash)
            tUtil.showMessageWarn(string.format(tLang.L("could_not_create_dynamic_texture_fmt"), sTexHash))
            bulkDiagnosticPrint('preview render create failed hash=%s size=%dx%d success=%s texture_info=%s',
                                sTexHash,
                                math.floor(tFrame.width),
                                math.floor(tFrame.height),
                                diagnosticBool(bSuccess),
                                tostring(tTextureInfo))
        end
        tRender:enableFrame(false)
        tRender:setColor(0,0,0,0)
        tRender.bFrameObjectsPrepared = false
        tAnimationOptions.tDynamicAnims[sTexHash] = tRender
    end

    tRender.visible       = true
    prepareShapeForDynamicPreview(tFrame.tShape)
    setFramePartPosForDynamicPreview(tFrame, 0)
    -- DirectX9 can keep stale render-target membership/state for these cached dynamic preview textures.
    local rebuildFrameObjects = tRender.bFrameObjectsPrepared ~= true or mbm.get('USE_DIRECTX9')
    local addedMain = true
    if rebuildFrameObjects then
        tRender:clear()
        tRender.bFrameObjectsPrepared = false
        addedMain = tRender:add(tFrame.tShape)
    end
    local addedSubsets = 0
    for i=1, #tFrame.tSubsetList do
        local tSubset = tFrame.tSubsetList[i]
        prepareShapeForDynamicPreview(tSubset.tShape)
        setFramePartPosForDynamicPreview(tSubset, getFrameSubsetZForDynamicPreview(i))
        if rebuildFrameObjects == false or tRender:add(tSubset.tShape) then
            addedSubsets = addedSubsets + 1
        end
    end
    tRender.bFrameObjectsPrepared = true
    if shouldLogPreview then
        bulkDiagnosticPrint('preview add complete hash=%s added_main=%s added_subsets=%d/%d prepared=%s rebuild=%s render_visible=%s texture_info=%s nick=%s',
                            sTexHash,
                            diagnosticBool(addedMain),
                            addedSubsets,
                            #tFrame.tSubsetList,
                            diagnosticBool(tRender.bFrameObjectsPrepared),
                            diagnosticBool(rebuildFrameObjects),
                            diagnosticBool(tRender.visible),
                            tostring(tRender.tTextureInfo),
                            tostring(tRender.nick_name))
        tAnimationOptions.tPreviewDebugHashes[sTexHash] = true
    end
    return tRender.tTextureInfo, tRender.nick_name
end

function applyZoomFrameAnimation()
    local tUvZoom = tAnimationOptions.tUvZoom
    if tImGui.IsItemHovered(0) and keyControlPressed then
        local zoom = tImGui.GetZoom()
        if zoom ~= 0 then
            local inc = (zoom * 0.02)
            tUvZoom.uv0.x = tUvZoom.uv0.x + inc
            tUvZoom.uv0.y = tUvZoom.uv0.y - inc

            if tUvZoom.uv0.x < 0.0 then
                tUvZoom.uv0.x = 0.0
            elseif tUvZoom.uv0.x > 0.48 then
                tUvZoom.uv0.x = 0.48
            end

            if tUvZoom.uv0.y < 0.52 then
                tUvZoom.uv0.y = 0.52
            elseif tUvZoom.uv0.y > 1 then
                tUvZoom.uv0.y = 1
            end

            tUvZoom.uv1.x = 1 - tUvZoom.uv0.x
            tUvZoom.uv1.y = 1 - tUvZoom.uv0.y
        end
    end
end

function addDynamicTextureToImGuiImage(tFrame,winSize,padding,iNumImage)
    local iW, iH          = mbm.getRealSizeScreen()
    local bg_col          = {r=0,g=0,b=0,a=0}
    local tint_col        = {r=1,g=1,b=1,a=1}
    if tFrame == nil or tFrame.width == nil or tFrame.height == nil then
        return false
    end
    local new_width       = math.min(tFrame.width, winSize.x - padding.x)
    local sy              = new_width / tFrame.width  * tFrame.height
    local size            = {x = math.min(new_width,iW), y = math.min(sy,iH) }
    local tTextureInfo, _ = getTextureInfoForAnimImage(tFrame, iNumImage)
    local bFlipV          = mbm.get('USE_DIRECTX9') or mbm.get('USE_DIRECTX11') or mbm.get('USE_METAL')
    tImGui.Image(tTextureInfo,size,tAnimationOptions.tUvZoom.uv0,tAnimationOptions.tUvZoom.uv1,bg_col,tint_col,bFlipV)
    applyZoomFrameAnimation()
    tImGui.HelpMarker(tLang.L("help_control_scroll_zoom"))
    return true
end

function showAnimationAdd(delta)

    tAnimationOptions:disableTextureAnimations()
    setAllFrameAsNotVisible()
    tLineSprite.visible      = false
    if #tFrameList > 0 then
        local width        = 230
        local tSizeBtn     = {x=width - 30,y=0}
        local x_pos, y_pos = 0, 0
        tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_animation,x_pos,y_pos,width)
        shouldICollapse(tWindowsTitle.title_animation)
        tImGui.PushStyleVar('ImGuiStyleVar_WindowMinSize',{x = width, y= width})
        local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_animation), true, 0)
        if tAnimationOptions.iFrameStart <= 0 then
            tAnimationOptions.iFrameStart = 1
        end
        if tAnimationOptions.iFrameStop <= 0 then
            tAnimationOptions.iFrameStop = 1
        end
        if tAnimationOptions.iFrameStart > #tFrameList then
            tAnimationOptions.iFrameStart = #tFrameList
        end
        if tAnimationOptions.iFrameStop > #tFrameList then
            tAnimationOptions.iFrameStop = #tFrameList
        end
        if tAnimationOptions.iFrameStart > tAnimationOptions.iFrameStop then
            tAnimationOptions.iFrameStop = tAnimationOptions.iFrameStart
        end
        if tAnimationOptions.iCurrentFrame < tAnimationOptions.iFrameStart or
           tAnimationOptions.iCurrentFrame > tAnimationOptions.iFrameStop then
            tAnimationOptions.iCurrentFrame = tAnimationOptions.iFrameStart
        end
        local indexFrame = tAnimationOptions:updateAnimation(delta)
        if indexFrame < 1 or indexFrame > #tFrameList or tFrameList[indexFrame] == nil then
            indexFrame = tAnimationOptions.iFrameStart
            tAnimationOptions.iCurrentFrame = indexFrame
        end
        if is_opened then
            tImGui.Text(tLang.L("add_animation_label"))
            local v_min     = 1
            local v_max     = #tFrameList
            local winSize   = tImGui.GetWindowSize()
            local animWidth = winSize.x -30
            
            
            local tFrameStart    = tFrameList[tAnimationOptions.iFrameStart]
            local tFrameStop     = tFrameList[tAnimationOptions.iFrameStop]
            local padding        = tImGui.GetStyle('DisplayWindowPadding')
            local sy_visible     = select(2,tImGui.IsScrollVisible())
            if sy_visible then
                padding.x = padding.x + tImGui.GetStyle('ScrollbarSize')
            end
            tUtil.pushResponsiveItemWidth(animWidth)
            local result, iValue = tImGui.SliderInt(tLang.L("start_frame") .. '##Start', tAnimationOptions.iFrameStart, v_min, v_max, "Start Frame %d")
            tImGui.PopItemWidth()
            if result then
                tAnimationOptions.iFrameStart = iValue
                if tAnimationOptions.iFrameStop < iValue then
                    tAnimationOptions.iFrameStop = iValue
                end
            end
            
            addDynamicTextureToImGuiImage(tFrameStart,winSize,padding,1)

            tUtil.pushResponsiveItemWidth(animWidth)
            local result, iValue = tImGui.SliderInt(tLang.L("stop_frame") .. '##Stop', tAnimationOptions.iFrameStop, v_min, v_max, "Stop Frame %d")
            tImGui.PopItemWidth()
            if result then
                tAnimationOptions.iFrameStop  = iValue
                if tAnimationOptions.iFrameStart > iValue then
                    tAnimationOptions.iFrameStart = iValue
                end
            end
            addDynamicTextureToImGuiImage(tFrameStop,winSize,padding,2)
            tUtil.pushResponsiveItemWidth(200)
            tImGui.Separator()
            tImGui.Text(string.format(tLang.L("current_frame_fmt"), tostring(indexFrame)))
            tImGui.Text(string.format("%s: %.3f", tLang.L("current_time"), tAnimationOptions.iTimeAnimSimulation))
            
            tImGui.Separator()
            tImGui.Text(tLang.L("type_of_animation"))
            local ret, current_item, item = tImGui.Combo('##ComboAnim' , tAnimationOptions.iTypeAnim, tAnimationOptions.tAnimTypes)
            if ret then
                tAnimationOptions.iTypeAnim = current_item
            end
            
            if tImGui.Button(tLang.L("restart_animation_btn2"), tSizeBtn) then
                tAnimationOptions:restartAnim()
            end

            tImGui.Separator()
            tImGui.Text('Time Between Frames:')
            local step       =  0.01
            local step_fast  =  0.1
            local format     = "%.3f"
            local flags      =  0
            local result, fValue = tImGui.InputFloat('##TimeFrame', tAnimationOptions.fTimeFrame, step, step_fast,format,flags)
            if result then
                if fValue >=0 and fValue <= 999999 then
                    tAnimationOptions.fTimeFrame = fValue
                end
            end
            
            local tFrame             = tFrameList[indexFrame]
            local id, nick_name      = getTextureInfoForAnimImage(tFrame, 3)
            local alpha              = true
            local stage              = 1
            local tShapeAnimations   = getShapeViewForAnim(tFrame)
            tShapeAnimations.visible = true
            if tShapeAnimations.sPreviewTextureNick ~= nick_name then
                tShapeAnimations:setTexture(nick_name,alpha,stage)
                tShapeAnimations.sPreviewTextureNick = nick_name
            end
            
            tShapeAnimations:setScale(tAnimationOptions.tScaleAnim.sx,tAnimationOptions.tScaleAnim.sy)
            tShapeAnimations:setPos(0,0,0)

            tImGui.Separator()
            tImGui.Text(tLang.L("scale_of_preview"))
            local result, fValue = tImGui.InputFloat('##ScaleAnimPreview', tAnimationOptions.tScaleAnim.sx, step, step_fast,format,flags)
            if result then
                if fValue >=0 and fValue <= 10 then
                    tAnimationOptions.tScaleAnim.sx = fValue
                    tAnimationOptions.tScaleAnim.sy = fValue
                end
            end

            tImGui.Separator()
            tImGui.Text(tLang.L("name_colon"))
            local label      = '##NameAnim'
            local hint       = '<Max 32 Characters>'
            local flags      = 0
            
            local modified , sNewText = tImGui.InputTextWithHint(label,tAnimationOptions.sNameAnim,hint,flags)
            if modified then
                if sNewText:len() > 32 then
                    sNewText = sNewText:sub(1,32)
                end
                tAnimationOptions.sNameAnim = sNewText
            end

            tImGui.Separator()

            if tImGui.Button(tLang.L("add_animation_btn"), tSizeBtn) then
                local tAnim = {}
                tAnim.sNameAnim    = tAnimationOptions.sNameAnim
                tAnim.fTimeFrame   = tAnimationOptions.fTimeFrame
                tAnim.iTypeAnim    = tAnimationOptions.iTypeAnim
                tAnim.iFrameStart  = tAnimationOptions.iFrameStart
                tAnim.iFrameStop   = tAnimationOptions.iFrameStop
                table.insert(tAnimationList,tAnim)
                tUtil.showMessage('Animation added successfully!')
            end

            tImGui.Separator()

            tImGui.PopItemWidth()

            if tImGui.TreeNode('##Animations', string.format("%s (%d)", tLang.L("animations"), #tAnimationList)) then
                local flag_node      = 0
                local tSizeBtn     = {x=0,y=0}
                for i=1, #tAnimationList do
                    local tAnim    = tAnimationList[i]
                    local id_node  = string.format('##anim %s %d',tAnim.sNameAnim,i)
                    
                    if tImGui.TreeNodeEx(tAnim.sNameAnim,flag_node,id_node) then
                        if tImGui.BeginPopupContextItem("Options Frame List") then
                            if tImGui.Selectable("Delete Animation") then
                                table.remove(tAnimationList,i)
                                tImGui.EndPopup()
                                tImGui.TreePop()
                                break
                            end
                            tImGui.EndPopup()
                        end
                        tImGui.Text(string.format("%s: %d", tLang.L("start_frame"), tAnim.iFrameStart))
                        tImGui.Text(string.format("%s: %d", tLang.L("stop_frame"), tAnim.iFrameStop))
                        tImGui.Text(string.format("%s: %s", tLang.L("type"), tAnimationOptions.tAnimTypes[tAnim.iTypeAnim]))
                        tImGui.Text(string.format("%s: %.3f", tLang.L("time_label"), tAnim.fTimeFrame))

                        if isAnimationValid(tAnim) == false then
                            local color         = {r=1,g=0,b=0,a=1}
                            local text          = 'Invalid!'
                            tImGui.TextColored(color, text)
                            tImGui.SameLine()
                            tImGui.HelpMarker(tLang.L("help_animation_invalid"))
                            if tImGui.Button(tLang.L("delete_btn"), tSizeBtn) then
                                table.remove(tAnimationList,i)
                                tImGui.TreePop()
                                break
                            end
                        end
                        if tImGui.Button(tLang.L("select_this_animation"), tSizeBtn) then
                            tAnimationOptions.sNameAnim   = tAnim.sNameAnim
                            tAnimationOptions.fTimeFrame  = tAnim.fTimeFrame
                            tAnimationOptions.iTypeAnim   = tAnim.iTypeAnim
                            tAnimationOptions.iFrameStart = tAnim.iFrameStart
                            tAnimationOptions.iFrameStop  = tAnim.iFrameStop
                            tAnimationOptions:restartAnim()
                            invalidateAnimationPreviewCache()
                            bulkDiagnosticPrint('animation selected name=%s range=%d..%d current_frame=%d type=%s',
                                                tostring(tAnimationOptions.sNameAnim),
                                                tAnimationOptions.iFrameStart or -1,
                                                tAnimationOptions.iFrameStop or -1,
                                                tAnimationOptions.iCurrentFrame or -1,
                                                tostring(tAnimationOptions.tAnimTypes[tAnimationOptions.iTypeAnim]))
                        end
                        if tImGui.Button(tLang.L("apply_current_options"), tSizeBtn) then
                            tAnim.sNameAnim   = tAnimationOptions.sNameAnim
                            tAnim.fTimeFrame  = tAnimationOptions.fTimeFrame
                            tAnim.iTypeAnim   = tAnimationOptions.iTypeAnim
                            tAnim.iFrameStart = tAnimationOptions.iFrameStart
                            tAnim.iFrameStop  = tAnimationOptions.iFrameStop
                            invalidateAnimationPreviewCache()
                        end
                        tImGui.TreePop()
                    end
                end
                tImGui.TreePop()
            end
            
        end
        tImGui.End()
        tImGui.PopStyleVar(1)

        if closed_clicked then
            tAnimationOptions:reset()
            closeAnimationWindow()
            setAllFrameAsNotVisible()
            tex_alpha_pattern.visible = false
        end
    else
        closeAnimationWindow()
        tUtil.showMessageWarn(tLang.L("no_frame_for_animation"))
    end
end

function showAdvancedOptions()
    
    local width        = 300
    local height       = 230
    local iW, iH       = mbm.getRealSizeScreen()
    local tPosWin      = {x = iW / 2 - width / 2, y = iH / 2 - height / 2}
    tImGui.SetNextWindowSize({x = width, y = height},tImGui.Flags('ImGuiCond_Once'))
    tImGui.SetNextWindowPos(tPosWin , tImGui.Flags('ImGuiCond_Once'))

    shouldICollapse(tWindowsTitle.title_advanced_options)
    tImGui.PushStyleVar('ImGuiStyleVar_WindowMinSize',{x = width, y= height})
    local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_advanced_options), true, 0)
    if is_opened then

        tUtil.pushResponsiveItemWidth(270)
        tImGui.Text(tLang.L("mode_draw"))
        local ret, current_item, item = tImGui.Combo('##ModeDraw', tSaveBinaryOptions.indexModeDraw, tSaveBinaryOptions.tModeDrawList)
        if ret then
            tSaveBinaryOptions.indexModeDraw = current_item
        end
        
        tImGui.Text(tLang.L("cull_face"))
        local ret, current_item, item = tImGui.Combo('##CullFace', tSaveBinaryOptions.indexCullFace, tSaveBinaryOptions.tCullFaceList)
        if ret then
            tSaveBinaryOptions.indexCullFace = current_item
        end

        tImGui.Text(tLang.L("front_face"))
        local ret, current_item, item = tImGui.Combo('##FrontFace', tSaveBinaryOptions.indexFrontFace, tSaveBinaryOptions.tFrontFaceList)
        if ret then
            tSaveBinaryOptions.indexFrontFace = current_item
        end

        tImGui.Text(tLang.L("stride"))
        local ret, current_item, item = tImGui.Combo('##Stride', tSaveBinaryOptions.indexStride, {'2 (x,y)', '3 (x,y,z)'})
        if ret then
            if current_item == 1 then
                tSaveBinaryOptions.stride = 2
            elseif current_item == 2 then
                tSaveBinaryOptions.stride = 3
            else
                print('error','Unexpected stride index')
            end
            tSaveBinaryOptions.indexStride = current_item
        end

        tImGui.Separator()

        if tImGui.Button(tLang.L("reset_to_default_options"), tUtil.getResponsiveItemSize(270)) then
            tSaveBinaryOptions.indexFrontFace       = 1
            tSaveBinaryOptions.indexModeDraw        = 1
            tSaveBinaryOptions.indexCullFace        = 2
            tSaveBinaryOptions.stride               = 2
            tSaveBinaryOptions.indexStride          = 1
        end

        tImGui.PopItemWidth()
    end
    tImGui.End()
    tImGui.PopStyleVar(1)

    if closed_clicked then
        bShowAdvancedOptions = false
    end
end



function updatePhysics(tLinesPhysics,tPhysic)
    
    local function setupPhysics(tLinesPhysics,tLines,tPhysic)
        tLinesPhysics:set(tLines,1)
        tLinesPhysics.tPhysic = tPhysic
    end
    
    if tPhysic.type == 'cube' then
        local x       = tPhysic.x
        local y       = tPhysic.y
        local half_x  = tPhysic.width  * 0.5
        local half_y  = tPhysic.height * 0.5

        local tLines = {-half_x, - half_y,
                        -half_x,   half_y,
                         half_x,   half_y,
                         half_x, - half_y,
                        -half_x, - half_y}
        tLinesPhysics:setPos(x,y)
        setupPhysics(tLinesPhysics,tLines,tPhysic)
    elseif tPhysic.type == 'sphere' then
        local x       = tPhysic.x
        local y       = tPhysic.y
        local ray     = tPhysic.ray
        local tLines  = {}
        for j=0, 360 do
            local radian = math.rad(j)
            table.insert(tLines,math.sin(radian) * ray)
            table.insert(tLines,math.cos(radian) * ray)
        end
        tLinesPhysics:setPos(x,y)
        setupPhysics(tLinesPhysics,tLines,tPhysic)
    elseif tPhysic.type == 'triangle' then
        local x       = tPhysic.x
        local y       = tPhysic.y
        local tLines  = {}
        table.insert(tLines,tPhysic.a.x)
        table.insert(tLines,tPhysic.a.y)
        table.insert(tLines,tPhysic.b.x)
        table.insert(tLines,tPhysic.b.y)
        table.insert(tLines,tPhysic.c.x)
        table.insert(tLines,tPhysic.c.y)
        table.insert(tLines,tPhysic.a.x)
        table.insert(tLines,tPhysic.a.y)
        tLinesPhysics:setPos(x,y)
        setupPhysics(tLinesPhysics,tLines,tPhysic)
    elseif tPhysic.type == 'convex_polyhedron_8' or tPhysic.type == 'complex' then
        local x       = tPhysic.x
        local y       = tPhysic.y
        local tLines  = {}
        
        table.insert(tLines,tPhysic.a.x)
        table.insert(tLines,tPhysic.a.y)
        table.insert(tLines,tPhysic.b.x)
        table.insert(tLines,tPhysic.b.y)
        table.insert(tLines,tPhysic.c.x)
        table.insert(tLines,tPhysic.c.y)
        table.insert(tLines,tPhysic.d.x)
        table.insert(tLines,tPhysic.d.y)
        table.insert(tLines,tPhysic.a.x)
        table.insert(tLines,tPhysic.a.y)
        table.insert(tLines,tPhysic.e.x)
        table.insert(tLines,tPhysic.e.y)
        table.insert(tLines,tPhysic.f.x)
        table.insert(tLines,tPhysic.f.y)
        table.insert(tLines,tPhysic.b.x)
        table.insert(tLines,tPhysic.b.y)
        table.insert(tLines,tPhysic.f.x)
        table.insert(tLines,tPhysic.f.y)
        table.insert(tLines,tPhysic.g.x)
        table.insert(tLines,tPhysic.g.y)
        table.insert(tLines,tPhysic.h.x)
        table.insert(tLines,tPhysic.h.y)
        table.insert(tLines,tPhysic.d.x)
        table.insert(tLines,tPhysic.d.y)
        table.insert(tLines,tPhysic.c.x)
        table.insert(tLines,tPhysic.c.y)
        table.insert(tLines,tPhysic.g.x)
        table.insert(tLines,tPhysic.g.y)
        table.insert(tLines,tPhysic.h.x)
        table.insert(tLines,tPhysic.h.y)
        table.insert(tLines,tPhysic.e.x)
        table.insert(tLines,tPhysic.e.y)
        tLinesPhysics:setPos(x,y)
        setupPhysics(tLinesPhysics,tLines,tPhysic)
    else
        print('error','line', 'Type unexpected of physics',tPhysic.type)
    end
    
end

function addPhysics(tShape)
    tShape:setScale(0,0)

    local function newPhysicsLine(tLines,tPhysic)
        local tLinesPhysics   = line:new('2dw')
        tLinesPhysics.visible = false
        tLinesPhysics:add(tLines)
        tLinesPhysics:setColor(0,0,1)
        tLinesPhysics.tPhysic = tPhysic
        table.insert(tPhysicsOptions.tLinesPhysics,tLinesPhysics)
        return tLinesPhysics
    end
    if tShape.tVertexEdited then
        
        local vertex = tShape.vertex
        local index  = tShape.index_read_only
        for i=1, #index, 3 do
            local tLines  = {}
            local tPhysic = {type = 'triangle'}
            local index_buffer_1 = index[i  ] -- one based
            local index_buffer_2 = index[i+1] -- one based
            local index_buffer_3 = index[i+2] -- one based
            local px_1,   py_1   = vertex[index_buffer_1].x, vertex[index_buffer_1].y
            local px_2,   py_2   = vertex[index_buffer_2].x, vertex[index_buffer_2].y
            local px_3,   py_3   = vertex[index_buffer_3].x, vertex[index_buffer_3].y
            table.insert(tLines,px_1)
            table.insert(tLines,py_1)
            table.insert(tLines,px_2)
            table.insert(tLines,py_2)
            table.insert(tLines,px_3)
            table.insert(tLines,py_3)
            table.insert(tLines,px_1)
            table.insert(tLines,py_1)

            tPhysic.a = {x = px_1, y = py_1}
            tPhysic.b = {x = px_2, y = py_2}
            tPhysic.c = {x = px_3, y = py_3}
            tPhysic.x = 0
            tPhysic.y = 0
            newPhysicsLine(tLines,tPhysic)
        end
    else
        local tInfoPhysics  = tShape:getPhysicsColliders()
        for i=1, #tInfoPhysics do
            if tInfoPhysics[i].type == 'cube' then
                local tPhysic = tInfoPhysics[i]
                local x       = tInfoPhysics[i].x
                local y       = tInfoPhysics[i].y
                local half_x  = tInfoPhysics[i].width  * 0.5
                local half_y  = tInfoPhysics[i].height * 0.5

                local tLines = {- half_x, - half_y,
                                - half_x,   half_y,
                                  half_x,   half_y,
                                  half_x, - half_y,
                                - half_x, - half_y}
                local tLinesPhysics = newPhysicsLine(tLines,tPhysic)
                tLinesPhysics:setPos(x,y)
            elseif tInfoPhysics[i].type == 'sphere' then
                local tPhysic = tInfoPhysics[i]
                local x       = tInfoPhysics[i].x
                local y       = tInfoPhysics[i].y
                local ray     = tInfoPhysics[i].ray
                local tLines  = {}
                for j=0, 360 do
                    local radian = math.rad(j)
                    table.insert(tLines,math.sin(radian) * ray)
                    table.insert(tLines,math.cos(radian) * ray)
                end
                local tLinesPhysics = newPhysicsLine(tLines,tPhysic)
                tLinesPhysics:setPos(x,y)
            elseif tInfoPhysics[i].type == 'triangle' then
                local tLines  = {}
                local tPhysic = tInfoPhysics[i]
                table.insert(tLines,tInfoPhysics[i].a.x)
                table.insert(tLines,tInfoPhysics[i].a.y)
                table.insert(tLines,tInfoPhysics[i].b.x)
                table.insert(tLines,tInfoPhysics[i].b.y)
                table.insert(tLines,tInfoPhysics[i].c.x)
                table.insert(tLines,tInfoPhysics[i].c.y)
                table.insert(tLines,tInfoPhysics[i].a.x)
                table.insert(tLines,tInfoPhysics[i].a.y)
                tPhysic.x = 0
                tPhysic.y = 0
                newPhysicsLine(tLines,tPhysic)
            elseif tInfoPhysics[i].type == 'convex_polyhedron_8' or tInfoPhysics[i].type == 'complex' then
                local tLines = {}
                local tPhysic = tInfoPhysics[i]
                
                table.insert(tLines,tInfoPhysics[i].a.x)
                table.insert(tLines,tInfoPhysics[i].a.y)
                table.insert(tLines,tInfoPhysics[i].b.x)
                table.insert(tLines,tInfoPhysics[i].b.y)
                table.insert(tLines,tInfoPhysics[i].c.x)
                table.insert(tLines,tInfoPhysics[i].c.y)
                table.insert(tLines,tInfoPhysics[i].d.x)
                table.insert(tLines,tInfoPhysics[i].d.y)
                table.insert(tLines,tInfoPhysics[i].a.x)
                table.insert(tLines,tInfoPhysics[i].a.y)
                table.insert(tLines,tInfoPhysics[i].e.x)
                table.insert(tLines,tInfoPhysics[i].e.y)
                table.insert(tLines,tInfoPhysics[i].f.x)
                table.insert(tLines,tInfoPhysics[i].f.y)
                table.insert(tLines,tInfoPhysics[i].b.x)
                table.insert(tLines,tInfoPhysics[i].b.y)
                table.insert(tLines,tInfoPhysics[i].f.x)
                table.insert(tLines,tInfoPhysics[i].f.y)
                table.insert(tLines,tInfoPhysics[i].g.x)
                table.insert(tLines,tInfoPhysics[i].g.y)
                table.insert(tLines,tInfoPhysics[i].h.x)
                table.insert(tLines,tInfoPhysics[i].h.y)
                table.insert(tLines,tInfoPhysics[i].d.x)
                table.insert(tLines,tInfoPhysics[i].d.y)
                table.insert(tLines,tInfoPhysics[i].c.x)
                table.insert(tLines,tInfoPhysics[i].c.y)
                table.insert(tLines,tInfoPhysics[i].g.x)
                table.insert(tLines,tInfoPhysics[i].g.y)
                table.insert(tLines,tInfoPhysics[i].h.x)
                table.insert(tLines,tInfoPhysics[i].h.y)
                table.insert(tLines,tInfoPhysics[i].e.x)
                table.insert(tLines,tInfoPhysics[i].e.y)
                tPhysic.x = 0
                tPhysic.y = 0
                newPhysicsLine(tLines,tPhysic)
            end
        end
    end
end

function showEditPhysics()
    bShowEditPhysics = false
    if #tFrameList > 0 then
        tUtil.showMessageWarn(tLang.L("use_physic_editor_instead"))
        local width = 250
        local x_pos, y_pos = 0, 0
        local max_width = 250
        local tSizeBtn   = {x=width - 20,y=0} -- size button
        setAllFrameAsNotVisible()
        bShowAnimationEdit = false
        bShowFrameEdit     = false
        tLineSprite.visible      = false
        bShowFrameList           = false
        tUtil.setInitialWindowPositionLeft(tWindowsTitle.title_edit_physics,x_pos,y_pos,width,max_width)
        shouldICollapse(tWindowsTitle.title_edit_physics)
        local is_opened, closed_clicked = tImGui.Begin(tLang.L(tWindowsTitle.title_edit_physics), true, 0)
        local tFrame = tFrameList[1]
        tFrame.tShape.visible = true
        tFrame.tShape:setScale(tPhysicsOptions.tScalePhysics.sx,tPhysicsOptions.tScalePhysics.sy)
        bEnableMoveWorld = true

        -- TODO physics is not been loaded from file (fix me)
        for i=1, #tPhysicsOptions.tLinesPhysics do
            tPhysicsOptions.tLinesPhysics[i].visible = true
            tPhysicsOptions.tLinesPhysics[i]:setScale(tPhysicsOptions.tScalePhysics.sx,tPhysicsOptions.tScalePhysics.sy)
            tPhysicsOptions.tLinesPhysics[i].z = tFrame.tShape.z - 1
        end

        if is_opened then
            
            tImGui.Text(tLang.L("primitive_type"))
            local indexPrimitive = tImGui.RadioButton(tLang.L("rectangle"), tPhysicsOptions.iIndexPrimitiveType, 1)
            indexPrimitive       = tImGui.RadioButton(tLang.L("circle"), indexPrimitive, 2)
            indexPrimitive       = tImGui.RadioButton(tLang.L("triangle"), indexPrimitive, 3)
            local tSizeBtn       = {x=width - 20,y=0} -- size button
            
            local color             = {r=1,g=1,b=0.4,a=1}
            local thickness         =  5.0
            local winPos            = tImGui.GetCursorScreenPos()
            if indexPrimitive == 1 then
                local p_min             = {x = winPos.x + 75,  y = winPos.y + 15}
                local p_max             = {x = winPos.x + 125, y = winPos.y + 65}
                local rounding          =  2.0
                local rounding_corners  =  tImGui.Flags('ImDrawFlags_RoundCornersAll')
                tImGui.AddRect(p_min, p_max, color, rounding, rounding_corners, thickness)
            elseif indexPrimitive == 2 then
                local center        = {x=winPos.x + 100,y=winPos.y + 25 + 7.5}
                local radius        = 25
                tImGui.AddCircle(center, radius, color, 18, thickness)
            elseif indexPrimitive == 3 then
                local p1     = {x=0 +  winPos.x + 75,y=50 + winPos.y + 15}
                local p2     = {x=25 + winPos.x + 75,y=0  + winPos.y + 15}
                local p3     = {x=50 + winPos.x + 75,y=50 + winPos.y + 15}
                tImGui.AddTriangle(p1, p2, p3, color, thickness + 5)
            end

            tPhysicsOptions.iIndexPrimitiveType = indexPrimitive

            local step       =  1
            local step_fast  =  10
            
            winPos.y = winPos.y + 100
            tImGui.SetCursorScreenPos(winPos)
            
            if tImGui.Button(tLang.L("add_physic_btn"), tSizeBtn) then
                local tFakeShape = {tVertexEdited = false}
                tFakeShape.setScale = function(self,x,y) end

                local tInfoPhysics      = {}
                local tInfoPhysicsInner = {}
                table.insert(tInfoPhysics,tInfoPhysicsInner)
                tFakeShape.tInfoPhysics = tInfoPhysics
                tFakeShape.getPhysicsColliders = function (self)
                    return self.tInfoPhysics
                end
                tInfoPhysicsInner.x      = 0
                tInfoPhysicsInner.y      = 0
                tInfoPhysicsInner.z      = 0
                local width, height      = tFrame.tShape:getSize()
                if indexPrimitive == 1 then --cube
                    tInfoPhysicsInner.type = 'cube'
                    tInfoPhysicsInner.width  = width
                    tInfoPhysicsInner.height = height
                elseif indexPrimitive == 2 then --sphere
                    tInfoPhysicsInner.type = 'sphere'
                    tInfoPhysicsInner.ray  = width * 0.5
                elseif indexPrimitive == 3 then --triangle
                    tInfoPhysicsInner.type = 'triangle'
                    tInfoPhysicsInner.a = {x = width * -0.25, y = height * -0.25}
                    tInfoPhysicsInner.b = {x = 0, y = height * 0.25}
                    tInfoPhysicsInner.c = {x = width * 0.25, y = height * -0.25}
                elseif indexPrimitive == 4 then --complex
                    tInfoPhysicsInner.type = 'convex_polyhedron_8'
                    tInfoPhysicsInner.a={x=-50,y=-50}
                    tInfoPhysicsInner.b={x=0,y=0}
                    tInfoPhysicsInner.c={x=40,y=-40}
                    tInfoPhysicsInner.d={x=50,y=50}
                    tInfoPhysicsInner.e={x=0,y=0}
                    tInfoPhysicsInner.f={x=-50,y=50}
                    tInfoPhysicsInner.g={x=-250,y=250}
                end
                addPhysics(tFakeShape)
            end

            tImGui.Separator()
            
            local step       =  1.0
            local step_fast  =  10.0
            local format     = "%.3f"
            local flags      =  0
            tUtil.pushResponsiveItemWidth(150)
            if tImGui.TreeNode('##physics_tree', tLang.L("physics")) then
                for i=1, #tPhysicsOptions.tLinesPhysics do
                    local tLinesPhysics = tPhysicsOptions.tLinesPhysics[i]
                    local tPhysic       = tLinesPhysics.tPhysic
                    local id_node       = '##physics_' .. tostring(i) .. '_' .. tPhysic.type
                    local flag_node     = 0
                    local name          = tPhysic.type
                    if name == 'cube' then
                        name = 'rectangle'
                    elseif name == 'sphere' then
                        name = 'circle'
                    end
                    tLinesPhysics:setColor(0,0,1)
                    if tImGui.TreeNodeEx(name,flag_node,id_node) then
                        if tPhysic.type == 'cube' then
                            local label    = tLang.L("axis_x") .. string.format('##cube_%d_x', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("axis_y") .. string.format('##cube_%d_y', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("width") .. string.format('##cube_%d_width', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.width, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.width = fValue
                                    updatePhysics(tLinesPhysics,tPhysic)
                                end
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("height") .. string.format('##cube_%d_height', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.height, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.height = fValue
                                    updatePhysics(tLinesPhysics,tPhysic)
                                end
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                        elseif tPhysic.type == 'sphere' then
                            local label    = tLang.L("axis_x") .. string.format('##sphere_%d_x', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("axis_y") .. string.format('##sphere_%d_y', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("ray") .. string.format('##sphere_%d_ray', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.ray, step, step_fast, format, flags)
                            if result then
                                if fValue > 0 then
                                    tPhysic.ray = fValue
                                    updatePhysics(tLinesPhysics,tPhysic)
                                end
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                        elseif tPhysic.type == 'triangle' then
                            local label    = tLang.L("axis_x") .. string.format('##triangle_%d_x', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = tLang.L("axis_y") .. string.format('##triangle_%d_y', i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dX##triangle_%d_x',1,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.a.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.a.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dY##triangle_%d_y',1,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.a.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.a.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dX##triangle_%d_x',2,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.b.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.b.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dY##triangle_%d_y',2,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.b.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.b.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dX##triangle_%d_x',3,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.c.x, step, step_fast, format, flags)
                            if result then
                                tPhysic.c.x = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end

                            local label    = string.format('#%dY##triangle_%d_y',3,i)
                            local result, fValue = tImGui.InputFloat(label, tPhysic.c.y, step, step_fast, format, flags)
                            if result then
                                tPhysic.c.y = fValue
                                updatePhysics(tLinesPhysics,tPhysic)
                            end
                            if tImGui.IsItemHovered(0) then
                                tLinesPhysics:setColor(1,0,1)
                            end
                        elseif tPhysic.type == 'convex_polyhedron_8' or tPhysic.type == 'complex' then
                            tImGui.Text(tLang.L("not_implemented"))
                        end
                        if tImGui.Button(tLang.L("delete_physic"), {x=0,y=0}) then
                            local tLinesPhysics = tPhysicsOptions.tLinesPhysics[i]
                            tLinesPhysics:destroy()
                            table.remove(tPhysicsOptions.tLinesPhysics,i)
                            tImGui.TreePop()
                            break
                        end
                        tImGui.TreePop()
                    end
                end
                tImGui.TreePop()
            end
            tImGui.PopItemWidth()
        end
        if closed_clicked then
            closePhysicsWindow()
        end
        tImGui.End()
    else
        tUtil.showMessageWarn(tLang.L("no_frame_to_edit_physics"))
        closePhysicsWindow()
    end
end

function closePhysicsWindow()
    bShowEditPhysics   = false
    if #tFrameList > 0 then
        local tFrame = tFrameList[1]
        resetFrameAndSubsetsScale(tFrame)
        tFrame.tShape.visible = false
    end
    for i=1, #tPhysicsOptions.tLinesPhysics do
        tPhysicsOptions.tLinesPhysics[i].visible = false
    end
    tPivotShape.visible = false
    tex_alpha_pattern.visible = false
    camera2d:setPos(0,0)
    bEnableMoveWorld = false
    setAllFrameAsNotVisible()
end

function closeAnimationWindow()
    bShowAnimationEdit = false
    tPivotShape.visible = false
    tAnimationOptions:reset()
end

function closeFrameEdit()
    setAllFrameAsNotVisible()
    bShowFrameEdit           = false
    tLineSprite.visible      = false
    tex_alpha_pattern.visible = false
    bEnableMoveWorld         = false
    tPivotShape.visible      = false
    tUVShape.visible         = false
    tUvLine.visible          = false
end

function isAnimationValid(tAnim)
    if tAnim.iFrameStart <= 0 then
        return false
    end
    if tAnim.iFrameStart > #tFrameList then
        return false
    end
    if tAnim.iFrameStop <= 0 then
        return false
    end
    if tAnim.iFrameStop > #tFrameList then
        return false
    end
    return true
end

function collapseAllBut(title)
    bCollapseAllBut = title
    tTimerCollapse = timer:new(function(self) 
        self:destroy()
        bCollapseAllBut = nil
    end,
    0.3)
end

function unCollapseAll()
    bUnCollapse = true
    tTimerUnCollapse = timer:new(function(self) 
        self:destroy()
        bUnCollapse = nil
    end,
    0.3)
end

function unCollapse(title)
    bUnCollapseMe = title
    tTimerUnCollapseMe = timer:new(function(self) 
        self:destroy()
        bUnCollapseMe = nil
    end,
    0.3)
end

function shouldICollapse(title)
    if type(bCollapseAllBut) == 'table' then
        local found = false
        for i=1, #bCollapseAllBut do
            local sTilte = bCollapseAllBut[i]
            if sTilte == title then
                found = true
            end
        end
        if found == false then
            tImGui.SetNextWindowCollapsed(true)
        elseif bUnCollapse then
            tImGui.SetNextWindowCollapsed(false)
        elseif bUnCollapseMe and found  then
            tImGui.SetNextWindowCollapsed(false)
        end
    elseif bCollapseAllBut and bCollapseAllBut ~= title then
        tImGui.SetNextWindowCollapsed(true)
    elseif bUnCollapse then
        tImGui.SetNextWindowCollapsed(false)
    elseif bUnCollapseMe == title  then
        tImGui.SetNextWindowCollapsed(false)
    end
end

function getUniqueNickName()
    iNumNickName            = iNumNickName + 1
    local nickName          = string.format('Unique_frame_%d',iNumNickName)
    return nickName
end

function newPrimitiveShape(tTexture,tVertexEdited,width,height)
    local tShape            = shape:new('2dw')
    local tUv               = {}
    local tNormal           = nil
    local tIndex            = {}
    local tVertex           = {}
    local tVertexBkp        = {}
    local nickName          = getUniqueNickName()
    local old_width         = width
    local old_height        = height
    if tVertexEdited == nil then
        
        for i=1, #tFrameAddOptions.tShapeEdit.vertex do
            local vertex  = tFrameAddOptions.tShapeEdit.vertex[i]
            table.insert(tVertex,vertex.x)
            table.insert(tVertex,vertex.y)
            table.insert(tUv, vertex.x / tTexture.width)  -- find u
            table.insert(tUv, vertex.y / tTexture.height) -- find v
        end

        --invert y position since comes from screend 2d
        for i=2, #tVertex, 2 do
            local y  = -tVertex[i]
            tVertex[i] = y
        end
        --find range
        local fMinX  =  9999999999999
        local fMinY  =  9999999999999
        local fMaxX  = -9999999999999
        local fMaxY  = -9999999999999
        for i=1, #tVertex, 2 do
            local x  = tVertex[i]
            local y  = tVertex[i+1]
            fMinX = math.min(fMinX,x)
            fMinY = math.min(fMinY,y)
            fMaxX = math.max(fMaxX,x)
            fMaxY = math.max(fMaxY,y)
        end
        local xRange = fMaxX - fMinX
        local yRange = fMaxY - fMinY
        local half_size_x, half_size_y = xRange / 2 , yRange / 2

        --put in the center
        for i=1, #tVertex, 2 do
            local x      = tVertex[i]
            local y      = tVertex[i+1]
            tVertex[i  ] = x - fMinX - half_size_x --put x in the center
            tVertex[i+1] = y - fMinY - half_size_y --put y in the center
        end

        --invert index since we inverted y
        for i=1, #tFrameAddOptions.tShapeEdit.index, 3 do
            table.insert(tIndex,tFrameAddOptions.tShapeEdit.index[i + 2])
            table.insert(tIndex,tFrameAddOptions.tShapeEdit.index[i + 1])
            table.insert(tIndex,tFrameAddOptions.tShapeEdit.index[i    ])
        end

        width      = xRange
        height     = yRange
        old_width  = xRange
        old_height = yRange
        tVertexBkp = tVertex
    else
        old_width     = tVertexEdited.old_width
        old_height    = tVertexEdited.old_height
        tIndex        = tVertexEdited.index
        local sx      = width  / tVertexEdited.old_width
        local sy      = height / tVertexEdited.old_height
        local vertex  = tVertexEdited.vertex
        for i=1, #vertex, 2 do
            local x      = vertex[i]   * sx
            local y      = vertex[i+1] * sy
            tVertex[i]   = x
            tVertex[i+1] = y
        end
        tVertexBkp = vertex
    end
    tShape:createDynamicIndexed(tVertex,tIndex,tUv,nickName)
    tShape:setTexture(tTexture.file_name)
    tShape.tVertexEdited     = { vertex = tVertexBkp, index = tIndex, old_width = old_width, old_height = old_height}
    tShape.visible           = true
    tShape.bFirstRender      = true
    tShape.bInvertUFirst     = tFrameAddOptions.bInvertUFrameOptions
    tShape.bInvertVFirst     = tFrameAddOptions.bInvertVFrameOptions

    tShape:onRender(onRenderShape) -- first render
    return tShape, width, height
end

function newRectShape(tTexture,width,height,iNumElements,tMin,tMax)
    local tShape            = shape:new('2dw')
    local dynamic_buffer    = true
    local nickName          = getUniqueNickName()
    tShape:create('rectangle',width,height,iNumElements,dynamic_buffer,nickName)
    tShape.bNamedPrimitive = true
    tShape:setTexture(tTexture.file_name)
    tShape.visible          = true
    tShape.bFirstRender     = true
    tShape.tUvSpriteSheet   = { xMin            = tMin.x,
                                yMin            = tMin.y,
                                xMax            = tMax.x,
                                yMax            = tMax.y,
                                textureWidth    = tTexture.width,
                                textureHeight   = tTexture.height}

    tShape.bInvertUFirst   = tFrameAddOptions.bInvertUFrameOptions
    tShape.bInvertVFirst   = tFrameAddOptions.bInvertVFrameOptions
    tShape:onRender(onRenderShape) -- first render
    return tShape
end

function newShape(type,tTexture,width,height,iNumElements)
    local tShape            = shape:new('2dw')
    local dynamic_buffer    = true
    tShape.bFirstRender     = true
    tShape.visible          = true
    local nickName          = getUniqueNickName()
    tShape:create(type,width,height,iNumElements,dynamic_buffer,nickName)
    tShape.bNamedPrimitive = true
    tShape:setTexture(tTexture.file_name)
    tShape.bInvertUFirst   = tFrameAddOptions.bInvertUFrameOptions
    tShape.bInvertVFirst   = tFrameAddOptions.bInvertVFrameOptions
    tShape:onRender(onRenderShape) -- first render
    return tShape
end

function newFrameFromFrameAddOptions(tTexture)
    local tFrame            = {}
    if tFrameAddOptions.iIndexPrimitiveType  == 1 then
        tFrame.type = 'rectangle'
    elseif tFrameAddOptions.iIndexPrimitiveType  == 2 then
        tFrame.type = 'circle'
    else
        tFrame.type = 'triangle'
    end
    tFrame.iNumElements = tFrameAddOptions.iNumElements
    tFrame.tTexture     = tTexture
    tFrame.width        = tTexture.width
    tFrame.height       = tTexture.height
    tFrame.tSubsetList  = {}
    tFrame.tMaterialTextureSlots = {}
    tFrame.tPivot       = {x = 0, y = 0}
    tFrame.tShape       = newShape(tFrame.type,tTexture,tTexture.width,tTexture.height,tFrame.iNumElements)
    return tFrame
end

function newRectFrameFromFrameAddOptions(tTexture,tMin,tMax)
    local tFrame        = {}
    tFrame.type         = 'rectangle'
    tFrame.iNumElements = tFrameAddOptions.iNumElements
    tFrame.tTexture     = tTexture
    if tFrameAddOptions.iRatioSelection == 3 then --exact size
        tFrame.width        = tFrameAddOptions.iSizeFrameWidth
        tFrame.height       = tFrameAddOptions.iSizeFrameHeight
    else
        local width         = tFrameAddOptions.iSizeFrameWidth
        local height        = tFrameAddOptions.iSizeFrameHeight
        local xRange        = tMax.x - tMin.x
        local yRange        = tMax.y - tMin.y
        if width == xRange and height == yRange then
            tFrame.width        = tFrameAddOptions.iSizeFrameWidth
            tFrame.height       = tFrameAddOptions.iSizeFrameHeight
        elseif width > height then
            local new_width     = width
            local sy            = new_width / xRange  * yRange
            tFrame.width        = new_width
            tFrame.height       = sy
        else
            local new_height    = height
            local sx            = new_height / yRange  * xRange
            tFrame.height       = new_height
            tFrame.width        = sx
        end
    end
    tFrame.tSubsetList           = {}
    tFrame.tMaterialTextureSlots = {}
    tFrame.tPivot                = {x = 0, y = 0}
    tFrame.tShape                = newRectShape(tTexture,tFrame.width,tFrame.height,tFrame.iNumElements,tMin,tMax)
    return tFrame
end

function newPrimitiveFrameFromFrameAddOptions(tTexture,width,height)
    local tFrame                              = {}
    local tVertexEdited                       = nil --from editor
    local old_width, old_height               = width,height
    tFrame.type                               = 'triangle'
    tFrame.iNumElements                       = tFrameAddOptions.iNumElements
    tFrame.tTexture                           = tTexture
    tFrame.tSubsetList                        = {}
    tFrame.tMaterialTextureSlots              = {}
    tFrame.tPivot                             = {x = 0, y = 0}
    tFrame.tShape,tFrame.width,tFrame.height  = newPrimitiveShape(tTexture,tVertexEdited,width,height)
    return tFrame
end

local function normalizeSpriterPath(fileName)
    return (fileName or ''):gsub('\\','/')
end

local function copySpriterIndex(tIndex)
    local tOut = {}
    for i=1, #tIndex do
        tOut[i] = tIndex[i]
    end
    return tOut
end

local function makeSpriterVertexTable(tVertex)
    local tOut = {}
    for i=1, #tVertex, 2 do
        table.insert(tOut, {x = tVertex[i], y = tVertex[i + 1]})
    end
    return tOut
end

local function makeSpriterUvTable(tUv)
    local tOut = {}
    for i=1, #tUv, 2 do
        table.insert(tOut, {u = tUv[i], v = tUv[i + 1]})
    end
    return tOut
end

local function newSpriterShape(tPart, tTexture)
    local tShape   = shape:new('2dw')
    local nickName = getUniqueNickName()
    tShape:createDynamicIndexed(tPart.vertices, tPart.index, tPart.uv, nickName)
    tShape:setTexture(tTexture.file_name)
    tShape.vertex            = makeSpriterVertexTable(tPart.vertices)
    tShape.uv                = makeSpriterUvTable(tPart.uv)
    tShape.uv_bkp            = makeSpriterUvTable(tPart.uv)
    tShape.index_read_only   = copySpriterIndex(tPart.index)
    tShape.index_buffer_edit = copySpriterIndex(tPart.index)
    tShape.normal            = nil
    tShape.visible           = true
    tShape.bFirstRender      = true
    tShape:onRender(onRenderShape)
    return tShape
end

local function newSpriterFramePart(tPart, tTexture, width, height)
    return {
        type         = 'triangle',
        iNumElements = 2,
        tTexture     = tTexture,
        width        = width,
        height       = height,
        tSubsetList  = {},
        tMaterialTextureSlots = {},
        tPivot       = {x = 0, y = 0},
        bCompositeFrame = true,
        tShape       = newSpriterShape(tPart, tTexture),
    }
end

local function collectSpriterTexturePaths(tImport)
    local tSeen = {}
    local tPaths = {}
    for _, tFrame in ipairs(tImport.frames) do
        for _, tPart in ipairs(tFrame.parts) do
            local path = normalizeSpriterPath(tPart.texturePath)
            if not tSeen[path] then
                tSeen[path] = true
                table.insert(tPaths, path)
            end
        end
    end
    return tPaths
end

local function makeTextureByPath(tTextures)
    local tByPath = {}
    for _, tTexture in ipairs(tTextures) do
        tByPath[normalizeSpriterPath(tTexture.file_name)] = tTexture
    end
    return tByPath
end

local function getDirectoryName(fileName)
    local normalized = normalizeSpriterPath(fileName)
    return normalized:match('^(.*)/[^/]*$')
end

local function isAbsolutePath(fileName)
    local normalized = normalizeSpriterPath(fileName)
    return normalized:match('^/') ~= nil or normalized:match('^%a:/') ~= nil
end

local function findOptionIndex(tList, value, defaultIndex)
    for i=1, #tList do
        if tList[i] == value then
            return i
        end
    end
    return defaultIndex
end

local function getImportedSpriteAnimType(typeAnimation)
    if type(typeAnimation) == 'number' and typeAnimation >= 0 and typeAnimation <= 6 then
        return typeAnimation + 1
    end

    local tEngineAnimTypes = {
        mbm.PAUSED,
        mbm.GROWING,
        mbm.GROWING_LOOP,
        mbm.DECREASING,
        mbm.DECREASING_LOOP,
        mbm.RECURSIVE,
        mbm.RECURSIVE_LOOP,
    }
    for i=1, #tEngineAnimTypes do
        if typeAnimation == tEngineAnimTypes[i] then
            return i
        end
    end
    return 3
end

local function getOrLoadBinarySpriteTexture(textureName, spriteDir, tTextureByName)
    local normalized = normalizeSpriterPath(textureName or '')
    if normalized:len() == 0 then
        return nil
    end

    local baseName = tUtil.getBaseFileName(normalized)
    local cacheKey = normalizeSpriterPath(baseName)
    if tTextureByName[cacheKey] then
        return tTextureByName[cacheKey]
    end

    local tCandidates = {}
    if spriteDir and not isAbsolutePath(normalized) then
        table.insert(tCandidates, spriteDir .. '/' .. normalized)
    end
    table.insert(tCandidates, normalized)

    for i=1, #tCandidates do
        local candidate = tCandidates[i]
        local texInfo = mbm.loadTexture(candidate)
        if texInfo and texInfo:isValid() then
            local tTexture = {
                file_name      = candidate,
                width          = texInfo:getWidth(),
                height         = texInfo:getHeight(),
                alpha          = texInfo:hasAlpha(),
                id             = texInfo,
                base_file_name = tUtil.getBaseFileName(candidate),
            }
            table.insert(tTexturesToEditor, tTexture)
            tTextureByName[cacheKey] = tTexture
            tTextureByName[normalizeSpriterPath(candidate)] = tTexture
            return tTexture
        end
    end

    return nil
end

local function copyIndexList(tIndex)
    local tOut = {}
    if type(tIndex) == 'table' then
        for i=1, #tIndex do
            tOut[i] = tIndex[i]
        end
    end
    return tOut
end

local function makeSequentialIndex(totalVertex)
    local tIndex = {}
    for i=1, totalVertex do
        tIndex[i] = i
    end
    return tIndex
end

local function makeBinarySpriteShape(tMesh, indexFrame, indexSubset, tTexture)
    local totalVertex = tMesh:getTotalVertex(indexFrame, indexSubset)
    if not totalVertex or totalVertex < 3 then
        return nil
    end

    local tVertexInfo = tMesh:getVertex(indexFrame, indexSubset, 1, totalVertex)
    if totalVertex == 1 then
        tVertexInfo = { tVertexInfo }
    end
    if type(tVertexInfo) ~= 'table' or #tVertexInfo == 0 then
        return nil
    end

    local tVertexRaw = {}
    local tUvRaw = {}
    local tVertex = {}
    local tNormal = {}
    local tUv = {}
    local minX, maxX, minY, maxY
    local hasNormal = false
    for i=1, #tVertexInfo do
        local v = tVertexInfo[i]
        local x = v.x or 0
        local y = v.y or 0
        local z = v.z or 0
        local u = v.u or 0
        local vv = v.v or 0
        table.insert(tVertexRaw, x)
        table.insert(tVertexRaw, y)
        table.insert(tUvRaw, u)
        table.insert(tUvRaw, vv)
        table.insert(tVertex, {x = x, y = y, z = z})
        tNormal[i] = {x = v.nx or 0, y = v.ny or 0, z = v.nz or 0}
        if math.abs(tNormal[i].x) > 0.000001 or math.abs(tNormal[i].y) > 0.000001 or math.abs(tNormal[i].z) > 0.000001 then
            hasNormal = true
        end
        table.insert(tUv, {u = u, v = vv})
        minX = minX and math.min(minX, x) or x
        maxX = maxX and math.max(maxX, x) or x
        minY = minY and math.min(minY, y) or y
        maxY = maxY and math.max(maxY, y) or y
    end

    local tIndex = tMesh:getIndex(indexFrame, indexSubset)
    if type(tIndex) ~= 'table' or #tIndex == 0 then
        tIndex = makeSequentialIndex(totalVertex)
    end

    local tShape = shape:new('2dw')
    local nickName = getUniqueNickName()
    -- Preserve the file's rasterization settings; dynamic shapes otherwise default to CW.
    tShape.drawMode = {modeDraw=tMesh:getModeDraw(), modeCullFace=tMesh:getModeCullFace(), modeFrontFace=tMesh:getModeFrontFace()}
    tShape:createDynamicIndexed(tVertexRaw, tIndex, tUvRaw, nickName,
        tShape.drawMode.modeDraw, tShape.drawMode.modeCullFace, tShape.drawMode.modeFrontFace)
    tShape:setTexture(tTexture.file_name)
    tShape.vertex            = tVertex
    tShape.uv                = tUv
    tShape.uv_bkp            = makeSpriterUvTable(tUvRaw)
    tShape.index_read_only   = copyIndexList(tIndex)
    tShape.index_buffer_edit = copyIndexList(tIndex)
    tShape.normal            = hasNormal and tNormal or nil
    tShape.visible           = true
    tShape.bFirstRender      = true
    tShape:onRender(onRenderShape)

    return tShape, {
        minX = minX or 0,
        maxX = maxX or 0,
        minY = minY or 0,
        maxY = maxY or 0,
    }
end

local function newBinarySpriteFramePart(tMesh, indexFrame, indexSubset, tTexture)
    local tShape, tBounds = makeBinarySpriteShape(tMesh, indexFrame, indexSubset, tTexture)
    if not tShape then
        return nil
    end

    local width = math.max(1, (tBounds.maxX or 0) - (tBounds.minX or 0))
    local height = math.max(1, (tBounds.maxY or 0) - (tBounds.minY or 0))
    return {
        type         = 'triangle',
        iNumElements = 2,
        tTexture     = tTexture,
        width        = width,
        height       = height,
        tSubsetList  = {},
        tMaterialTextureSlots = getMaterialTextureSlotsFromMesh(tMesh, indexFrame, indexSubset),
        tPivot       = {x = 0, y = 0},
        bCompositeFrame = true,
        tShape       = tShape,
    }, tBounds
end

local function applyBinarySpriteDrawOptions(tMesh, tInfo)
    local modeDraw = (tInfo and tInfo.modeDraw) or tMesh:getModeDraw()
    local modeCullFace = (tInfo and tInfo.modeCullFace) or tMesh:getModeCullFace()
    local modeFrontFace = (tInfo and tInfo.modeFrontFace) or tMesh:getModeFrontFace()
    local stride = 2
    if tMesh:getTotalFrame() > 0 then
        stride = tMesh:getStride(1)
    end
    tSaveBinaryOptions.indexModeDraw = findOptionIndex(tSaveBinaryOptions.tModeDrawList, modeDraw, tSaveBinaryOptions.indexModeDraw)
    tSaveBinaryOptions.indexCullFace = findOptionIndex(tSaveBinaryOptions.tCullFaceList, modeCullFace, tSaveBinaryOptions.indexCullFace)
    tSaveBinaryOptions.indexFrontFace = findOptionIndex(tSaveBinaryOptions.tFrontFaceList, modeFrontFace, tSaveBinaryOptions.indexFrontFace)
    if stride == 3 then
        tSaveBinaryOptions.stride = 3
        tSaveBinaryOptions.indexStride = 2
    else
        tSaveBinaryOptions.stride = 2
        tSaveBinaryOptions.indexStride = 1
    end
end

function onImportBinarySprite()
    local file_name = mbm.openFile(sLastSpriteOpenned, '*.spt')
    if not file_name then
        return
    end

    local tMesh = meshDebug:new()
    if not tMesh:load(file_name) then
        tUtil.showMessageWarn(string.format(tLang.L("binary_sprite_import_failed_fmt"), file_name))
        return
    end

    local tInfo = meshDebug:getInfo(file_name)
    if tInfo and tInfo.type ~= 'sprite' then
        tUtil.showMessageWarn(string.format(tLang.L("binary_sprite_import_failed_fmt"), 'Expected sprite, got ' .. tostring(tInfo.type)))
        return
    end

    local totalFrames = tMesh:getTotalFrame()
    if not totalFrames or totalFrames == 0 then
        tUtil.showMessageWarn(string.format(tLang.L("binary_sprite_import_failed_fmt"), tLang.L("no_frame_to_save_sprite")))
        return
    end

    onNewSprite()
    local spriteDir = getDirectoryName(file_name)
    if spriteDir then
        mbm.addPath(spriteDir)
    end
    local tTextureByName = {}
    local skippedSubsets = 0
    local tFrameIndexRemap = {}

    for indexFrame=1, totalFrames do
        local totalSubsets = tMesh:getTotalSubset(indexFrame)
        local tFrame = nil
        local frameBounds = nil
        for indexSubset=1, totalSubsets do
            local textureName = tMesh:getTexture(indexFrame, indexSubset)
            local tTexture = getOrLoadBinarySpriteTexture(textureName, spriteDir, tTextureByName)
            if tTexture then
                local tFramePart, tBounds = newBinarySpriteFramePart(tMesh, indexFrame, indexSubset, tTexture)
                if tFramePart then
                    if tFrame == nil then
                        tFrame = tFramePart
                    else
                        table.insert(tFrame.tSubsetList, tFramePart)
                    end
                    if tBounds then
                        if frameBounds == nil then
                            frameBounds = {minX = tBounds.minX, maxX = tBounds.maxX, minY = tBounds.minY, maxY = tBounds.maxY}
                        else
                            frameBounds.minX = math.min(frameBounds.minX, tBounds.minX)
                            frameBounds.maxX = math.max(frameBounds.maxX, tBounds.maxX)
                            frameBounds.minY = math.min(frameBounds.minY, tBounds.minY)
                            frameBounds.maxY = math.max(frameBounds.maxY, tBounds.maxY)
                        end
                    end
                else
                    skippedSubsets = skippedSubsets + 1
                end
            else
                skippedSubsets = skippedSubsets + 1
                print('Could not load texture for binary sprite subset:', tostring(textureName))
            end
        end
        if tFrame then
            if frameBounds then
                tFrame.width = math.max(1, frameBounds.maxX - frameBounds.minX)
                tFrame.height = math.max(1, frameBounds.maxY - frameBounds.minY)
            end
            table.insert(tFrameList, tFrame)
            tFrameIndexRemap[indexFrame] = #tFrameList
        end
    end

    if #tFrameList == 0 then
        tUtil.showMessageWarn(string.format(tLang.L("binary_sprite_import_failed_fmt"), tLang.L("no_frame_to_save_sprite")))
        return
    end

    applyBinarySpriteDrawOptions(tMesh, tInfo)
    syncSaveBinaryStrideFromCurrentFrames()

    local totalAnimations = (tInfo and tInfo.animation) or 0
    for i=1, totalAnimations do
        local name, initialFrame, finalFrame, timeBetweenFrame, typeAnimation = tMesh:getAnim(i)
        if name and initialFrame and finalFrame then
            local iFrameStart = nil
            local iFrameStop = nil
            for indexFrame=initialFrame, finalFrame do
                local remapped = tFrameIndexRemap[indexFrame]
                if remapped then
                    iFrameStart = iFrameStart or remapped
                    iFrameStop = remapped
                end
            end
            if iFrameStart and iFrameStop then
                table.insert(tAnimationList, {
                    sNameAnim   = name,
                    fTimeFrame  = timeBetweenFrame or 0.3,
                    iTypeAnim   = getImportedSpriteAnimType(typeAnimation),
                    iFrameStart = iFrameStart,
                    iFrameStop  = iFrameStop,
                })
            end
        end
    end

    if tAnimationList[1] then
        tAnimationOptions.sNameAnim   = tAnimationList[1].sNameAnim
        tAnimationOptions.fTimeFrame  = tAnimationList[1].fTimeFrame
        tAnimationOptions.iTypeAnim   = tAnimationList[1].iTypeAnim
        tAnimationOptions.iFrameStart = tAnimationList[1].iFrameStart
        tAnimationOptions.iFrameStop  = tAnimationList[1].iFrameStop
        tAnimationOptions:restartAnim()
    end

    sLastSpriteOpenned = file_name
    sLastTextureOpenned = file_name
    sLastEditorFileName = ''
    bTextureViewOpened = true
    bShowFrameList = true
    bShowAnimationEdit = #tAnimationList > 0
    unCollapse(tWindowsTitle.title_image_selector)
    unCollapse(tWindowsTitle.title_frame_list)
    if #tAnimationList > 0 then
        unCollapse(tWindowsTitle.title_animation)
    end

    local message = string.format(tLang.L("binary_sprite_import_ok_fmt"), #tFrameList, #tAnimationList, #tTexturesToEditor)
    if skippedSubsets > 0 then
        message = message .. '\n' .. string.format(tLang.L("spriter_import_skipped_parts_fmt"), skippedSubsets)
    end
    tUtil.showMessage(message, 6)
end

function onImportSpriterScml()
    local file_name = mbm.openFile(sLastEditorFileName, '*.scml')
    if not file_name then
        return
    end

    local tImport = tSpriterScml.import(file_name)
    if not tImport or not tImport.ok then
        local msg = (tImport and tImport.message) or tLang.L("spriter_import_failed")
        tUtil.showMessageWarn(string.format(tLang.L("spriter_import_failed_fmt"), msg))
        return
    end

    local tTexturePaths = collectSpriterTexturePaths(tImport)
    onNewSprite()
    tTexturesToEditor = tUtil.loadInfoImagesToTable(tTexturePaths, tTexturesToEditor)
    local tTextureByPath = makeTextureByPath(tTexturesToEditor)
    local skippedParts = 0
    local tFrameIndexRemap = {}

    for iImportedFrame, tImportedFrame in ipairs(tImport.frames) do
        local tFrame = nil
        for _, tPart in ipairs(tImportedFrame.parts) do
            local tTexture = tTextureByPath[normalizeSpriterPath(tPart.texturePath)]
            if tTexture then
                local tFramePart = newSpriterFramePart(tPart, tTexture, tImport.width, tImport.height)
                if tFrame == nil then
                    tFrame = tFramePart
                else
                    table.insert(tFrame.tSubsetList, tFramePart)
                end
            else
                skippedParts = skippedParts + 1
            end
        end
        if tFrame then
            table.insert(tFrameList, tFrame)
            tFrameIndexRemap[iImportedFrame] = #tFrameList
        end
    end

    for _, tAnim in ipairs(tImport.animations) do
        local iFrameStart = tFrameIndexRemap[tAnim.frameStart]
        local iFrameStop = tFrameIndexRemap[tAnim.frameStop]
        if iFrameStart and iFrameStop and iFrameStart <= iFrameStop then
            table.insert(tAnimationList, {
                sNameAnim   = tAnim.name,
                fTimeFrame  = tAnim.frameTime,
                iTypeAnim   = 3,
                iFrameStart = iFrameStart,
                iFrameStop  = iFrameStop,
            })
        end
    end

    if tAnimationList[1] then
        tAnimationOptions.sNameAnim   = tAnimationList[1].sNameAnim
        tAnimationOptions.fTimeFrame  = tAnimationList[1].fTimeFrame
        tAnimationOptions.iTypeAnim   = tAnimationList[1].iTypeAnim
        tAnimationOptions.iFrameStart = tAnimationList[1].iFrameStart
        tAnimationOptions.iFrameStop  = tAnimationList[1].iFrameStop
        tAnimationOptions:restartAnim()
    end

    sLastEditorFileName = ''
    sLastTextureOpenned = file_name
    bTextureViewOpened = true
    bShowFrameList = true
    bShowAnimationEdit = true
    unCollapse(tWindowsTitle.title_image_selector)
    unCollapse(tWindowsTitle.title_frame_list)
    unCollapse(tWindowsTitle.title_animation)

    local message = string.format(tLang.L("spriter_import_ok_fmt"), #tFrameList, #tAnimationList, #tTexturesToEditor)
    if skippedParts > 0 then
        message = message .. '\n' .. string.format(tLang.L("spriter_import_skipped_parts_fmt"), skippedParts)
    end
    if tImport.warnings and #tImport.warnings > 0 then
        for _, warning in ipairs(tImport.warnings) do
            print('[spriter_scml] ' .. warning)
        end
        message = message .. '\n' .. string.format(tLang.L("spriter_import_warnings_fmt"), #tImport.warnings)
    end
    tUtil.showMessage(message, 6)
end

function onOpenImage()
    tPivotShape.visible = false
    local file_name = mbm.openMultiFile(sLastTextureOpenned,table.unpack(tUtil.supported_images))
    if file_name then
        tTexturesToEditor = tUtil.loadInfoImagesToTable(file_name,tTexturesToEditor)
        bTextureViewOpened = true
        if type(file_name) == 'string' then
            sLastTextureOpenned = file_name
        elseif type(file_name) == 'table' and #file_name > 0 then
            sLastTextureOpenned = file_name[1]
        end
        unCollapse(tWindowsTitle.title_image_selector)
    end
end

function onEditAnimations()
    closePhysicsWindow()
    closeFrameEdit()
    bShowAnimationEdit = true
    bShowFrameEdit     = false
    bEnableMoveWorld   = true
    bShowFrameList     = false
    tex_alpha_pattern.visible = true
    tPivotShape.visible = false
    collapseAllBut(tWindowsTitle.title_animation)
end

function onEditPhysics()
    closeAnimationWindow()
    closeFrameEdit()
    bShowEditPhysics = true
    tex_alpha_pattern.visible = true
    collapseAllBut(tWindowsTitle.title_edit_physics)
end

function onShowAddFrame()
    tFrameAddOptions.bShowAddFrame = true
    tPivotShape.visible = false
    unCollapse(tWindowsTitle.title_add_frame)
end

function onNewSpriteEditor()
    onNewSprite()
    tUtil.showMessage('New Sprite!')
    sLastEditorFileName = ''
end

function onOpenSprite()
    local file_name = mbm.openFile(sLastEditorFileName,'*.sprite')
    if file_name then
        onNewSprite()
        local ok, err = pcall(dofile, file_name)
        if not ok then
        	--print("Error on load file, trying workaround")
            local fp = io.open(file_name, 'rb')
            local content = fp and fp:read('*a') or nil
            if fp then fp:close() end

            if content and type(err) == 'string' and err:match('malformed number') then
                local fixed = content:gsub('0x([0-9a-fA-F]+),([0-9a-fA-F]+)p([%+%-]?%d+)', '0x%1.%2p%3')
                local chunk, load_err = load(fixed, '@' .. file_name)
                if chunk then
                    local ok2, err2 = pcall(chunk)
                    if not ok2 then
                        error(err2)
                    end
                else
                    error(load_err)
                end
            else
                error(err)
            end
        end
        sLastEditorFileName = file_name
        syncSaveBinaryStrideFromCurrentFrames()
        bShowAddFrameOnceWhenSelectedTexture = true
        tUtil.showMessage('Sprite Editor Loaded!')
    end
end

function onSaveSpriteEditor()
    if sLastEditorFileName:len() == 0 then
        local file_name = mbm.saveFile(sLastEditorFileName,'*.sprite')
        if file_name then
            if onSaveEditionSprite(file_name) then
                sLastEditorFileName = file_name
                tUtil.showMessage('Sprite Editor Saved Successfully!!')
            else
                tUtil.showMessageWarn(tLang.L("failed_to_save_editor_sprite"))
            end
        end
    else
        if onSaveEditionSprite(sLastEditorFileName) then
            tUtil.showMessage('Sprite Editor Saved Successfully!!')
        else
            tUtil.showMessageWarn(tLang.L("failed_to_save_editor_sprite"))
        end
    end
end

function onSaveSpriteBinary()
    local file_name = mbm.saveFile(sLastSpriteOpenned,'*.spt')
    if file_name then
        if onSaveSprite(file_name) then
            sLastSpriteOpenned = file_name
            tUtil.showMessage('Sprite Saved Successfully!!')
        end
    end
end

function onTouchDown(key,x,y)
    isClickedMouseLeft = key == 0
    camera2d.mx = x
    camera2d.my = y
    if tPivotShape.visible and tPivotShape:isOver(x,y) then
        tPivotShape.bFollowMouse = true
        bMovingAnyPoint = true
    end
end

function onTouchMove(key,x,y)
    if bEnableMoveWorld and isClickedMouseLeft and not bMovingAnyPoint and not tImGui.IsAnyWindowHovered() then
        local px = (camera2d.mx - x) * camera2d.sx
        local py = (camera2d.my - y) * camera2d.sy
        camera2d.mx = x
        camera2d.my = y
        camera2d:setPos(camera2d.x + px,camera2d.y - py)
    end
    if tPivotShape.visible then
        if tPivotShape.bFollowMouse then
            local x,y = mbm.to2dw(x,y)
            tPivotShape:setPos(x,y)
            tPivotShape.tPivot.x = x
            tPivotShape.tPivot.y = y
        end
        if tPivotShape:isOver(x,y) then
            tPivotShape:setColor(1,1,0,1)
        else
            tPivotShape:setColor(1,0,0,1)
        end
    end
end

function onTouchUp(key,x,y)
    isClickedMouseLeft = false
    tPivotShape.bFollowMouse = false
    bMovingAnyPoint = false
    camera2d.mx = x
    camera2d.my = y
end

function onTouchZoom(zoom)
    local IsAnyWindowHovered = tImGui.IsAnyWindowHovered()
    if bEnableResizeOnScroll and not IsAnyWindowHovered then
        local tFrame = getSelectedFrame()
        if tFrame and tFrame.tShape.visible then
            local width  = tFrame.width +  ( zoom * iStep_zoom)
            local height = tFrame.height + ( zoom * iStep_zoom)
            if width > 0 and height > 0 then
                resizeShape(tFrame,width,height)
            end
        end
    end
    if IsAnyWindowHovered == false and bShowAnimationEdit then
        tAnimationOptions.tScaleAnim.sx = tAnimationOptions.tScaleAnim.sx + (zoom * 0.1)
        if tAnimationOptions.tScaleAnim.sx < 0.1 then
            tAnimationOptions.tScaleAnim.sx = 0.1
        elseif tAnimationOptions.tScaleAnim.sx > 10 then
            tAnimationOptions.tScaleAnim.sx = 10
        end
        tAnimationOptions.tScaleAnim.sy = tAnimationOptions.tScaleAnim.sx
    end
    if IsAnyWindowHovered == false and bShowEditPhysics then
        tPhysicsOptions.tScalePhysics.sx = tPhysicsOptions.tScalePhysics.sx + (zoom * 0.1)
        if tPhysicsOptions.tScalePhysics.sx < 0.1 then
            tPhysicsOptions.tScalePhysics.sx = 0.1
        elseif tPhysicsOptions.tScalePhysics.sx > 10 then
            tPhysicsOptions.tScalePhysics.sx = 10
        end
        tPhysicsOptions.tScalePhysics.sy = tPhysicsOptions.tScalePhysics.sx
    end
end

function onKeyDown(key)
    if key == mbm.getKeyCode('control') then
        keyControlPressed = true
    elseif keyControlPressed then
        if key == mbm.getKeyCode('S') then -- Ctrl+S
            onSaveSpriteEditor()
        elseif key == mbm.getKeyCode('O') then -- Ctrl+O
            onOpenSprite()
        elseif key == mbm.getKeyCode('N') then -- Ctrl+N
            onNewSpriteEditor()
        elseif key == mbm.getKeyCode('I') then -- Ctrl+I
            onOpenImage()
        elseif key == mbm.getKeyCode('A') then -- Ctrl+A
            onEditAnimations()
        elseif key == mbm.getKeyCode('F') then -- Ctrl+F
            onShowAddFrame()
        elseif key == mbm.getKeyCode('B') then -- Ctrl+B
            onSaveSpriteBinary()
        elseif key == mbm.getKeyCode('P') then -- Ctrl+P
            onEditPhysics()
        end
    end
end

function onKeyUp(key)
    if key == mbm.getKeyCode('control') then
        keyControlPressed = false
    end
end

function onLoop(delta)
    main_menu_sprite()
    if bTextureViewOpened then
        shouldICollapse(tWindowsTitle.title_image_selector)
        local closed_clicked = tUtil.showTextureAssets(tWindowsTitle.title_image_selector,tTexturesToEditor,0,0)
        if closed_clicked then
            bTextureViewOpened = false
        end
    end
    if bShowAddFrameOnceWhenSelectedTexture == nil and hasTextureSelected(tTexturesToEditor) then
        tFrameAddOptions.bShowAddFrame = true
        bShowAddFrameOnceWhenSelectedTexture = true
        unCollapse(tWindowsTitle.title_add_frame)
    end
    if tFrameAddOptions.bShowAddFrame then
        showFrameAdd()
    end
    
    if bShowFrameList then
        showFrameList()
    end
    if bShowFrameEdit then
        showFrameEdit()
    end
    if bShowFrameBulkOps then
        showFrameBulkOperations()
    end
    if tFrameAddOptions.bShowFramePreview then
        showFramePreview()
    end
    if bShowAnimationEdit then
        showAnimationAdd(delta)
    end
    if bShowAdvancedOptions then
        showAdvancedOptions()
    end
    if bShowEditPhysics then
        showEditPhysics()
    end
    tUtil.showOverlayMessage()
    if #tFrameList > 0 and
       not tFrameList[1].bCompositeFrame and
       #tPhysicsOptions.tLinesPhysics == 0 and
       tFrameList[1].tShape.bFirstRender == false then
        addPhysics(tFrameList[1].tShape)
        for i=1, #tFrameList[1].tSubsetList do
            addPhysics(tFrameList[1].tSubsetList[i].tShape)
        end
    end
    tex_alpha_pattern:setPos(camera2d.x,camera2d.y)
end
