local lenses = {16, 24, 35, 50, 85, 135, 200, 600}
local speedFields = {"MaxWalkSpeed", "MaxWalkSpeedCrouched"}
local lensIndex, slow = 4, false
local walkSpeed = 125 -- Unreal centimeters per second.
local state
local pending
local shotNumber = 0
local lastError
local engine
local optics
local subjects
local meter
local motion
local viewmodel
local scriptPath = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local buildFinder, finderLayout, buildStudio, film, exposure
local settings = { stock=1, frame=1, pose=1, reticle=1 }
local reticles = { "Optical", "Square", "Circle", "None" }
local cameraVersion = "1.1.5"
local studioCards = { "photos", "lens", "film", "frame", "exposure", "subjects", "about" }
local lensCard, frameCard, exposureCard = 2, 4, 5
local assetPath = scriptPath .. "../Assets/"
local photos, captureConfig, imageFile, rawOutput

local function log(message)
    print("[VHOLUME Photo] " .. tostring(message) .. "\n")
end

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function address(object)
    return valid(object) and object:GetAddress() or nil
end

local objects = {}
local function object(path)
    local value = objects[path]
    if not valid(value) then
        value = StaticFindObject(path)
        assert(valid(value), "Missing Unreal object " .. path)
        objects[path] = value
    end
    return value
end

local function call(path, context, ...)
    return object(path)(context, ...)
end

local function system()
    return object("/Script/Engine.Default__KismetSystemLibrary")
end

local function gameplay()
    return object("/Script/Engine.Default__GameplayStatics")
end

local function load(path)
    local loaded = StaticFindObject(path)
    if valid(loaded) then return loaded end
    local library = system()
    return library:LoadAsset_Blocking(library:Conv_SoftObjPathToSoftObjRef(library:MakeSoftObjectPath(path)))
end

local ue = { valid = valid, object = object, call = call, load = load }
-- UE4SS b50986bd keeps a registry reference to every output table.
-- Only synchronous transforms with sweep disabled may share this storage.
-- Clear returned fields before reuse so the loader never writes weak
-- object references from a previous transform back into the next call.
local discardedHit = {}
function ue.discardHit()
    for key in pairs(discardedHit) do discardedHit[key] = nil end
    return discardedHit
end

-- Imported textures are transient UObjects. A Lua reference alone does not
-- keep them alive, and a recycled address may pass IsValid. A meshless
-- component owns a bounded set of material slots for the lifetime of this world only.
local preloadFiles={'Fonts/LCDGlyphs.png','Camera/Metal012.png','Camera/Metal029.png',
    'Camera/Leather037.png','Camera/arm-albedo.png','Studio/folder.png'}
-- Separate first shader/material setup from the largest (glyph) import.
-- The small HUD assets otherwise decode together on the first finder frame.
local warmSlots={1,0,2,3,4,5}
local hudSlots={}
for _,file in ipairs({"Controls/finder-lcd","Controls/finder-digits","Controls/finder-pointer",
        "Studio/focus-near","Studio/focus-aligned","Studio/focus-far","Controls/reticle-optical","Camera/eyepiece-shade"}) do
    local slot=#preloadFiles
    hudSlots[file]=slot
    preloadFiles[slot+1]=file..".png"
    warmSlots[#warmSlots+1]=slot
end
local textures = {}
function ue.finderTexture(pc,name)
    local slot=hudSlots[name]
    if slot then return ue.texture(pc,assetPath..preloadFiles[slot+1],slot) end
end
local function prepareOwner(pc)
    if not valid(textures.owner) then
        local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
        local owner=call('/Script/Engine.Actor:AddComponentByClass',pc,
            object('/Script/Engine.StaticMeshComponent'),true,identity,false)
        assert(valid(owner),'Cannot retain camera textures')
        textures={owner=owner,pc=pc}
        return true
    end
end
function ue.texture(pc,path,slot)
    local entry = textures[slot]
    if entry and entry.path == path and valid(entry.texture)
            and entry.texture:GetFullName() == entry.name and valid(textures.owner) then
        return entry.texture
    end
    if prepareOwner(pc) then entry=nil end
    -- Use the lossless, predecoded variant for the six common textures.
    -- Preserve the PNG path for modders and older payloads.
    local library=object('/Script/Engine.Default__KismetRenderingLibrary')
    local texture
    if slot<6 and preloadFiles[slot+1] and path==assetPath..preloadFiles[slot+1] then
        local fast=path:sub(1,-5)..'.tga'
        local file=io.open(fast,'rb')
        if file then
            file:close()
            texture=library:ImportFileAsTexture2D(pc,fast)
        end
    end
    if not valid(texture) then texture=object('/Script/Engine.Default__KismetRenderingLibrary'):ImportFileAsTexture2D(pc,path) end
    assert(valid(texture),'Missing camera texture '..path)
    local material=entry and entry.material
    if not valid(material) then
        local shader=load('/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque')
        material=call('/Script/Engine.PrimitiveComponent:CreateDynamicMaterialInstance',
            textures.owner,slot,shader,FName('PhotoTexture'..slot))
    end
    assert(valid(material),'Cannot bind camera texture')
    call('/Script/Engine.MaterialInstanceDynamic:SetTextureParameterValue',material,FName('SlateUI'),texture)
    textures[slot]={path=path,texture=texture,name=texture:GetFullName(),material=material}
    return texture
end
-- Limit startup to one import or one preparation step per game tick.
-- Early equips share this queue rather than decoding every texture at once.
local warmIndex=1
-- The first Canvas draw can stall the render thread even when the Lua
-- callback has finished. Exercise the LCD draw path once during loading.
local canvasWarmed=false
local function primeCanvas(pc)
    local library=object('/Script/Engine.Default__KismetRenderingLibrary')
    local target=library:CreateRenderTarget2D(pc,8,8,2,{R=0,G=0,B=0,A=1},false,false)
    assert(valid(target),'LCD warmup target unavailable')
    local context={}
    local ok,why=pcall(function()
        library:ClearRenderTarget2D(pc,target,{R=0,G=0,B=0,A=1})
        library:BeginDrawCanvasToRenderTarget(pc,target,context,context,context)
        call('/Script/Engine.Canvas:K2_DrawTexture',context.Canvas,textures[0].texture,
            {X=0,Y=0},{X=8,Y=8},{X=0,Y=0},{X=1,Y=1},{R=1,G=1,B=1,A=1},2,0,{X=0,Y=0})
    end)
    if valid(context.Canvas) then
        local closed,err=pcall(function() library:EndDrawCanvasToRenderTarget(pc,context) end)
        if not closed then ok,why=false,err end
    end
    library:ReleaseRenderTarget2D(target)
    if not ok then error(why) end
end
local function warmCamera(pc)
    if not warmIndex or not valid(pc) then return end
    local pawn=gameplay():GetPlayerPawn(pc,0)
    if not valid(pawn) then return end
    if warmIndex==1 and not valid(call('/Script/Engine.Actor:GetComponentByClass',pawn,
            object('/Script/Engine.CharacterMovementComponent'))) then
        warmIndex=nil
        return
    end
    if warmIndex==3 and not canvasWarmed and textures[0] and valid(textures[0].texture) then
        canvasWarmed=true
        local ok,reason=pcall(primeCanvas,pc)
        if not ok then log('Deferred LCD draw: '..tostring(reason)) end
        return
    end
    -- Register the owner on a separate tick before the first texture upload.
    if not valid(textures.owner) then
        prepareOwner(pc)
        return
    end
    local slot=warmSlots[warmIndex]
    if slot then
        local ok,reason=pcall(ue.texture,pc,assetPath..preloadFiles[slot+1],slot)
        warmIndex=warmIndex+1
        if not ok then log('Deferred camera texture: '..tostring(reason)) end
        return
    end
    local ok,done=pcall(viewmodel.prepare,pawn)
    if not ok then log("Deferred viewmodel preparation: "..tostring(done)) end
    if not ok or done then warmIndex=nil end
end

local binds, cameraInput, pad
local bindingsLoaded
local audio
local lensTransition = .19

local function localPlayer()
    if not valid(engine) then engine = FindFirstOf("GameEngine") end
    if not valid(engine) or not valid(engine.GameViewport) then return end
    local pc = gameplay():GetPlayerController(engine.GameViewport, 0)
    if not valid(pc) then return end
    return pc
end

local function component(actor, kind)
    return call("/Script/Engine.Actor:GetComponentByClass", actor, object("/Script/Engine." .. kind))
end

local function gate(pc, portrait)
    local layout = object("/Script/UMG.Default__WidgetLayoutLibrary")
    local size = layout:GetViewportSize(pc)
    local w, h = math.floor(size.X), math.floor(size.Y)
    if portrait == nil then portrait = h > w end
    local columns, rows = film.ratio(settings.frame, portrait)
    local rect = finderLayout(w,h,columns,rows)
    rect.width, rect.height = w,h
    rect.dpi = math.max(0.01,layout:GetViewportScale(pc))
    rect.fullWidth = math.min(w,h*columns/rows)
    rect.filmWidth = portrait and math.min(24,36*columns/rows) or math.min(36,24*columns/rows)
    rect.portrait, rect.columns, rect.rows = portrait,columns,rows
    return rect
end

local grainTexture
local function releaseFilm(active)
    if active.restoreGrain and valid(active.pc) then
        if system():GetConsoleVariableIntValue("r.FilmGrain") == 1 then
            system():ExecuteConsoleCommand(active.pc,"r.FilmGrain 0",active.pc)
        end
        active.restoreGrain = nil
    end
end

local function applyFilm(active)
    if not valid(grainTexture) then
        local path = "/Engine/EngineResources/FilmGrains/Marcie_Grain_v3_128_M2_000"
        grainTexture = load(path .. ".Marcie_Grain_v3_128_M2_000")
    end
    if not active.restoreGrain and system():GetConsoleVariableIntValue("r.FilmGrain") == 0 then
        system():ExecuteConsoleCommand(active.pc,"r.FilmGrain 1",active.pc)
        active.restoreGrain = true
    end
    local grain, size = exposure.grain(active.exposure.iso)
    film.apply(active.lens,active.stock,valid(grainTexture) and grainTexture or nil,grain,size)
end

local function applyExposure(active, force)
    if exposure.mode == 1 and active.meterActor then meter.release(active) end
    local previous = active.exposure
    local values = exposure.solve(exposure, active.sceneEV)
    values.flash=exposure.flash
    active.exposure = values
    if active.raised then
        if force or not previous or values.aperture ~= previous.aperture then optics.apply(active) end
        if force or not previous or values.iso ~= previous.iso then applyFilm(active) end
        if force or not previous or values.ev ~= previous.ev or values.speed ~= previous.speed then
            local stock = active.firstPerson.PostProcessBlendWeight > 0 and active.firstPerson.PostProcessSettings
            exposure.apply(active.lens.PostProcessSettings, values, stock)
        end
    end
end

local function updateFocusLabels(active)
    local ui = active.ui
    if not active.raised or not ui or not valid(ui.widget) then return end
    local focus, subject = optics.readout(active)
    ui.setExposure(exposure.modes[exposure.mode][1],active.exposure,exposure.speedText(active.exposure.speed))
    ui.setFocusDetails(focus,subject)
    ui.setFocusIndicator(optics.focusIndicator(active))
    ui.setControlActive("dof", optics.enabled)
    ui.setControlActive("mode", optics.manual)
end

local function updateLabels(active, message)
    local rect = active.rect
    local focalLength = lenses[lensIndex]
    active.previewFov = math.deg(2 * math.atan(rect.filmWidth / (2 * focalLength)))
    active.previewAspect = rect.columns / rect.rows
    local ui = active.ui
    if not ui or not valid(ui.widget) then return end
    local lens = string.format("%d mm",focalLength)
    if active.raised then ui.setLens(lens) else ui.lens:SetText(FText(lens)) end
    ui.setControlActive("walk", slow)
    if active.raised then
        ui.setFrameNumber(shotNumber+1)
        ui.setFormat(film.stocks[settings.stock][1],exposure.dofStrengths[exposure.dofBoost])
        updateFocusLabels(active)
    else
        if ui.setReadout and active.exposure then
            ui.setReadout(exposure.modes[exposure.mode][1],active.exposure,
                exposure.speedText(active.exposure.speed))
        end
        local format = active.rect.portrait and "PORTRAIT" or "LANDSCAPE"
        ui.summary:SetText(FText(string.format("%s  %d:%d   /   %s   /   %s",format,
            active.rect.columns,active.rect.rows,film.stocks[settings.stock][1],
            slow and "SLOW WALK ON" or "SLOW WALK OFF")))
        ui.setPlacement(active.placing and subjects.poses[settings.pose][1])
    end
    if message then ui.setNotice(message, gameplay():GetRealTimeSeconds(active.pc)) end
end

local function present(active, effect, message, direction, sound)
    local now = gameplay():GetRealTimeSeconds(active.pc)
    if effect=="equip" or effect=="raise" or effect=="lower" or effect=="stow" then
        active.presentationMotion = {effect=effect,time=now}
        viewmodel.play(active,effect,now)
        -- Raising starts from the current carry pose. The normal tick has
        -- already drawn it. A second skin/scene update here would repeat
        -- the same pose on the frame that constructs the full finder HUD.
        if effect~="raise" then
            viewmodel.tick(active,now,pending~=nil and not (pending.readyToSave or pending.saved))
        end
        assert(not active.viewmodelFailed, "Camera presentation lost during view change")
    end
    active.lastEffect = effect
    active.ui.playEffect(effect, now, direction)
    if message then active.ui.setNotice(message, now) end
    audio.play(active, sound or effect, now)
end

local controllerPath = "/Script/Engine.PlayerController:"
local function setLookScales(pc, yaw, pitch)
    call(controllerPath .. "SetDeprecatedInputYawScale", pc, yaw)
    call(controllerPath .. "SetDeprecatedInputPitchScale", pc, pitch)
end

local function restoreLookScales(active)
    local look = active.lookScales
    if not look then return end
    if valid(active.pc) then setLookScales(active.pc, look.yaw, look.pitch) end
    active.lookScales = nil
end

local function updateLookScales(active)
    if not binds.aimScaling() or not active.raised or active.studio or active.menuOpen or active.stowAt then
        restoreLookScales(active)
        return
    end
    -- Match gameplay's projected motion when zoomed in. Wider views keep stock input.
    local finderTangent = math.tan(math.rad(active.lens.FieldOfView) / 2)
    local gameplayTangent = math.tan(math.rad(active.firstPerson.FieldOfView) / 2)
    local scale = finderTangent / gameplayTangent
    if scale >= 1 - 1e-6 then
        restoreLookScales(active)
        return
    end
    local look = active.lookScales
    if not look then
        look = { yaw = active.pc.InputYawScale, pitch = active.pc.InputPitchScale }
        active.lookScales = look
    end
    if scale ~= look.scale then
        setLookScales(active.pc, look.yaw * scale, look.pitch * scale)
        look.scale = scale
    end
end

local setFov = "/Script/Engine.CameraComponent:SetFieldOfView"
local function applyLens(active, animate)
    if not active.raised then return end
    -- Preserve the lens's angle for either orientation of a 36 x 24 mm frame.
    local rect = active.rect
    active.focalLength = lenses[lensIndex]
    local gateWidth = rect.filmWidth * rect.fullWidth / rect.w
    local angle = math.deg(2 * math.atan(gateWidth / (2 * active.focalLength)))
    local now = gameplay():GetRealTimeSeconds(active.pc)
    call("/Script/Engine.CameraComponent:SetAspectRatio", active.lens, rect.w / rect.h)
    if animate then
        active.lensMotion = { from = active.lens.FieldOfView, to = angle, time = now }
        active.readyAt = math.max(active.readyAt or 0, now + lensTransition + .045)
    else
        active.lensMotion = nil
        call(setFov, active.lens, angle)
        active.readyAt = math.max(active.readyAt or 0, now + .075)
    end
    updateLookScales(active)
end

local function tickLens(active, now)
    local motion = active.lensMotion
    if not active.raised or not motion then return end
    local t = math.min(1, math.max(0, (now - motion.time) / lensTransition))
    local eased = t * t * (3 - 2 * t)
    call(setFov, active.lens, motion.from + (motion.to - motion.from) * eased)
    if t == 1 then active.lensMotion = nil end
end

local function discardHud(active)
    local prep=active.preparedHud
    active.preparedHud=nil
    if not prep then return end
    if prep.ui then prep.ui.close()
    elseif valid(prep.widget) then call("/Script/UMG.Widget:RemoveFromParent",prep.widget) end
end

local function advanceHud(active)
    local prep=active.preparedHud
    if not prep then
        local rect=active.rect
        prep={rect=rect,controller=active.controller,reticle=settings.reticle,grid=exposure.grid}
        active.preparedHud=prep
        prep.ui=buildFinder(ue,active.pc,rect,true,assetPath,binds,
            prep.reticle,prep.controller,prep.grid,nil,prep)
    elseif prep.work then
        -- UE4SS must execute reflected calls on the registered Lua state.
        -- Advance an explicit stage on the game tick, never a coroutine.
        prep.work=prep.work()
    end
    return not prep.work
end

local function removeOverlay(active)
    discardHud(active)
    if active.carryUI and not active.raised then
        active.carryUI.close()
        active.carryUI=nil
    end
    if active.ui and active.ui.close then active.ui.close()
    elseif active.ui and valid(active.ui.widget) then
        call("/Script/UMG.Widget:RemoveFromParent", active.ui.widget)
    end
    active.ui = nil
end

local function matchingHud(active, prep, rect)
    return prep and not prep.work and prep.ui and valid(prep.widget)
            and rect.width==prep.rect.width and rect.height==prep.rect.height
            and rect.dpi==prep.rect.dpi and rect.portrait==prep.rect.portrait
            and rect.columns==prep.rect.columns and rect.rows==prep.rect.rows
            and active.controller==prep.controller and settings.reticle==prep.reticle
            and exposure.grid==prep.grid
end

local function buildOverlay(active, rect)
    local prep=active.preparedHud
    local ready
    if active.raised and matchingHud(active,prep,rect) then
        ready=prep.ui
        active.preparedHud=nil
    end
    -- Keep the last LCD frame on the physical camera through the lift.
    if active.raised and active.ui and active.ui.worldSurface then
        active.carryUI,active.ui=active.ui,nil
    end
    removeOverlay(active)
    active.rect = rect
    local surface
    if not active.raised then
        surface = assert(viewmodel.screenLayout(active,rect.columns<rect.rows), "Camera LCD is unavailable")
    end
    active.ui = ready or buildFinder(ue, active.pc, rect, active.raised, assetPath, binds, settings.reticle, active.controller, exposure.grid,surface)
    active.ui.layout={rect=rect,controller=active.controller,reticle=settings.reticle,grid=exposure.grid,
        ui=active.ui,widget=active.ui.widget}
end

local function bindOverlay(active, controlsOnly)
    local rect = active.rect
    local presentation = active.presentationMotion
    if presentation then
        local now = gameplay():GetRealTimeSeconds(active.pc)
        if now-presentation.time < viewmodel.duration(presentation.effect) then
            active.ui.playEffect(presentation.effect,presentation.time)
            active.ui.tickEffects(now)
        else active.presentationMotion=nil end
    end
    if not controlsOnly then
        applyLens(active)
        applyExposure(active,true)
    end
    updateLabels(active)
    active.ui.visible(not active.studio and not active.menuOpen)
    if not active.raised and not active.studio then
        assert(viewmodel.attachMenu(active,active.ui,rect,gameplay():GetRealTimeSeconds(active.pc)),
            "Cannot bind the carry LCD")
    end
end

local function rebuildOverlay(active, rect, controlsOnly)
    buildOverlay(active, rect)
    bindOverlay(active, controlsOnly)
end

local function switchOverlay(active,rect)
    local ui=active.ui
    if not active.raised and ui and active.carryUI and valid(active.carryUI.widget) then
        local layout=ui.layout
        if matchingHud(active,layout,rect) then
            -- Keep the finder attached but hidden until the next lift. The LCD
            -- is already bound to the camera and can be refreshed in place.
            discardHud(active)
            ui.visible(false)
            ui.setAtEye(false)
            active.preparedHud=layout
            active.ui,active.carryUI=active.carryUI,nil
            active.rect=rect
            bindOverlay(active)
            return
        end
    end
    rebuildOverlay(active,rect)
end

local function solo(pc)
    return system():IsStandalone(pc) or (system():IsServer(pc) and gameplay():GetNumPlayerControllers(pc) == 1)
end

local function restoreWalk(active)
    if active.walk and valid(active.movement) then
        for field, speed in pairs(active.walk) do
            if active.movement[field] == speed.limit then active.movement[field] = speed.original end
        end
    end
    active.walk = nil
end

local function updateWalk(active)
    if not slow or not solo(active.pc) then
        restoreWalk(active)
        if slow then
            slow = false
            updateLabels(active)
        end
        return
    end
    local movement = active.movement
    active.walk = active.walk or {}
    for _, field in ipairs(speedFields) do
        local current, previous = movement[field], active.walk[field]
        if not previous or current ~= previous.limit then
            local limit = math.min(current, walkSpeed)
            active.walk[field] = { original = current, limit = limit }
            movement[field] = limit
        end
    end
end

local function cameraPose(active)
    local location = call("/Script/Engine.SceneComponent:K2_GetComponentLocation", active.firstPerson)
    local position = { X = location.X, Y = location.Y, Z = location.Z }
    local rotation = call("/Script/Engine.Controller:GetControlRotation", active.pc)
    return position, { Pitch = rotation.Pitch, Yaw = rotation.Yaw, Roll = 0 }
end

local function trackCamera(active)
    local location, rotation = cameraPose(active)
    local last = active.lastTracked
    if last and last.X == location.X and last.Y == location.Y and last.Z == location.Z
            and last.Pitch == rotation.Pitch and last.Yaw == rotation.Yaw then return end
    call("/Script/Engine.Actor:K2_SetActorLocationAndRotation",
        active.camera, location, rotation, false, ue.discardHit(), true)
    last = last or {}
    last.X, last.Y, last.Z = location.X, location.Y, location.Z
    last.Pitch, last.Yaw = rotation.Pitch, rotation.Yaw
    active.lastTracked = last
end

local function hideLocalBody(active)
    if active.hiddenMeshes then return end
    -- Component visibility stays local even when the level has a net driver.
    local meshes = call("/Script/Engine.Actor:K2_GetComponentsByClass", active.pawn, object("/Script/Engine.MeshComponent"))
    active.hiddenMeshes = {}
    for index = 1, #meshes do
        local mesh = meshes[index]:get()
        if valid(mesh) and mesh.bHiddenInGame == false then
            active.hiddenMeshes[#active.hiddenMeshes + 1] = mesh
            call("/Script/Engine.SceneComponent:SetHiddenInGame", mesh, true, false)
        end
    end
end

local function restoreLocalBody(active)
    for _, mesh in ipairs(active.hiddenMeshes or {}) do
        if valid(mesh) then call("/Script/Engine.SceneComponent:SetHiddenInGame", mesh, false, false) end
    end
    active.hiddenMeshes = nil
end

local function releaseView(active, controller, pawn, blend)
    active.liftingFinder=nil
    if active.raised and valid(active.lens) then
        active.lens.PostProcessSettings.DepthOfFieldFocalDistance=0
    end
    cameraInput.disable()
    restoreLookScales(active)
    restoreLocalBody(active)
    if active.raised and valid(controller) and valid(pawn)
            and address(active.pc) == address(controller) then
        call("/Script/Engine.PlayerController:SetViewTargetWithBlend", controller, pawn, blend or 0, 1, 0, false)
    end
    active.raised = false
end

local function setStudioInput(active, locked)
    if (active.studioInput == true) == locked then return end
    if valid(active.pc) then
        call("/Script/Engine.Controller:SetIgnoreMoveInput",active.pc,locked)
        call("/Script/Engine.Controller:SetIgnoreLookInput",active.pc,locked)
    end
    active.studioInput = locked
end

local widgetLibrary = "/Script/UMG.WidgetBlueprintLibrary:"
local function setStudioCursor(active, visible)
    if (active.studioCursor == true) == visible or not valid(active.pc) then return end
    active.studioCursor = visible
    active.pc.bShowMouseCursor = visible
    local lib = object("/Script/UMG.Default__WidgetBlueprintLibrary")
    if visible then
        call(widgetLibrary.."SetInputMode_GameAndUIEx",lib,active.pc,nil,0,false,false)
    else
        call(widgetLibrary.."SetInputMode_GameOnly",lib,active.pc,false)
    end
end

local function refreshStudio(active)
    if active.keyPage then
        active.studio.keyStatus(active.keyCapture,active.keyNotice,active.keyReset,active.controller)
        return
    end
    local stock, frame = film.stocks[settings.stock], film.frames[settings.frame]
    local portrait = active.portrait
    if portrait == nil then portrait = active.rect.portrait end
    local x,y = film.ratio(settings.frame,portrait)
    local orientation = x == y and "Square frame" or (portrait and "Portrait" or "Landscape")
    active.studio.update(active.studioCard,{
        photos={captureConfig.formats[captureConfig.format],"Save to "..photos.caption(),"folder"},
        lens={string.format("%d mm",lenses[lensIndex]),"Focal length","lens"..lenses[lensIndex],binds.aimScaling()},
        film={stock[1],stock[3],stock[2]},
        frame={x..":"..y,x==y and orientation or frame[1].." / "..orientation,
            "frame"..settings.frame..(portrait and x~=y and "p" or "")},
        subjects={subjects.poses[settings.pose][1],"Robert","subject"..settings.pose},
        about={cameraVersion,"Photo Camera"},
    },portrait,x==y,reticles[settings.reticle],exposure,active.controller)
    active.studio.notice("")
end

local function buildOptions(active, rect)
    if active.keyPage then discardHud(active) end
    local focused
    if active.studio then
        if active.studioKeyPage == active.keyPage and active.studioExposurePage == active.exposurePage
                and active.studioOutputPage == active.outputPage and active.studioPlayback==active.playback then
            focused = active.studio.focused()
        end
        active.studio.close()
    end
    local surface = assert(viewmodel.screenLayout(active), "Camera Settings LCD is unavailable")
    local carry=active.carryUI or active.ui
    surface.panelOwner=carry and carry.renderer
    active.studio = buildStudio(ue,active.pc,rect,assetPath,binds,studioCards,active.keyPage,active.raised,
        active.exposurePage, exposure, active.outputPage, captureConfig,surface,active.playback)
    active.studioPlayback=active.playback
    active.studioKeyPage = active.keyPage
    if focused then active.studio.focus(focused.action,focused.step,focused.card) end
    active.studioRect = rect
    active.studioExposurePage = active.exposurePage
    active.studioOutputPage = active.outputPage
    -- Binding immediately draws the shared target. Populate its labels and
    -- sprite first so the transition never exposes an unfinished frame.
    refreshStudio(active)
    assert(viewmodel.attachStudio(active,active.studio,rect,gameplay():GetRealTimeSeconds(active.pc)),
        "Cannot bind the Camera Settings LCD")
end

local function closeStudio(active, restoreControls)
    if not active.studio then return end
    local surface=active.studio.worldSurface
    local now=valid(active.pc) and gameplay():GetRealTimeSeconds(active.pc) or 0
    viewmodel.closeStudio(active,now)
    active.studio.close()
    active.studio = nil
    active.studioRect = nil
    active.studioKeyPage = nil
    active.exposurePage, active.studioExposurePage = nil,nil
    active.outputPage, active.studioOutputPage = nil,nil
    if active.playback then active.playback.close() end
    active.playback,active.studioPlayback=nil,nil
    active.keyPage, active.keyCapture, active.keyNotice, active.keyReset = nil,nil,nil,nil
    setStudioCursor(active,false)
    setStudioInput(active,false)
    if restoreControls and surface and active.ui and valid(active.ui.widget) then
        if active.raised and active.carryUI then
            assert(viewmodel.attachMenu(active,active.carryUI,active.rect,now),"Cannot restore the camera LCD")
        end
        -- Keep the physical display lit while pulling out of Settings.
        active.presentationMotion=active.raised and {effect="raise",time=now} or nil
    end
end

local function showStudio(active)
    optics.releaseCarry(active)
    if active.raised then
        -- Keep photo focus off the near LCD until the finder returns to the eye.
        active.liftingFinder=true
        active.lens.PostProcessSettings.DepthOfFieldFocalDistance=0
    end
    cameraInput.disable()
    if active.placing then subjects.cancel(active); updateLabels(active) end
    active.studioCard = active.studioCard or 1
    buildOptions(active,gate(active.pc,active.portrait))
    updateLookScales(active)
    setStudioInput(active,true)
    setStudioCursor(active,true)
    active.ui.visible(false)
    audio.play(active,"open",gameplay():GetRealTimeSeconds(active.pc))
end

local function photoDirectory()
    return photos.directory()
end

local function openPhotos(active)
    active.studio.notice(photos.open())
end

local function releaseMotion(shot)
    if shot.renderReleased then return end
    local ok, err = pcall(motion.release,shot)
    shot.renderReleased=true
    if not ok then log("Exposure cleanup: " .. tostring(err)) end
end

local function photoSaving(shot)
    return shot and (shot.readyToSave or shot.saved)
end

local function photoNotice(shot,message,now)
    local active=state
    if not active or not active.ui or not valid(active.ui.widget) then return end
    active.ui.setNotice(message,now)
    if active.studio then active.studio.notice(message) end
end

local function abortMotion(active, message, force)
    local shot = pending
    if not shot or shot.owner ~= active then return end
    -- An exposed frame belongs to the save job, not the viewfinder lifetime.
    if photoSaving(shot) and not force then return end
    pending = nil
    if shot.startedAt and shot.duration > 0 and not photoSaving(shot) then
        audio.cancelShutter(active)
    end
    rawOutput.cancel(shot)
    releaseMotion(shot)
    if shot.partPath then os.remove(shot.partPath) end
    if shot.exrPartPath then os.remove(shot.exrPartPath) end
    if message and state==active then updateLabels(active,message) end
end

local function stow(departing)
    if not state then return end
    local active = state
    state = nil
    local pc = departing and active.pc or localPlayer()
    local pawn = departing and active.pawn or (valid(pc) and gameplay():GetPlayerPawn(pc, 0)) or nil
    local steps = {
        function() cameraInput.disable() end,
        function() abortMotion(active) end,
        function() meter.release(active) end,
        function() optics.release(active, pc or active.pc) end,
        function() releaseFilm(active) end,
        function() releaseView(active, pc, pawn) end,
        function() restoreWalk(active) end,
        function() closeStudio(active) end,
        function() subjects.clear(active) end,
        function() viewmodel.release(active) end,
        function() removeOverlay(active) end,
        function() audio.release(active) end,
        function()
            if valid(active.camera) then call("/Script/Engine.Actor:K2_DestroyActor", active.camera) end
        end,
    }
    for _, cleanup in ipairs(steps) do
        local ok, err = pcall(cleanup)
        if not ok then log("Photo cleanup: " .. tostring(err)) end
    end
end

local raiseOrLower
local function requestStow()
    if not state or state.stowAt then return end
    optics.releaseCarry(state)
    closeStudio(state)
    cameraInput.disable()
    restoreLookScales(state)
    subjects.cancel(state)
    if state.raised then raiseOrLower() end
    updateLabels(state)
    present(state, "stow")
    local move=state.viewmodel and state.viewmodel.move
    state.stowAt = gameplay():GetRealTimeSeconds(state.pc) + (move and move.duration or viewmodel.duration("stow"))
end

local function tickCameraBody(active,now,capturing)
    viewmodel.tick(active,now,capturing)
    assert(not active.viewmodelFailed, "Camera presentation lost during view change")
    -- Start the photo optics while the translucent pane still covers the lens.
    if active.liftingFinder and active.raised and not active.studio
            and (viewmodel.ready(active) or active.viewmodel.glassOnly) then
        active.liftingFinder=nil
        optics.apply(active)
    end
    local blurError = optics.tickCarry(active,capturing)
    if blurError then log("Carry focus unavailable: " .. tostring(blurError)) end
end

local function equip(pc, pawn, controller, openStudio)
    if state then requestStow(); return end
    if not valid(pawn) then
        log("Camera needs a possessed player pawn.")
        return
    end
    local cameras = call("/Script/Engine.Actor:K2_GetComponentsByClass", pawn, object("/Script/Engine.CameraComponent"))
    local firstPerson
    for index = 1, #cameras do
        local camera = cameras[index]:get()
        if valid(camera) and call("/Script/Engine.ActorComponent:IsActive", camera) then
            firstPerson = firstPerson or camera
            if camera:GetFName():ToString() == "FirstPersonCamera" then
                firstPerson = camera
                break
            end
        end
    end
    local movement = component(pawn, "CharacterMovementComponent")
    if not valid(firstPerson) or not valid(movement) then
        log("No active player camera and movement component are available.")
        return
    end
    state = { pc = pc, pawn = pawn, firstPerson = firstPerson, movement = movement, raised = false,
        menuOpen = false, stock = settings.stock, controller = controller, tickCameraBody = tickCameraBody }
    state.assembling = "body"
    state.openSettings = openStudio
end

-- Keep the partial actor under normal stow/map cleanup. No component or
-- widget is cached on a timer, and only a finished camera becomes visible.
local function prepareLens(active)
    if not valid(active.camera) then
        local location, rotation = cameraPose(active)
        active.camera = active.pawn:GetWorld():SpawnActor(object("/Script/Engine.CameraActor"), location, rotation)
        assert(valid(active.camera), "Cannot spawn the photo camera")
        call("/Script/Engine.Actor:SetOwner", active.camera, active.pawn)
        active.lens = component(active.camera, "CameraComponent")
        assert(valid(active.lens), "Photo camera is missing its lens component")
        call("/Script/Engine.CameraComponent:SetConstraintAspectRatio", active.lens, true)
    end
end

local function advanceEquip(active)
    if active.assembling == "body" then
        if warmIndex then return end
        if viewmodel.buildStep(active) then active.assembling = "lens" end
    elseif active.assembling == "lens" then
        -- Allocate the photo camera on its own construction tick, before a
        -- settings-to-finder switch has to move the eye and update the HUD.
        prepareLens(active)
        active.assembling = "screen"
    elseif active.assembling == "hud" then
        active.tickCameraBody(active,gameplay():GetRealTimeSeconds(active.pc),false)
        if active.openSettings then
            active.assembling=nil
        elseif advanceHud(active) then active.assembling=nil end
    elseif active.assembling == "screen" then
        buildOverlay(active,gate(active.pc))
        active.assembling = "attach"
    else
        bindOverlay(active)
        viewmodel.reveal(active)
        updateWalk(active)
        present(active, "equip")
        active.assembling = nil
        if not active.openSettings then active.assembling="hud" end
        log("Equipped at " .. lenses[lensIndex] .. " mm.")
    end
end

raiseOrLower=function()
    local active = state
    if not active or gameplay():IsGamePaused(active.pc) then return end
    if active.placing then
        subjects.cancel(active)
        updateLabels(active,"PLACEMENT FINISHED")
        audio.play(active,"finish",gameplay():GetRealTimeSeconds(active.pc))
        return
    end
    local wasRaised = active.raised
    if wasRaised then
        releaseView(active, active.pc, active.pawn, .22)
        optics.release(active, active.pc)
        releaseFilm(active)
        meter.release(active)
        active.meterFailed = nil
        active.subjectDistance, active.subjectCheck = nil, nil
        active.focusGoal = nil
    else
        optics.releaseCarry(active)
        prepareLens(active)
        if photos.preflight then photos.preflight() end
        active.raised = true
        active.liftingFinder=true
        trackCamera(active)
        hideLocalBody(active)
        call("/Script/Engine.PlayerController:SetViewTargetWithBlend", active.pc, active.camera, .24, 1, 0, false)
        active.readyAt = gameplay():GetRealTimeSeconds(active.pc) + viewmodel.duration("raise")
    end
    switchOverlay(active, gate(active.pc, active.portrait))
    if active.raised then cameraInput.enable(active.pc) end
    present(active, wasRaised and "lower" or "raise")
end

local function changeLens(direction)
    if not state or gameplay():IsGamePaused(state.pc) then return end
    lensIndex = (lensIndex + direction - 1) % #lenses + 1
    applyLens(state, not state.studio)
    if state.raised then optics.apply(state) end
    updateLabels(state)
    present(state, "lens", nil, direction)
end

local function changeFilm(active, step)
    local before = settings.stock
    settings.stock = (settings.stock - 1 + step) % #film.stocks + 1
    if before==settings.stock then return end
    active.stock = settings.stock
    if active.raised then applyFilm(active) end
    updateLabels(active)
    audio.play(active,"film",gameplay():GetRealTimeSeconds(active.pc))
end

local function changeRatio(active, step)
    if pending then return end
    local before = settings.frame
    settings.frame = (settings.frame - 1 + step) % #film.frames + 1
    if before==settings.frame then return end
    if not active.studio then
        rebuildOverlay(active, gate(active.pc,active.portrait))
        present(active, "frame",nil,nil,"ratio")
    else
        audio.play(active,"ratio",gameplay():GetRealTimeSeconds(active.pc))
    end
end

local function toggleFrame()
    if pending then
        if state.studio then state.studio.notice("Wait for the photo to finish saving.") end
        return false
    end
    local frame = film.frames[settings.frame]
    if frame[2] == frame[3] then
        if state.studio then
            state.studio.notice("Choose a rectangular ratio to rotate the frame.")
        else
            updateLabels(state,"SQUARE FRAME")
        end
        return false
    end
    state.portrait = not state.rect.portrait
    rebuildOverlay(state, gate(state.pc, state.portrait))
    if state.raised then
        local now=gameplay():GetRealTimeSeconds(state.pc)
        if not state.studio then viewmodel.reframe(state,now) end
        state.readyAt = math.max(state.readyAt, now + .22)
    end
    present(state,"frame",string.format("%s  /  %d:%d",
        state.rect.portrait and "PORTRAIT" or "LANDSCAPE",state.rect.columns,state.rect.rows))
    return true
end

local function toggleWalk()
    if not state or gameplay():IsGamePaused(state.pc) then return end
    if not solo(state.pc) then
        updateLabels(state, "WALK SOLO ONLY")
        return
    end
    slow = not slow
    updateWalk(state)
    updateLabels(state)
    present(state, "walk", slow and "SLOW WALK ON" or "SLOW WALK OFF")
end

local function updateExposure(active, force)
    applyExposure(active,force)
    updateLabels(active)
end

local function adjustExposure(active, setting, direction)
    if pending or not active.raised then return end
    local auto = (setting == "aperture" and active.exposure.apertureAuto)
        or (setting == "shutter" and active.exposure.shutterAuto)
        or (setting == "iso" and active.exposure.isoAuto)
    if auto then updateLabels(active,"CAMERA SETS "..setting:upper()); return end
    local previousMode = exposure.mode
    if not exposure.step(setting,direction) then return end
    if setting=="mode" and exposure.mode==previousMode then return end
    updateExposure(active,setting=="mode")
    -- Keep the dial animation. The shutter release and focus mode have their own cues.
    local cue = setting=="shutter" and "speed" or setting=="mode" and "exposure" or setting
    present(active,"aperture",nil,nil,cue)
end

local function adjustOptics(effect, direction)
    local active = state
    if not active or not active.raised then return end
    if effect == "af" then
        local locked = optics.autofocus(active)
        present(active, locked and "af_lock" or "af_miss", locked and "Focused" or "NO AF TARGET")
    elseif effect == "dof" then
        optics.toggle(active)
        present(active, effect, optics.enabled and "DEPTH OF FIELD ON" or "DEPTH OF FIELD OFF")
    elseif effect == "mode" then
        optics.toggleManual(active)
        present(active, effect, optics.manual and "MANUAL FOCUS" or "CONTINUOUS AUTOFOCUS")
    elseif effect == "aperture" then
        adjustExposure(active,effect,direction)
    end
end

local function finishShot(shot)
    if shot.finished then return end
    local good=true
    if shot.png then
        local w,h=imageFile.png(shot.path)
        good=w==shot.width and h==shot.height
    end
    if shot.keepEXR then
        local w,h=imageFile.exr(shot.exrPath)
        good=good and w==shot.width and h==shot.height
    end
    if shot.dng then
        local w,h=imageFile.dng(shot.dngPath)
        good=good and w==shot.width and h==shot.height
    end
    rawOutput.release(shot)
    shot.finished=true
    if pending==shot then pending=nil end
    log((good and "Saved " or "Photo validation failed: ")..shot.base)
    if state and not state.stowAt and not pending then
        local message=good and "PHOTO SAVED" or "PHOTO SAVE FAILED"
        if good and state==shot.owner then audio.play(state,"saved",gameplay():GetRealTimeSeconds(state.pc)) end
        updateLabels(state,message)
        if state.studio then state.studio.notice(message) end
    end
end

local function motionFailed(shot,reason)
    log("Photo capture: "..tostring(reason))
    if pending==shot then
        abortMotion(shot.owner,"PHOTO CAPTURE FAILED",true)
    else
        rawOutput.cancel(shot)
        if state and not pending then photoNotice(shot,"PHOTO SAVE FAILED",gameplay():GetRealTimeSeconds(state.pc)) end
    end
end

local function publishShot(shot,now)
    local outputs={}
    if shot.png then outputs[#outputs+1]={shot.partPath,shot.path,imageFile.png} end
    if shot.keepEXR then outputs[#outputs+1]={shot.exrPartPath,shot.exrPath,imageFile.exr} end
    if shot.dng then outputs[#outputs+1]={shot.dngPartPath,shot.dngPath,imageFile.dng} end
    for _,output in ipairs(outputs) do
        local w,h=output[3](output[1])
        if not w and shot.recovered then
            w,h=output[3](output[2]);output.complete=w==shot.width and h==shot.height
        end
        assert(w==shot.width and h==shot.height,"Invalid photo output")
    end
    if shot.dng and not shot.keepEXR then
        local file=io.open(shot.exrPartPath,"rb")
        if file then file:close();assert(os.remove(shot.exrPartPath),"Cannot finish temporary HDR cleanup") end
    end
    local published={}
    for _,output in ipairs(outputs) do
        if not output.complete then
            local ok,err=os.rename(output[1],output[2])
            if not ok then
                for _,path in ipairs(published) do os.remove(path) end
                error(err)
            end
            published[#published+1]=output[2]
        end
    end
    local metadata=io.open(shot.base..".json","wb")
    if metadata then
        metadata:write(string.format('{"build":"%s","width":%d,"height":%d,"focalLengthMm":%d,"iso":%d,"aperture":%.3f,"shutterSeconds":%.9f,"film":"%s","formats":"%s","hdr":"linear HDR, no film simulation or grain","method":"%s"}\n',
            cameraVersion,shot.width,shot.height,shot.focalLength,shot.iso,shot.aperture,shot.shutterSeconds,
            shot.film,shot.formatName,shot.method))
        metadata:close()
    end
    releaseMotion(shot)
    log(string.format("Full-frame render %dx%d, %d samples, %s",shot.width,shot.height,shot.samples,shot.formatName))
    shot.saved=true
    finishShot(shot)
end

local function tickMotion(shot,now)
    local active=shot.owner
    local ok,reason=pcall(function()
        if shot.saved then
            finishShot(shot)
            return
        end
        if shot.convertingDNG then
            local status,value=rawOutput.status(shot)
            if status=="error" then error("DNG conversion: "..tostring(value)) end
            if status=="done" then publishShot(shot,now) end
            return
        end
        if not shot.actor and not shot.exportStarted then
            motion.start(shot,shot.rect)
            shot.warmFrames=shot.duration>0 and 4 or 2
            return
        end
        if shot.warmFrames then
            motion.warmup(shot,shot.warmFrames==1)
            shot.warmFrames=shot.warmFrames-1
            if shot.warmFrames>0 then return end
            shot.warmFrames=nil;shot.startedAt=now;shot.accumulated=0
            if shot.flash then active.ui.playEffect("flash",now) end
            if shot.duration>0 then
                audio.play(active,"shutter",now,shot.duration)
                return
            end
        end
        if not shot.readyToSave and shot.duration>0 then
            local done,remaining=motion.tick(shot,now)
            if not done then
                active.ui.setNotice(string.format("EXPOSING  %.1f s",remaining),now)
                return
            end
        end
        if not shot.readyToSave then
            motion.resolve(shot)
            shot.readyToSave=true
            if not shot.flash or shot.duration>0 then active.ui.playEffect("shutter",now) end
            active.ui.setNotice("SAVING "..shot.formatName,now)
            return
        end
        if not shot.exportStarted then
            shot.exportStarted=os.time()
            motion.save(shot)
            return
        end
        -- Files can be visible while the encoder is still writing. Require
        -- a complete image before renaming it or starting a DNG conversion.
        if shot.png and not shot.pngDone then
            local w,h=imageFile.png(shot.partPath)
            shot.pngDone=w==shot.width and h==shot.height
        end
        if shot.exr and not shot.exrDone then
            local w,h=imageFile.exr(shot.exrPartPath)
            shot.exrDone=w==shot.width and h==shot.height
        end
        if (shot.png and not shot.pngDone) or (shot.exr and not shot.exrDone) then
            assert(os.time()-shot.exportStarted<30,"Photo encoder did not produce a complete image")
            return
        end
        if shot.dng then
            -- Return gameplay to its original video state before the external conversion.
            releaseMotion(shot)
            rawOutput.begin(shot);shot.convertingDNG=true
            if pending==shot then pending=nil end
            photoNotice(shot,"PHOTO QUEUED",now)
        else
            publishShot(shot,now)
        end
    end)
    if not ok then motionFailed(shot,reason) end
end

local function shutter()
    local active = state
    if active and active.placing then
        local message=subjects.place(active,settings)
        updateLabels(active,message)
        if message=="SUBJECT PLACED" then audio.play(active,"place",gameplay():GetRealTimeSeconds(active.pc)) end
        return
    end
    if not active or not active.raised or gameplay():IsGamePaused(active.pc) then return end
    if pending then
        updateLabels(active,"CAPTURING PHOTO")
        return
    end
    if captureConfig.outputs[captureConfig.format].dng and rawOutput.full() then
        updateLabels(active,"SAVE QUEUE FULL  8 PHOTOS");return
    end
    local now = gameplay():GetRealTimeSeconds(active.pc)
    if now < active.readyAt or not viewmodel.ready(active) then
        updateLabels(active,"CAMERA READYING")
        return
    end
    optics.releaseCarry(active)
    local current = gate(active.pc, active.portrait)
    if current.width ~= active.rect.width or current.height ~= active.rect.height then
        rebuildOverlay(active, current)
        return
    end
    if not photos.prepare() then updateLabels(active,"PHOTO FOLDER IS NOT WRITABLE"); return end
    local dir=photoDirectory()
    local base
    repeat
        shotNumber=shotNumber+1
        base=string.format("%sVHOLUME_%s_%03d_%dmm_%s_ISO%d_%dx%d",dir,
            os.date("%Y%m%d_%H%M%S"),shotNumber,lenses[lensIndex],
            film.stocks[active.stock][2]:gsub("%-%d+$",""),active.exposure.iso,current.columns,current.rows)
        local exists=false
        for _,suffix in ipairs({".png",".exr",".dng",".part.png",".part.exr",".part.dng",".part.dng.writing",".json"}) do
            local file=io.open(base..suffix,"rb")
            if file then file:close();exists=true end
        end
        if not exists then break end
    until false
    local width,height=captureConfig.dimensions(current)
    local output=captureConfig.outputs[captureConfig.format]
    local shot={base=base,path=base..".png",partPath=base..".part.png",
        exrPath=base..".exr",exrPartPath=base..".part.exr",width=width,height=height,
        owner=active,rect=current,png=output.png==true,exr=output.exr==true or output.dng==true,
        keepEXR=output.exr==true,dng=output.dng==true,dngPath=base..".dng",dngPartPath=base..".part.dng",
        formatName=captureConfig.formats[captureConfig.format],exposureMode=exposure.mode,captured=os.date("%Y:%m:%d %H:%M:%S"),
        duration=exposure.mode~=1 and active.exposure.speed<=15 and 1/active.exposure.speed or 0,
        focalLength=lenses[lensIndex],iso=active.exposure.iso,
        aperture=active.exposure.aperture,shutterSeconds=1/active.exposure.speed,
        flash=exposure.flash,
        film=film.stocks[active.stock][1],method="Game resolution"}
    pending=shot
    if shot.duration==0 then audio.play(active,"shutter",now) end
    active.ui.pulseControl("shoot",now)
    active.ui.setNotice("PREPARING PHOTO",now)

end

local function guarded(action)
    local ok, err = pcall(action)
    if not ok then
        if err ~= lastError then log(err) end
        lastError = err
        local restored, recovery = pcall(stow)
        if not restored then log("Photo cleanup: " .. tostring(recovery)) end
    end
end

local function binding(id, action)
    return { id=id, action=action }
end

local equipBindings = { binding("equip") }
local studioKey = binding("studio")
local placementKey = binding("placeStart")
local tabKey = {}
local studioInputs = {
    left=binding("menuLeft"), right=binding("menuRight"), up=binding("menuNext"), down=binding("menuPrev"),
    select=binding("menuSelect"), finder=binding("finder"),
    click={}, enter={},
    portrait=binding("frame"), lensPrev=binding("lensPrev"), lensNext=binding("lensNext"),
}
local function undoSubject()
    if subjects.undo(state) then
        updateLabels(state,"SUBJECT REMOVED")
        audio.play(state,"undo",gameplay():GetRealTimeSeconds(state.pc))
    end
end
local function rotateSubject(step)
    if state.placing and step~=0 then
        subjects.rotate(state,step)
        audio.play(state,"rotate",gameplay():GetRealTimeSeconds(state.pc))
    end
end
local function cyclePose()
    if state.placing then
        settings.pose = settings.pose % #subjects.poses + 1
        state.subjectCheckAt = 0
        updateLabels(state)
        audio.play(state,"pose",gameplay():GetRealTimeSeconds(state.pc))
    end
end
local placementBindings = {
    binding("placeUndo",undoSubject),
    binding("placeLeft",function() rotateSubject(-1) end),
    binding("placeRight",function() rotateSubject(1) end),
    binding("placePose",cyclePose),
}
local function toggleFlash()
    local active=state
    if not active or pending or not active.exposure then return end
    exposure.flash=not exposure.flash
    active.exposure.flash=exposure.flash
    if active.raised and active.ui.setFlash then active.ui.setFlash(exposure.flash)
    elseif not active.studio then updateLabels(active) end
    local saved=binds.persist()
    if active.studio then
        refreshStudio(active)
        if not saved then active.studio.notice("Could not save flash setting.") end
    else
        local now=gameplay():GetRealTimeSeconds(active.pc)
        audio.play(active,"select",now)
        active.ui.setNotice(saved and (exposure.flash and "FLASH ON" or "FLASH OFF")
            or "COULD NOT SAVE FLASH SETTING",now)
    end
end

local cameraBindings = {
    binding("finder", raiseOrLower),
    binding("shoot", shutter),
    binding("af", function() adjustOptics("af") end),
    binding("lensPrev", function() changeLens(-1) end),
    binding("lensNext", function() changeLens(1) end),
    binding("walk", toggleWalk),
    binding("frame", toggleFrame),
    binding("flashKey", toggleFlash),
    binding("dof", function() adjustOptics("dof") end),
    binding("mode", function() adjustOptics("mode") end),
    binding("apertureDown", function() adjustOptics("aperture", -1) end),
    binding("apertureUp", function() adjustOptics("aperture", 1) end),
}

local function justPressed(input, pc)
    local pressed = valid(pc) and (input.id and binds.pressed(pc,input.id)
        or input.key and call("/Script/Engine.PlayerController:WasInputKeyJustPressed", pc, input.key)) or false
    local edge = pressed and not input.pressed
    input.pressed = pressed
    return edge
end

local function closeOptions(active)
    closeStudio(active,true)
    audio.play(active,"close",gameplay():GetRealTimeSeconds(active.pc))
    rebuildOverlay(active,gate(active.pc,active.portrait))
    if active.raised and not active.menuOpen then cameraInput.enable(active.pc) end
    for _, input in ipairs(cameraBindings) do justPressed(input,active.pc) end
    for _, input in ipairs(placementBindings) do justPressed(input,active.pc) end
end

local function openViewfinder(active)
    closeOptions(active)
    if not active.raised then raiseOrLower() end
end

local function startPlacement(active)
    if active.placing then return end
    if active.studio then closeOptions(active) end
    if active.raised then raiseOrLower() end
    subjects.start(active)
    updateLabels(active)
    audio.play(active,"start",gameplay():GetRealTimeSeconds(active.pc))
end

local function cancelKeyCapture(active)
    active.keyCapture, active.keyNotice, active.keyReset = nil,nil,nil
end

local function changeKeyPage(active, page)
    local switching = page and active.keyPage and page~=active.keyPage
    if page and page==active.keyPage then return end
    active.keyPage = page
    cancelKeyCapture(active)
    buildOptions(active,active.studioRect)
    if page then
        active.studio.focus("bindKey",binds.groups[page][2][1])
        if switching then audio.play(active,"tab",gameplay():GetRealTimeSeconds(active.pc)) end
    else
        active.studio.focus("keybinds")
    end
end

local function studioExposure(active, target, pressed)
    if target and target.action == "exposureBack" or pad.pressed.b then
        active.exposurePage = nil
        buildOptions(active,active.studioRect)
        active.studio.focus("exposureOpen",nil,exposureCard)
        return
    end
    if pressed.up or pressed.down then
        active.studio.moveExposureFocus(pressed.up and -1 or 1)
        return
    end
    local step = target and target.step
    local item = target and target.action
    if not target and (pressed.left or pressed.right) then
        local focused = active.studio.focused()
        item = focused and focused.action
        step = pressed.right and 1 or -1
    end
    if pending or not item then return end
    local previousMode, previousAuto = exposure.mode, exposure.auto
    if item == "exposureMode" then
        exposure.mode = target and target.step or ((exposure.mode-1+(step or 1))%#exposure.modes+1)
        active.studio.focus("exposureMode",exposure.mode)
    elseif item == "auto" then
        if target then exposure.auto = not exposure.auto else exposure.auto = (step or 1)>0 end
    elseif item == "minISO" or item == "maxISO" or item == "minShutter" then
        if not exposure.step(item,step) then return end
    else
        return
    end
    updateExposure(active,true)
    if item=="exposureMode" and previousMode~=exposure.mode then
        audio.play(active,"exposure",gameplay():GetRealTimeSeconds(active.pc))
    elseif item=="auto" and previousAuto~=exposure.auto then
        audio.play(active,"autoiso",gameplay():GetRealTimeSeconds(active.pc))
    end
    refreshStudio(active)
    if item ~= "exposureMode" and not binds.persist() then
        active.studio.notice("Could not save exposure settings.")
    end
end

local function keybindTick(active, now, target)
    if active.keyCapture then
        if target and target.action == "bindBack" then
            cancelKeyCapture(active)
        elseif now >= active.keyReady then
            local name = binds.capture(active.pc)
            if not name then return end
            local id = active.keyCapture
            local ok, reason = binds.assign(id,name)
            if ok then
                cancelKeyCapture(active)
                active.studio.focus("bindKey",id)
                active.keyNotice = binds.action(id).." set to "..binds.label(id).."."
            else
                active.keyNotice = reason
            end
        else
            return
        end
    elseif target then
        if target.action == "bindBack" or target.action == "bindPage" then
            changeKeyPage(active,target.step)
            return
        elseif target.action == "bindReset" then
            if active.keyReset then
                active.keyReset = nil
                active.keyNotice = binds.reset() and "Defaults restored." or "Could not save keybinds."
            else
                active.keyReset = true
                active.keyNotice = "Confirm to restore all Photo Mode keybinds."
            end
        elseif target.action == "bindKey" then
            active.keyCapture = target.step
            active.keyReady = now + .12
            active.keyNotice, active.keyReset = nil,nil
        end
    else
        return
    end
    refreshStudio(active)
end

local function studioOutput(active,target,pressed)
    if (target and target.action=="outputBack") or pad.pressed.b then
        local focus=active.playback and "playback" or "outputOpen"
        if active.playback then active.playback.close() end
        active.playback=nil
        active.outputPage=nil
        buildOptions(active,active.studioRect)
        active.studio.focus(focus,nil,1)
        return
    end
    if pressed.up or pressed.down then
        active.studio.moveOutputFocus(pressed.up and -1 or 1)
        return
    end
    local direction=target and target.step
    local focused=target or active.studio.focused()
    if not target and (pressed.left or pressed.right) then direction=pressed.right and 1 or -1 end
    if focused and focused.action=="captureStep" and direction then
        if pending then active.studio.notice("Wait for the photo to finish.");return end
        local ok=captureConfig.step(focused.card,direction)
        refreshStudio(active)
        if not ok then active.studio.notice("Could not save output settings.") end
    end
end

local function switchStudioCard(active, card, now)
    if not card or card==active.studioCard then return false end
    active.studioCard=card
    refreshStudio(active)
    audio.play(active,"tab",now)
    return true
end

local function studioTick(active, now, tab)
    if now >= (active.studioLayoutCheck or 0) then
        active.studioLayoutCheck = now + .25
        local rect = gate(active.pc,active.portrait)
        local previous = active.studioRect
        if rect.width~=previous.width or rect.height~=previous.height or rect.dpi~=previous.dpi then
            buildOptions(active,rect)
        end
    end
    local pressed = {}
    local keyboard
    for name, input in pairs(studioInputs) do
        pressed[name] = justPressed(input,active.pc)
        keyboard = keyboard or pressed[name]
    end
    if keyboard and active.controller then active.controller = false; refreshStudio(active) end
    for _, direction in ipairs({"left","right","up","down"}) do
        pressed[direction] = pressed[direction] or pad.repeating[direction]
    end
    pressed.enter = pressed.enter or pad.pressed.a
    pressed.finder = pressed.finder or pad.pressed.lt
    local layout = object("/Script/UMG.Default__WidgetLayoutLibrary")
    local mouse = layout:GetMousePositionOnViewport(active.pc)
    local moved = active.mouseX and (active.mouseX~=mouse.X or active.mouseY~=mouse.Y)
    active.mouseX,active.mouseY = mouse.X,mouse.Y
    if moved and active.controller and not pad.touched then
        active.controller = false
        active.studio.focus()
        refreshStudio(active)
    end
    local pointerX,pointerY=mouse.X,mouse.Y
    if active.studio.mapPointer then pointerX,pointerY=active.studio.mapPointer(pointerX,pointerY) end
    local target = active.studio.pointer(not active.controller and pointerX,not active.controller and pointerY,pressed.click)
    if active.controller and (pad.pressed.lb or pad.pressed.rb) then tab = pad.pressed.lb==true end
    if tab ~= nil then
        active.studio.tab(tab)
        local focused = active.studio.focused()
        if not focused then return end
        if type(focused.card)~="number" or not switchStudioCard(active,focused.card,now) then
            audio.play(active,"navigate",now)
        end
        if active.keyReset and focused.action ~= "bindReset" then
            active.keyReset,active.keyNotice = nil,nil
            refreshStudio(active)
        end
        return
    end
    local focused = active.studio.focused()
    if not pressed.click and pressed.enter then target = focused end
    -- A specific camera action takes precedence over generic menu feedback.
    local switching=not active.exposurePage and not active.outputPage and not active.playback
        and ((target and (target.action=="card" or target.action=="bindPage"))
            or (not target and (pressed.left or pressed.right)))
    if not switching and not active.keyCapture and not pressed.finder and not pad.pressed.b then
        if target and (pressed.enter or pressed.select or pressed.click) then
            audio.play(active,"select",now)
        elseif pressed.left or pressed.right or pressed.up or pressed.down then
            audio.play(active,"navigate",now)
        end
    end
    if pressed.finder and not active.keyCapture then
        openViewfinder(active)
        return
    end
    if active.keyPage then
        if pad.pressed.b then
            if active.keyCapture then
                cancelKeyCapture(active)
                refreshStudio(active)
            else
                changeKeyPage(active,nil)
            end
            return
        end
        if not active.keyCapture and not target then
            if pressed.left or pressed.right then
                local direction = pressed.right and 1 or -1
                changeKeyPage(active,(active.keyPage-1+direction)%#binds.groups+1)
                return
            elseif pressed.up or pressed.down then
                local group = binds.groups[active.keyPage]
                local index
                if focused and focused.action == "bindKey" then
                    for i=2,#group do
                        if group[i][1] == focused.step then index = i end
                    end
                end
                local nextRow = index and ((index-2+(pressed.up and -1 or 1))%(#group-1)+2)
                    or (pressed.up and #group or 2)
                active.studio.focus("bindKey",group[nextRow][1])
                active.keyReset,active.keyNotice = nil,nil
                refreshStudio(active)
                return
            end
        end
        keybindTick(active,now,target)
        return
    end
    if target and target.action == "keybinds" then
        changeKeyPage(active,1)
        return
    end
    if target and target.action == "close" then
        closeOptions(active)
        return
    end
    if target and target.action == "finder" then
        openViewfinder(active)
        return
    end
    if active.playback then
        local page=active.playback
        if pad.pressed.b or (target and target.action=="playbackBack") then
            studioOutput(active,{action="outputBack"},{})
            return
        end
        local direction=target and target.action=="browse" and target.step
            or pressed.left and -1 or pressed.right and 1
        if direction and page.files and #page.files>0 then
            page.index=math.max(1,math.min(#page.files,page.index+direction))
        end
        active.studio.tick(now)
        return
    end
    if target and target.action=="playback" then
        active.playback=photos.playback()
        buildOptions(active,active.studioRect)
        active.studio.focus("browse",1)
        return
    end
    if active.exposurePage then
        studioExposure(active,target,pressed)
        return
    end
    if active.outputPage then
        studioOutput(active,target,pressed)
        return
    end
    if target and target.action=="outputOpen" then
        active.outputPage=true
        buildOptions(active,active.studioRect)
        active.studio.focus("captureStep",-1,"format")
        return
    end
    if target and target.action=="openPhotos" then
        active.studioCard=1
        openPhotos(active)
        return
    end
    if pad.pressed.b then closeOptions(active); return end
    if target and target.action == "flash" then
        toggleFlash()
        return
    end
    if target and target.action == "dofBoost" then
        if pending then active.studio.notice("Wait for the photo to finish saving."); return end
        active.studioCard = lensCard
        exposure.step("dofBoost",target.step)
        updateExposure(active,true)
        refreshStudio(active)
        if not binds.persist() then active.studio.notice("Could not save DOF multiplier.") end
        return
    end
    if target and target.action == "aimScaling" then
        active.studioCard = lensCard
        local saved = binds.setAimScaling(not binds.aimScaling())
        refreshStudio(active)
        if not saved then active.studio.notice("Could not save sensitivity scaling.") end
        return
    end
    if target and (target.action == "choosePhotos" or target.action == "resetPhotos") then
        active.studioCard = 1
        local message = target.action == "choosePhotos" and photos.choose() or photos.reset()
        refreshStudio(active)
        active.studio.notice(message)
        return
    end
    local lensStep = pressed.lensPrev and -1 or pressed.lensNext and 1
    if lensStep then
        active.studioCard = lensCard
        changeLens(lensStep)
        refreshStudio(active)
        return
    end
    if target and target.action == "reticle" then
        settings.reticle = (settings.reticle - 1 + target.step) % #reticles + 1
        active.studioCard = frameCard
        refreshStudio(active)
        return
    end
    if target and target.action == "grid" then
        exposure.grid = not exposure.grid
        active.studioCard = frameCard
        refreshStudio(active)
        if not binds.persist() then active.studio.notice("Could not save grid setting.") end
        return
    end
    local nextCard = target and target.card
    if not nextCard and (pressed.left or pressed.right) then
        nextCard = (active.studioCard - 1 + (pressed.right and 1 or -1)) % #studioCards + 1
        active.studio.focus()
    end
    switchStudioCard(active,nextCard,now)
    local step = pressed.up and 1 or (pressed.down and -1 or 0)
    local select = pressed.select or pressed.enter
    local portrait = pressed.portrait
    if target then
        if target.action == "step" then step = target.step end
        select = target.action == "select"
        portrait = target.action == "portrait"
    end
    local card = studioCards[active.studioCard]
    if card=="about" and active.studio.pageCredits then
        if target and target.action=="credits" then step=target.step
        elseif select then step=1 end
        if step~=0 then active.studio.pageCredits(step) end
    end
    if (select and card == "exposure") or (target and target.action == "exposureOpen") then
        active.exposurePage = true
        buildOptions(active,active.studioRect)
        active.studio.focus("exposureMode",exposure.mode)
        return
    end
    if step ~= 0 or (select and (card == "lens" or card == "film" or card == "frame")) then
        if step == 0 then step = 1 end
        if card == "lens" then
            changeLens(step)
        elseif card == "film" then
            changeFilm(active,step)
        elseif card == "frame" then
            changeRatio(active,step)
        elseif card == "subjects" then
            settings.pose = (settings.pose - 1 + step) % #subjects.poses + 1
        end
        refreshStudio(active)
    end
    if portrait then
        active.studioCard = frameCard
        refreshStudio(active)
        if toggleFrame() then refreshStudio(active) end
    end
    if select and card == "photos" then
        active.outputPage=true
        buildOptions(active,active.studioRect)
        active.studio.focus("captureStep",-1,"format")
    end
    if select and card == "subjects" then
        startPlacement(active)
        return
    end
    active.studio.tick(now)
end

local function setInputDevice(active, controller)
    if (active.controller == true) == controller then return end
    active.controller = controller
    if active.studio then refreshStudio(active)
    else rebuildOverlay(active,active.rect,true) end
end

local function mouseDial(active)
    local dial = binds.dial
    if not dial then return end
    local wheel = binds.wheel
    if wheel == 0 or pending then return end
    local step = math.min(8, math.max(1, math.floor(math.abs(wheel)+.5))) * (wheel > 0 and 1 or -1)
    if dial == "lens" then changeLens(step)
    elseif dial == "ratio" then changeRatio(active,step)
    elseif dial == "film" then changeFilm(active,step)
    else adjustExposure(active,dial,step) end
end

local function controllerTick(active, now)
    local key, held, repeatKey = pad.pressed, pad.held, pad.repeating
    local horizontal = (repeatKey.right and 1 or 0) - (repeatKey.left and 1 or 0)
    local vertical = (repeatKey.up and 1 or 0) - (repeatKey.down and 1 or 0)
    if key.lt then raiseOrLower(); return end
    if active.placing then
        if key.rt then shutter() end
        if horizontal ~= 0 then rotateSubject(horizontal) end
        if key.up then cyclePose() end
        if key.x then undoSubject() end
        return
    end
    if key.rt then shutter(); return end
    if key.walk then toggleWalk() end
    local layer = pad.layer()
    if layer == "exposure" and active.raised then
        if horizontal ~= 0 then
            adjustExposure(active,"shutter",horizontal)
        end
        if vertical ~= 0 then
            adjustExposure(active,"aperture",vertical)
        end
    elseif layer == "focus" then
        if active.raised and key.b and not pending and exposure.mode ~= 1 then
            exposure.auto = not exposure.auto
            updateExposure(active,true)
            audio.play(active,"autoiso",now)
            local saved = binds.persist()
            updateLabels(active,saved and (exposure.auto and "AUTO ISO ON" or "AUTO ISO OFF") or "COULD NOT SAVE AUTO ISO")
        end
        if key.x then changeFilm(active,1) end
        if key.y then toggleFrame() end
        if active.raised and vertical ~= 0 then adjustExposure(active,"iso",vertical) end
        if horizontal ~= 0 then return optics.moveFocus(active,horizontal,held.a,now) end
    elseif not layer then
        if horizontal ~= 0 and (key.left or key.right) then changeLens(horizontal) end
        if key.down then changeRatio(active,1) end
        if key.up then adjustExposure(active,"mode",1) end
        if key.a then adjustOptics("af") end
        if key.b then adjustOptics("dof") end
        if key.x then adjustOptics("mode") end
    end
end

local function updateDialHint(active)
    if not active.raised then return end
    local layer = active.controller and pad.layer()
    if layer == "exposure" then
        active.ui.setDial("shutter","aperture")
    elseif layer == "focus" then
        active.ui.setDial("iso",pad.held.a and "fine" or "focus")
    elseif not active.controller and binds.dial then
        active.ui.setDial(binds.dial)
    else
        active.ui.setDial()
    end
end

local function stockMenuOpen(pc)
    if not valid(pc) then return false end
    if gameplay():IsGamePaused(pc) then return true end
    local lib = object("/Script/Angelscript.Default__Module_UI_MenuFlowSubsystemStatics")
    local flow = lib:GetMenuFlowSubsystem(pc)
    if valid(flow) then
        local current = flow:GetCurrentWidget()
        if valid(current) and current:GetClass():GetFName():ToString() ~= "Widget_GameplayUI_C" then return true end
        if valid(flow:GetCurrentPopup()) then return true end
    end
    -- Studio shows its own cursor. Outside Studio, other stock interfaces can own it.
    return (not state or not state.studio) and pc.bShowMouseCursor == true
end

local function loadPhotoSettings(saved)
    photos.load(saved)
    captureConfig.load(saved)
    rawOutput.load(saved)
end

-- Prime the media backend on the first available controller, including
-- the title screen. Keep polling input while the silent open completes.
local mediaDeadline
local mediaPrimed=false
local function pollCameraWarmup(pc)
    if not mediaPrimed and valid(pc) then
        mediaPrimed=true
        if audio.prepare(pc) then mediaDeadline=os.clock()+.06 end
    elseif mediaDeadline and os.clock()>=mediaDeadline then
        mediaDeadline=nil
        audio.finishPreparation()
    end
    if not mediaDeadline and warmIndex and (not state or state.assembling) then warmCamera(pc) end
end

local function pollPhotoJobs(pc)
    local busy=rawOutput.busy()
    if busy or photoSaving(pending) then
        local now=valid(pc) and gameplay():GetRealTimeSeconds(pc) or 0
        if busy then
            rawOutput.poll()
            for _,shot in ipairs(rawOutput.shots()) do tickMotion(shot,now) end
        end
        if photoSaving(pending) then tickMotion(pending,now) end
    end
    if state then
        local count=rawOutput.count();local label=""
        local first=count>0 and rawOutput.shots()[1]
        if first then
            local status,progress=rawOutput.status(first)
            label=string.format("SAVING DNG  %d%%  /  %d IN QUEUE",status=="queued" and 0 or tonumber(progress) or 0,count)
        end
        if state.ui and state.ui.setSaveStatus then state.ui.setSaveStatus(label) end
        if state.studio and state.studio.setSaveStatus then state.studio.setSaveStatus(label) end
    end
    return photos.poll()
end

-- Module factories also parse nested Lua files. Run one stage per tick on
-- the game thread, dropping all closures once initialization completes.

local startupFiles={}
local startup = {
    function()
        exposure = dofile(scriptPath .. "exposure.lua")
        binds = dofile(scriptPath .. "bindings.lua")(ue, log, exposure)
    end,
    function() pad = dofile(scriptPath .. "gamepad.lua")(ue, binds) end,
    -- A cold finder import includes six other scripts. Split those
    -- reads across ticks so they do not compete with each other.
    function() startupFiles.controls=dofile(scriptPath.."controls.lua") end,
    function() startupFiles.animation=dofile(scriptPath.."animation.lua") end,
    function() startupFiles.hud=dofile(scriptPath.."finder_hud.lua") end,
    function() startupFiles.lcd=dofile(scriptPath.."camera_lcd.lua") end,
    function() startupFiles.canvas=dofile(scriptPath.."lcd_canvas.lua") end,
    function()
        buildFinder=assert(loadfile(scriptPath.."finder.lua"))(startupFiles)
        startupFiles=nil
    end,
    function() finderLayout = dofile(scriptPath .. "finder_layout.lua") end,
    function() buildStudio = dofile(scriptPath .. "studio_ui.lua") end,
    function() film = dofile(scriptPath .. "film.lua") end,
    function() photos = dofile(scriptPath .. "photo_folder.lua")(scriptPath) end,
    function() captureConfig = dofile(scriptPath .. "capture_settings.lua")() end,
    function() imageFile = dofile(scriptPath .. "image_file.lua") end,
    function() rawOutput = dofile(scriptPath .. "dng.lua")(scriptPath, function(message) print("[VHOLUME DNG] "..tostring(message).."\n") end) end,
    function() cameraInput = dofile(scriptPath .. "camera_input.lua")(ue,binds) end,
    function() audio = dofile(scriptPath .. "audio.lua")(ue, assetPath, log) end,
    function() optics = dofile(scriptPath .. "optics.lua")(ue, system, cameraPose, updateFocusLabels, binds, exposure) end,
    function() subjects = dofile(scriptPath .. "subjects.lua")(ue, system, cameraPose, log) end,
    function() meter = dofile(scriptPath .. "meter.lua")(ue, cameraPose, log, exposure.sceneCalibrationEV) end,
    function() motion = dofile(scriptPath .. "motion.lua")(ue, cameraPose) end,
    function() startupFiles={hands=dofile(scriptPath.."hands.lua")} end,
    function() startupFiles.carry=dofile(scriptPath.."carry_motion.lua") end,
    function() startupFiles.screen=dofile(scriptPath.."studio_screen.lua") end,
    function() startupFiles.live=dofile(scriptPath.."live_finder.lua") end,
    function()
        viewmodel = dofile(scriptPath .. "viewmodel.lua")(ue, cameraPose, log, startupFiles)
        startupFiles=nil
    end,
    function()
        tabKey.key=binds.raw("Tab")
        studioInputs.click.key=binds.raw("LeftMouseButton")
        studioInputs.enter.key=binds.raw("Enter")
        log("Photo Camera "..cameraVersion.." ready. Press 5 for camera mode or 6 for Camera Settings.")
    end,
}
local earlyAction, earlyBindingsLoaded
local function readEarlyInput()
    -- Queue intent only. Never retain a player or input object across travel.
    local pc=localPlayer()
    if not valid(pc) then return end
    if not earlyBindingsLoaded then
        binds.load(system():GetProjectSavedDirectory():ToString())
        earlyBindingsLoaded=true
    end
    local key=justPressed(equipBindings[1],pc)
    local options=justPressed(studioKey,pc)
    if pad then pad.poll(pc,gameplay():GetRealTimeSeconds(pc)) end
    local controller=pad and (pad.pressed.view or pad.pressed.y)
    if (key or options or controller) and not stockMenuOpen(pc) then
        if earlyAction then earlyAction=nil
        else earlyAction=key and "camera" or options and "settings" or "controller" end
    end
end

local function cameraShortcuts(pc)
    local toggle, padEquip = pad.pressed.view, pad.pressed.view
    for _, input in ipairs(equipBindings) do
        if justPressed(input, pc) then toggle, padEquip = true, false end
    end
    local keyboardOptions = justPressed(studioKey,pc)
    local options = keyboardOptions or (pad.pressed.y and (state and state.studio or not pad.layer()))
    if earlyAction then
        if not toggle and not options then
            padEquip = earlyAction=="controller"
            toggle = padEquip or earlyAction=="camera"
            keyboardOptions = earlyAction=="settings"
            options = keyboardOptions
        end
        earlyAction=nil
    end
    return toggle,padEquip,keyboardOptions,options
end

local function pollFrame(pc)
    if not bindingsLoaded and valid(pc) then
        local saved = system():GetProjectSavedDirectory():ToString()
        binds.load(saved)
        loadPhotoSettings(saved)
        bindingsLoaded = true
    end
    if bindingsLoaded then
        pollCameraWarmup(pc)
        local message = pollPhotoJobs(pc)
        if message then
            if state and state.studio then refreshStudio(state); state.studio.notice(message)
            else log(message) end
        end
    end
    local now = valid(pc) and gameplay():GetRealTimeSeconds(pc) or 0
    pad.poll(valid(pc) and pc or nil,now)
    if valid(pc) then
        binds.beginFrame(pc,state and state.raised and not state.studio and not state.menuOpen and not state.placing)
    end
    return now
end

local function tick()
    if startup then
        if startup.failed then return end
        local ok,err=pcall(table.remove(startup,1))
        if not ok then
            if audio then audio.finishPreparation() end
            log("Camera initialization failed: "..tostring(err))
            startup={failed=true}
            return
        end
        -- An input failure while the controller is spawning must not
        -- disable the camera. Normal polling retries after initialization.
        guarded(readEarlyInput)
        if #startup==0 then startup=nil end
        return
    end
    guarded(function()
        local pc = localPlayer()
        local now=pollFrame(pc)
        local toggle,padEquip,keyboardOptions,options = cameraShortcuts(pc)
        if not state and not toggle and not options then return end
        local menuOpen = stockMenuOpen(pc)
        if not state and menuOpen then return end

        local pawn = valid(pc) and gameplay():GetPlayerPawn(pc, 0) or nil
        if state and (address(pc) ~= address(state.pc) or address(pawn) ~= address(state.pawn)) then
            stow()
            return
        end
        if state and state.studio and not state.raised and state.preparedHud and state.preparedHud.work then
            advanceHud(state)
        end
        if state and state.assembling then
            if toggle or menuOpen then stow(); return end
            if options then state.openSettings = not state.openSettings end
            if justPressed(cameraBindings[1],pc) or pad.pressed.lt then state.openFinder = not state.openFinder end
            advanceEquip(state)
            return
        end
        if state and (state.openSettings or state.openFinder) then
            -- Only a finder press buffered during construction takes this
            -- path. Start the visible camera motion and its first live feed
            -- before asking UMG to build the full-screen finder.
            if state.openFinder and not state.openSettings and not (toggle or menuOpen or options)
                    and state.viewmodel and not state.viewmodel.visible and not pending
                    and state.presentationMotion and now-state.presentationMotion.time<.05 then
                if justPressed(cameraBindings[1],pc) or pad.pressed.lt then state.openFinder=nil end
                state.tickCameraBody(state,now,false)
                return
            end
            local settingsWanted=state.openSettings
            state.openSettings,state.openFinder=nil,nil
            if not toggle and not menuOpen and not options then
                if settingsWanted then showStudio(state) else raiseOrLower() end
                return
            end
        end
        if state and state.stowAt and now >= state.stowAt then
            stow()
            return
        end
        local place = justPressed(placementKey,pc)
        if menuOpen and state then abortMotion(state,"EXPOSURE CANCELLED") end
        if state and menuOpen ~= state.menuOpen then
            state.menuOpen = menuOpen
            if menuOpen then cameraInput.disable()
            elseif state.raised and not state.studio then cameraInput.enable(pc) end
            updateLookScales(state)
            state.ui.visible(not state.studio and not menuOpen)
            if state.studio then
                state.studio.visible(not menuOpen)
                if menuOpen then
                    if state.keyPage then
                        cancelKeyCapture(state)
                        refreshStudio(state)
                    end
                    setStudioInput(state,false)
                    -- Leave cursor and input mode changes to the stock menu.
                    state.studioCursor = false
                else
                    setStudioInput(state,true)
                    setStudioCursor(state,true)
                end
            end
            if not menuOpen then
                -- A click that closes the menu must not fire the shutter.
                for _, input in ipairs(cameraBindings) do justPressed(input, pc) end
                for _, input in ipairs(placementBindings) do justPressed(input, pc) end
                for _, input in pairs(studioInputs) do justPressed(input, pc) end
                justPressed(tabKey,pc)
                return
            end
        end
        if state then state.tickCameraBody(state,now,pending~=nil and not photoSaving(pending)) end
        if menuOpen then return end
        if state and state.stowAt then
            state.ui.tickEffects(now)
            return
        end
        if pending and pending.duration and not photoSaving(pending) then
            local active = pending.owner
            local lower = pad.pressed.lt
            for _,input in ipairs(cameraBindings) do
                if justPressed(input,pc) and input.id == "finder" then lower = true end
            end
            if toggle or lower then
                abortMotion(active)
                if toggle then requestStow() else raiseOrLower() end
                updateLabels(active,"EXPOSURE CANCELLED")
                return
            end
            updateWalk(active)
            trackCamera(active)
            updateLookScales(active)
            tickMotion(pending,now)
            active.ui.tickEffects(now)
            return
        end
        if state and pad.touched then setInputDevice(state,true) end
        if state and (keyboardOptions or place or (state.raised and (binds.dial or binds.wheel ~= 0))) then
            setInputDevice(state,false)
        end
        local tab = justPressed(tabKey,pc)
        if state and state.studio then
            if options and (state.outputPage or state.playback) then
                studioOutput(state,{action="outputBack"},{})
                return
            end
            if options and state.exposurePage then
                studioExposure(state,{action="exposureBack"},{})
                return
            end
            if options and state.keyPage then
                if state.keyCapture then
                    cancelKeyCapture(state)
                    refreshStudio(state)
                else
                    changeKeyPage(state,nil)
                end
                return
            end
            if state.keyCapture and not toggle then
                studioTick(state,now)
                return
            end
            if tab then
                local backward = binds.shiftDown(pc)
                if backward or binds.tabHint() == "Tab" then
                    studioTick(state,now,backward)
                    return
                end
            end
        end
        if toggle then
            equip(pc, pawn, padEquip, padEquip)
            for _, input in ipairs(cameraBindings) do
                input.pressed = false
                if state then justPressed(input, pc) end
            end
            if state and state.studio and not state.raised and state.preparedHud and state.preparedHud.work then
            advanceHud(state)
        end
        if state and state.assembling then
                state.openSettings = state.openSettings or options
                state.openFinder = cameraBindings[1].pressed or pad.pressed.lt
                advanceEquip(state)
                return
            end
            if padEquip then return end
        end
        if options and not state then
            equip(pc,pawn,not keyboardOptions,true)
            if state then advanceEquip(state) end
            for _, input in pairs(studioInputs) do justPressed(input,pc) end
            return
        end
        local active = state
        if not active then return end
        if active.stowAt then return end
        if options then
            if active.studio then closeOptions(active) else showStudio(active) end
            for _, input in pairs(studioInputs) do justPressed(input,pc) end
            return
        end
        if place and not active.keyPage and not active.placing then
            startPlacement(active)
            return
        end
        if active.studio then
            studioTick(active,now)
            return
        end
        local notice = subjects.update(active,now,settings)
        if notice then updateLabels(active,notice) end
        local placing = active.placing
        for _, input in ipairs(placementBindings) do
            if justPressed(input,pc) and placing then input.action() end
        end
        for _, input in ipairs(cameraBindings) do
            if justPressed(input,pc) and (not placing
                    or input.id == "finder" or (input.id == "shoot" and active.placing)) then
                setInputDevice(active,false)
                input.action()
            end
        end
        local padFocus
        if active.controller then padFocus = controllerTick(active,now) end
        if active.raised then mouseDial(active) end
        updateWalk(active)
        if active.raised then trackCamera(active) end
        tickLens(active, now)
        if active.raised then
            updateLookScales(active)
            if exposure.mode ~= 1 and not pending and not active.lensMotion and meter.tick(active,now) then
                updateExposure(active,false)
            end
            updateDialHint(active)
        end
        local focusInput = optics.tick(active, now)
        if not focusInput then focusInput = padFocus end
        if focusInput then
            if active.lastEffect == "af_lock" then
                active.ui.setNotice(nil,now)
                active.lastEffect = nil
            end
            active.ui.pulseControl(focusInput, now)
            audio.play(active, focusInput=="fine" and "fine" or "focus", now)
        end
        active.ui.tickEffects(now)
        if now >= (active.layoutCheck or 0) then
            active.layoutCheck = now + 0.25
            local nextRect = gate(pc, active.portrait)
            if nextRect.width ~= active.rect.width or nextRect.height ~= active.rect.height
                    or nextRect.portrait ~= active.rect.portrait
                    or nextRect.dpi ~= active.rect.dpi then rebuildOverlay(active, nextRect) end
        end
    end)
end

-- Disk polling can continue across maps, but never touch a target from
-- the departed world. Submit an already resolved frame before teardown.
RegisterLoadMapPreHook(function()
    local shot=pending
    if shot and shot.readyToSave and not shot.renderReleased then
        if not shot.exportStarted then
            shot.exportStarted=os.time()
            local ok,reason=pcall(motion.save,shot)
            if not ok then motionFailed(shot,reason) end
        end
        releaseMotion(shot)
    end
    if state then stow(true) end
    if valid(textures.owner) and valid(textures.pc) then
        pcall(call,'/Script/Engine.ActorComponent:K2_DestroyComponent',textures.owner,textures.pc)
    end
    textures={}
    if audio then audio.finishPreparation() end
    if mediaDeadline then mediaPrimed=false end
    mediaDeadline=nil
    earlyAction=nil
    warmIndex=1
    if viewmodel then viewmodel.cancelPreparation() end
end)

if LoopInGameThreadAfterFrames then
    LoopInGameThreadAfterFrames(1, tick)
else
    LoopInGameThreadWithDelay(1, tick)
end
