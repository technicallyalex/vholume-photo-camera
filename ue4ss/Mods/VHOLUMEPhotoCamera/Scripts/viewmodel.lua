-- A local, non-colliding camera body. All motion uses the game's real-time clock;
-- no timers or hooks retain actors after the camera session is released.
return function(ue, cameraPose, log, preparedFiles)
    local files=preparedFiles or {}
    local directory=assert(debug.getinfo(1,"S").source:match("^@(.+[\\/])"))
    local hands=(files.hands or dofile(directory.."hands.lua"))(ue)
    local operator, uploadMesh
    local shell,flashShell = dofile(directory.."camera_shell.lua")
    local carry=files.carry or dofile(directory..'carry_motion.lua')
    local screen=(files.screen or dofile(directory.."studio_screen.lua"))(ue,cameraPose,log)
    local model = {}
    local actorPath, scenePath = "/Script/Engine.Actor:", "/Script/Engine.SceneComponent:"
    local primitivePath = "/Script/Engine.PrimitiveComponent:"
    local timing = { equip=.46, raise=.36, lower=.30, stow=.38 }
    local zero = { X=0, Y=0, Z=0 }
    local identity = { Rotation={X=0,Y=0,Z=0,W=1}, Translation=zero, Scale3D={X=1,Y=1,Z=1} }
    local colors = {
        metal={R=.49,G=.51,B=.47,A=1}, leather={R=.33,G=.34,B=.31,A=1},
        trim={R=.40,G=.30,B=.16,A=1}, rubber={R=.7,G=.76,B=.69,A=1},glass={R=.015,G=.07,B=.065,A=1},
        edge={R=.105,G=.12,B=.115,A=1},
    }
    -- Short locking foot and central support for the flash housing.
    model.flashParts={
        {"Cube","metal",0,0,5.89,2.1,2.2,.26},
        {"Cylinder","rubber",0,0,6.04,1.9,1.9,.32},
        {"Cube","edge",0,0,6.22,1.52,1.6,.40},
    }
    colors.scaleRed={R=.92,G=.18,B=.065,A=1}
    colors.lamp={R=1,G=.025,B=.008,A=1}
    colors.mint={R=.32,G=.74,B=.49,A=1}
    colors.diffuser={R=.86,G=.87,B=.79,A=1}
    -- Centimeters: X points along the lens, Y across the body, Z up.
    -- Reuse cooked engine primitives; no game assets or existing rigs are patched.
    model.parts = {
        {"Cylinder", "metal",   3,0,-.3,   6.1,6.1,1.2,90},
        {"Cylinder", "rubber", 5,0,-.3,   5.6,5.6,3.2,90},
        {"Cylinder", "edge", 5.19,0,-.3,5.72,5.72,.13,90},
        {"Cylinder", "metal", 5.32,0,-.3,5.76,5.76,.085,90},
        {"Cylinder", "edge", 6.46,0,-.3,5.73,5.73,.16,90},
        {"Cylinder", "trim",    6.7,0,-.3, 5.9,5.9,.25,90},
        {"Cylinder", "rubber", 7,0,-.3,   5.4,5.4,.4,90},
        {"Cylinder", "glass",   7.23,0,-.3,4.7,4.7,.08,90},
        {"Cylinder", "metal", .1,-4.8,4.5, 2.5,2.5,.9},
        {"Cylinder", "edge", .1,-4.8,4.96,2.58,2.58,.095},
        {"Cylinder", "metal", .1,-4.8,5.03,2.28,2.28,.09},
        {"Cylinder", "edge", .1,4.7,4.955,2.57,2.57,.07},
        {"Cylinder", "rubber", .1,4.7,4.5,2.5,2.5,.9},
        {"Cylinder", "trim", .1,4.7,5.1,   1,1,.35},
        -- The shutter is a coaxial button and collar; no floating advance bar.
        {"Cylinder", "trim", .1,4.7,5.0,   1.25,1.25,.14},
        {"Cylinder", "trim", -2.76,5.95,2.1,.8,.8,.18,90},
        {"Cylinder", "metal",-2.76,5.95,.7,.6,.6,.18,90},
        {"Cylinder", "metal",-2.76,5.95,-.5,.6,.6,.18,90},
        {"Cylinder", "rubber",-2.72,5.95,-2.1,1.3,1.3,.28,90},
        {"Cylinder", "trim", -2.878,5.95,-2.1,.22,.22,.045,90},
        -- Repeated narrow bands tie the lens controls to the body finish.
        {"Cylinder", "metal", 3.8,0,-.3,5.8,5.8,.30,90},
        {"Cylinder", "rubber",4.45,0,-.3,5.85,5.85,.60,90},
        {"Cylinder", "metal",-2.64,5.95,2.1,1.1,1.1,.15,90},
        {"Cylinder", "metal",-2.64,5.95,.7,1,1,.23,90},
        {"Cylinder", "metal",-2.64,5.95,-.5,1,1,.23,90},
    }

    local function smooth(t) return t*t*t*(t*(t*6-15)+10) end
    -- Keep the glass in front of the near clip plane. Once the arm has
    -- aligned it with the eye, magnify the whole assembly about the glass.
    -- This is the perspective of moving closer, with the same live texture,
    -- raised bezel and edges passing out of frame in both directions.
    local finder
    local seated=.89
    local function approach(active,body,frame,travel)
        local rect=active.rect
        local endTravel=body.finderAlpha and seated or 1
        local zoom=math.min(1,math.max(0,(travel-.48)/(endTravel-.48)))
        if endTravel==seated then zoom=1-(1-zoom)^2*(1+zoom) end
        local magnification=1
        if travel>0 and rect and body.viewRoot and active.previewAspect then
            local fov=ue.call('/Script/Engine.PlayerCameraManager:GetFOVAngle',active.pc.PlayerCameraManager)
            local glassHalf=finder.halfWidth(active.previewAspect,math.rad(body.turn))
            local tangent=math.tan(math.rad(fov)*.5)
            local target=11.66*tangent*(rect.w/rect.fullWidth)/glassHalf
            -- A long lens narrows the world FOV during the arm movement.
            -- Keep the eyecup from overshooting the photo area on the way in.
            local start=math.min(1,tangent/.48)
            -- The sampled travel already eases at the eye. Ease only the
            -- beginning of the push to preserve time for the visible zoom.
            magnification=start+(target-start)*zoom*zoom*(2-zoom)
        end
        if magnification~=1 or body.magnification then
            local size={X=magnification,Y=magnification,Z=magnification}
            local shift=11.66*(1-magnification)
            ue.call(scenePath..'SetRelativeScale3D',body.root,size)
            if body.armRoot then
                ue.call(scenePath..'SetRelativeScale3D',body.armRoot,size)
                ue.call(scenePath..'K2_SetRelativeLocationAndRotation',body.armRoot,
                    {X=shift,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0},false,ue.discardHit(),true)
            end
            local p=frame.position
            frame.position={X=p.X*magnification+shift,Y=p.Y*magnification,Z=p.Z*magnification}
            body.magnification=magnification~=1 and magnification or nil
        end
        body.zoom=zoom
    end

    local function sample(body, now)
        local move = body.move
        if not move then return body.position end
        local t = math.min(1, math.max(0, (now-move.time)/move.duration))
        if move.reframe then
            -- Back the eye away just far enough to see the rotating bezel.
            -- Keep the optical axis centered and re-use the normal handoff.
            body.position=t==1 and 1 or seated-(seated-.53)*math.sin(math.pi*t)^2
        else
            body.position = move.from + (move.to-move.from)*smooth(t)
        end
        if t == 1 then body.move = nil end
        return body.position
    end

    function model.duration(effect) return timing[effect] or 0 end

    -- Keep the native animated body. Only the limb replaced by our grip
    -- needs a visibility mask. PBO_None leaves the physics body alone.
    local skin='/Script/Engine.SkinnedMeshComponent:'
    local function maskRightArm(pawn,body)
        local mesh=pawn.Mesh
        if not ue.valid(mesh) then return end
        local bone=FName('upperarm_r')
        if ue.call(skin..'GetBoneIndex',mesh,bone)<0 then return end
        if ue.call(skin..'IsBoneHiddenByName',mesh,bone)~=false then return end
        ue.call(skin..'HideBoneByName',mesh,bone,0)
        body.maskedArm=mesh
    end

    -- The parkour component distinguishes wall running from other custom
    -- modes (climbs, slides) and ordinary falling. Project its outward
    -- normal onto the view right axis. Keep the side through a glance along
    -- the normal, when that projection briefly has no meaningful sign.
    local function wallSide(body,yaw)
        local park=body.parkour
        if not ue.valid(park) or not ue.call('/Script/Angelscript.NewParkourMovement:IsWallRunning',park) then
            body.side=nil
            return nil
        end
        local n,a=park.WallrunNormal,math.rad(yaw)
        local right=n.Y*math.cos(a)-n.X*math.sin(a)
        if math.abs(right)>.12 then body.side=right<0 and 1 or -1 end
        return body.side or 0
    end

    -- Use actual slide activity, not the queued input or the generic custom
    -- movement mode. Some maps suppress the sound loop but advance the timer.
    local function sliding(active,body,now,mode)
        local progress=body.parkour and body.parkour.SlideTimePercent
        local previous=body.slideProgress
        body.slideProgress=progress
        if mode==3 or mode==4 or mode==5 then
            body.slideUntil=nil
            return false
        end
        if active.pawn.SlideSoundLoopPlaying==true then return true end
        if type(progress)=="number" and progress>0 and progress<1
                and type(previous)=="number" and progress>previous then
            body.slideUntil=now+.12
        elseif progress==0 or progress==1 then
            body.slideUntil=nil
        end
        return (body.slideUntil or 0)>now
    end

    local function bob(active,body,now)
        local velocity=ue.call(actorPath..'GetVelocity',active.pawn) or zero
        local eye,rotation=cameraPose(active)
        local mode=ue.valid(active.movement) and active.movement.MovementMode or nil
        local side
        if body.parkour then
            local ok,result=pcall(wallSide,body,rotation.Yaw)
            if ok then side=result else body.parkour=nil;log('Wall motion unavailable '..tostring(result)) end
        end
        local slide=false
        if not side then
            local ok,result=pcall(sliding,active,body,now,mode)
            slide=ok and result
        else
            body.slideProgress,body.slideUntil=nil,nil
        end
        body.bob=carry.tick(body.bob,now,velocity,rotation.Yaw,mode==nil or mode==1 or mode==2,side,slide)
        return body.bob,eye,rotation
    end

    function model.release(active)
        local body = active.viewmodel
        active.viewmodel = nil
        local ok,err=true,nil
        if body then
            if ue.valid(body.maskedArm) then
                local restored,why=pcall(ue.call,skin..'UnHideBoneByName',body.maskedArm,FName('upperarm_r'))
                if not restored then log('Could not restore player arm '..tostring(why)) end
            end
            pcall(finder.release,body)
            ok,err=pcall(screen.release,active,body)
        end
        if body and ue.valid(body.actor) then
            ue.call(actorPath.."K2_DestroyActor", body.actor)
        end
        if not ok then error(err) end
    end

    local function configure(mesh)
        ue.call(scenePath.."SetMobility",mesh,2)
        ue.call(primitivePath.."SetCollisionEnabled",mesh,0)
        ue.call(primitivePath.."SetGenerateOverlapEvents",mesh,false)
        ue.call(primitivePath.."SetCastShadow",mesh,false)
        ue.call(primitivePath.."SetOnlyOwnerSee",mesh,true)
        mesh.bVisibleInReflectionCaptures=false
        mesh.bVisibleInRealTimeSkyCaptures=false
        -- Keep the carried prop out of secondary views and indirect lighting.
        -- The player's own mesh and the main view keep their normal settings.
        mesh.bHiddenInSceneCapture=true
        mesh.bAffectDistanceFieldLighting=false
        mesh.bAffectDynamicIndirectLighting=false
        ue.call(primitivePath.."SetVisibleInRayTracing",mesh,false)
    end
    finder=(files.live or dofile(directory.."live_finder.lua"))(ue,configure)

    -- Solve the neutral grip while loading the level. This actor is hidden
    -- from birth, has no collision and is destroyed even if fitting fails.
    local prepared,work=false,nil
    function model.cancelPreparation()
        work=nil
    end
    function model.prepare(pawn)
        if prepared then return true end
        if not operator then
            operator,uploadMesh=dofile(directory..'operator_arm.lua')
            return false
        end
        if work then
            local ok,reason=coroutine.resume(work)
            if not ok then work=nil;error(reason,0) end
            if coroutine.status(work)=='dead' then work=nil;prepared=true end
            return prepared
        end
        local actor=pawn:GetWorld():SpawnActor(ue.object('/Script/Engine.Actor'),{X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0})
        if not ue.valid(actor) then return true end
        local ok,why=pcall(function()
            ue.call(actorPath..'SetActorHiddenInGame',actor,true)
            ue.call(actorPath..'SetActorEnableCollision',actor,false)
            local root=ue.call(actorPath..'AddComponentByClass',actor,ue.object('/Script/Engine.SceneComponent'),false,identity,false)
            local body={actor=actor}
            return hands.create(body,root,configure,true)
        end)
        ue.call(actorPath..'K2_DestroyActor',actor)
        if not ok then error(why,0) end
        -- The solver and binder are pure Lua and retain no world objects.
        local h=why
        work=coroutine.create(function()
            hands.prepare(h)
            coroutine.yield()
            operator(ue,nil,h,nil,nil,true)
        end)
        return false
    end

    local function createShell(active)
        model.cancelPreparation()
        assert(ue.valid(active.pawn) and ue.valid(active.pc) and ue.valid(active.firstPerson),
            "Camera owner unavailable")
        local body = { position=-1, materials={}, glassOnly=false }
        -- Store ownership before construction, so partial failures are cleaned up.
        active.viewmodel = body
        local cube = ue.load("/Engine/BasicShapes/Cube.Cube")
        local cylinder = ue.load("/Engine/BasicShapes/Cylinder.Cylinder")
        local material = ue.load("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial")
        -- Use the cooked mesh-UV shader. The local triplanar parent accepts
        -- parameters but renders the default checker material in this build.
        local textured=ue.load('/Game/Materials/M_DreamUV_BC.M_DreamUV_BC')
        assert(ue.valid(cube) and ue.valid(cylinder) and ue.valid(material) and ue.valid(textured), "Camera body assets unavailable")
        local textures={}
        for slot,name in ipairs({'Metal012','Metal029','Leather037'}) do
            local path=directory..'../Assets/Camera/'..name..'.png'
            textures[name]=ue.texture and ue.texture(active.pc,path,slot)
                or ue.object('/Script/Engine.Default__KismetRenderingLibrary'):ImportFileAsTexture2D(active.pc,path)
            assert(ue.valid(textures[name]),'Camera texture unavailable: '..name)
        end
        local location, rotation = cameraPose(active)
        body.actor = active.pawn:GetWorld():SpawnActor(ue.object("/Script/Engine.Actor"), location, rotation)
        assert(ue.valid(body.actor), "Cannot create the camera body")
        ue.call(actorPath.."SetActorHiddenInGame", body.actor, true)
        ue.call(actorPath.."SetReplicates", body.actor, false)
        ue.call(actorPath.."SetOwner", body.actor, active.pawn)
        ue.call(actorPath.."SetActorEnableCollision", body.actor, false)
        local root = ue.call(actorPath.."AddComponentByClass", body.actor,
            ue.object("/Script/Engine.SceneComponent"), false, identity, false)
        assert(ue.valid(root), "Cannot create the camera body root")
        body.root=root
        ue.call(scenePath.."SetMobility", root, 2)
        local manager=active.pc.PlayerCameraManager
        local viewRoot=ue.valid(manager) and manager.RootComponent or nil
        if ue.valid(viewRoot) then
            -- The engine updates this transform with the final camera POV,
            -- after pawn movement and camera shakes. Parenting here avoids
            -- amplifying running bob with a stale, unshaken Lua pose.
            assert(ue.call(scenePath..'K2_AttachToComponent',root,viewRoot,FName('None'),0,0,0,false),
                'Cannot attach the camera to the player view')
            body.viewRoot=viewRoot
        end
        local function shade(mesh, name, section)
            local tint=body.materials[name]
            if not ue.valid(tint) then
                local flat=name=='glass' or name=='edge' or name=='diffuser' or name=='lamp' or name=='scaleRed' or name=='mint'
                tint=ue.call(primitivePath.."CreateDynamicMaterialInstance",mesh,section,flat and material or textured,FName("None"))
                assert(ue.valid(tint),"Cannot shade the camera body")
                local mid='/Script/Engine.MaterialInstanceDynamic:'
                ue.call(mid..'SetVectorParameterValue',tint,FName(flat and 'Color' or 'Albedo Tint'),colors[name])
                if not flat then
                    local map=name=='rubber' and 'Metal029' or name=='leather' and 'Leather037' or 'Metal012'
                    ue.call(mid..'SetTextureParameterValue',tint,FName('Tex'),textures[map])
                end
                body.materials[name]=tint
            else
                ue.call(primitivePath.."SetMaterial",mesh,section,tint)
            end
        end
        local function addPart(part)
            local mesh = ue.call(actorPath.."AddComponentByClass", body.actor,
                ue.object("/Script/Engine.StaticMeshComponent"), true, identity, false)
            assert(ue.valid(mesh), "Cannot create a camera body part")
            configure(mesh)
            assert(ue.call(scenePath.."K2_AttachToComponent", mesh, root, FName("None"), 0, 0, 0, false),
                "Cannot attach a camera body part")
            assert(ue.call("/Script/Engine.StaticMeshComponent:SetStaticMesh", mesh,
                part[1]=="Cube" and cube or cylinder), "Cannot assign a camera body mesh")
            ue.call(scenePath.."K2_SetRelativeLocationAndRotation", mesh,
                {X=part[3],Y=part[4],Z=part[5]}, {Pitch=part[9] or 0,Yaw=0,Roll=0}, false, ue.discardHit(), true)
            ue.call(scenePath.."SetRelativeScale3D", mesh, {X=part[6]/100,Y=part[7]/100,Z=part[8]/100})
            shade(mesh,part[2],0)
            return mesh
        end
        if not operator then operator,uploadMesh=dofile(directory..'operator_arm.lua') end
        local proc='/Script/ProceduralMeshComponent.ProceduralMeshComponent'
        local function mountShell(groups,finishes)
            local casting=ue.call(actorPath.."AddComponentByClass",body.actor,ue.object(proc),true,identity,false)
            assert(ue.valid(casting),"Camera casting unavailable")
            configure(casting)
            assert(ue.call(scenePath.."K2_AttachToComponent",casting,root,FName("None"),0,0,0,false),"Cannot attach camera casting")
            for index,name in ipairs(finishes) do
                local part=groups[name]
                uploadMesh(ue,proc..':CreateMeshSection_LinearColor',casting,index-1,part.positions,
                    part.triangles,part.normals,part.uv,{},{},{},{},{},false,false)
                shade(casting,name,index-1)
            end
            return casting
        end
        local casting=mountShell(shell,{'metal','edge','leather','rubber','glass'})
        body.casting=casting
        for _,part in ipairs(model.parts) do addPart(part) end
        local function readyLight()
            -- A small, shadowless light illuminates only the flash's rear panel.
            local light=ue.call(actorPath..'AddComponentByClass',body.actor,
                ue.object('/Script/Engine.PointLightComponent'),true,identity,false)
            assert(ue.valid(light),'Cannot create flash ready light')
            ue.call(scenePath..'SetMobility',light,2)
            ue.call(scenePath..'K2_AttachToComponent',light,root,FName('None'),0,0,0,false)
            ue.call(scenePath..'K2_SetRelativeLocationAndRotation',light,
                {X=-1.72,Y=1.10,Z=6.68},{Pitch=0,Yaw=0,Roll=0},false,ue.discardHit(),true)
            ue.call('/Script/Engine.LightComponentBase:SetCastShadows',light,false)
            local path='/Script/Engine.LightComponent:'
            ue.call('/Script/Engine.LocalLightComponent:SetAttenuationRadius',light,1.55)
            ue.call(path..'SetLightColor',light,{R=1,G=.008,B=.002,A=1},false)
            ue.call(path..'SetIntensity',light,.14)
            return light
        end
        function body.setFlash(enabled)
            if body.flashEnabled==enabled then return end
            body.flashEnabled=enabled
            if enabled and not body.flash then
                body.flash={mountShell(flashShell,{'metal','edge','rubber','diffuser','lamp','scaleRed','mint'})}
                for i,part in ipairs(model.flashParts) do body.flash[i+1]=addPart(part) end
                body.flash[#body.flash+1]=readyLight()
            elseif body.flash then
                for _,mesh in ipairs(body.flash) do ue.call(scenePath.."SetVisibility",mesh,enabled,false) end
            end
        end
        -- Keep the shoulder anchored to the final view; only the item root
        -- receives the carry cycle. The wrist IK follows the item transform.
        if body.viewRoot then
            body.armRoot=ue.call(actorPath..'AddComponentByClass',body.actor,ue.object('/Script/Engine.SceneComponent'),true,identity,false)
            assert(ue.valid(body.armRoot),'Cannot create arm anchor')
            ue.call(scenePath..'SetMobility',body.armRoot,2)
            assert(ue.call(scenePath..'K2_AttachToComponent',body.armRoot,body.viewRoot,FName('None'),0,0,0,false),'Cannot anchor arm to view')
        end
        pcall(function() body.parkour=active.pawn.ParkourMovement end)
    end

    local function createGrip(active)
        local body=active.viewmodel
        assert(ue.valid(body.actor) and ue.valid(body.root),'Lost camera during equip')
        hands.create(body,body.armRoot or body.root,configure)
        local h=body.hands
        if body.armRoot and h then
            h.restoreMesh=function(err)
                h.updateArm=nil
                if h.operator and ue.valid(h.operator) then ue.call(scenePath..'SetVisibility',h.operator,false,true) end
                ue.call(scenePath..'SetVisibility',h.mesh,true,false)
                log('Using the original arm for this camera session: '..tostring(err))
            end
            local ok,err=pcall(function()
                if not operator then operator,uploadMesh=dofile(directory..'operator_arm.lua') end
                operator(ue,active,h,body.armRoot,configure)
            end)
            if not ok then h.restoreMesh(err) end
        end
    end

    -- Build the hidden actor in two frames. Mask the player's hand only
    -- after its replacement and the rear screen are both ready.
    function model.buildStep(active)
        if not active.viewmodel then
            createShell(active)
            return false
        end
        createGrip(active)
        return true
    end

    function model.reveal(active)
        local body=active.viewmodel
        assert(ue.valid(body.actor),'Lost camera before presentation')
        local ok,err=pcall(maskRightArm,active.pawn,body)
        if not ok then log('Player arm left unchanged '..tostring(err)) end
    end

    local function create(active)
        createShell(active)
        createGrip(active)
        model.reveal(active)
        return active.viewmodel
    end

    local function safely(active, action)
        if active.viewmodelFailed then return end
        local ok, err = pcall(action)
        if not ok then
            pcall(model.release, active)
            active.viewmodelFailed = true
            log("Camera body disabled for this session: "..tostring(err))
        end
    end

    function model.play(active, effect, now)
        local target = effect=="raise" and 1 or effect=="stow" and -1 or 0
        safely(active, function()
            local body = active.viewmodel or create(active)
            -- OnlyOwnerSee follows the destination view target as soon as
            -- the blend starts. Keep the glove and camera in that same view.
            if effect=="raise" and ue.valid(active.camera) then
                ue.call(actorPath.."SetOwner",body.actor,active.camera)
            elseif effect=="lower" then
                ue.call(actorPath.."SetOwner",body.actor,active.pawn)
            end
            if effect=="equip" then
                body.gripAt=now
                body.bob=nil
                body.slideProgress,body.slideUntil=nil,nil
            end
            local from = sample(body, now)
            -- Reversals start at the current pose, rather than jumping to an endpoint.
            body.move = { from=from, to=target, time=now,
                duration=math.max(.12,timing[effect]*math.min(1,math.abs(target-from)))
                    +(effect=="stow" and .18*math.max(0,from) or 0) }
        end)
    end

    function model.screenLayout(active,portrait) return screen.layout(active,portrait) end
    function model.attachStudio(active,ui,rect,now)
        safely(active,function()
            local body=active.viewmodel or create(active)
            assert(ue.valid(body.actor) and ue.valid(body.root) and ue.valid(active.pc) and ue.valid(active.pawn),
                "Settings presentation owner unavailable")
            screen.bind(active,body,ui,rect,now,configure)
        end)
        return active.viewmodel~=nil and not active.viewmodelFailed
    end
    function model.attachMenu(active,ui,rect,now)
        safely(active,function()
            local body=active.viewmodel or create(active)
            assert(ue.valid(body.actor) and ue.valid(body.root),'Camera menu owner unavailable')
            screen.bind(active,body,ui,rect,now,configure,false)
        end)
        return active.viewmodel~=nil and not active.viewmodelFailed
    end
    function model.closeStudio(active,now) screen.close(active,now) end

    function model.ready(active)
        local body = active.viewmodel
        return not body or (not body.move and body.position==1 and not body.inspectMove
            and not body.inspecting and (body.inspectAmount or 0)==0 and not body.finderBlend)
    end

    function model.reframe(active,now)
        local body=active.viewmodel
        if body and body.viewRoot and body.finderFeed and not body.finderUnavailable and model.ready(active) then
            body.move={reframe=true,to=1,time=now,duration=.48}
        end
    end

    -- A solid prop covering the viewport can leave the main view with stale
    -- occlusion results. Clear its depth first, keeping only the translucent
    -- live window. Give the scene and its lens effects time to resolve
    -- underneath before letting any of that image through.
    local function handoff(active,body,now,travel,eligible)
        local feed=body.finderFeed
        local canBlend=eligible and body.viewRoot and feed and feed.translucent
            and active.ui and active.ui.setAtEye and ue.valid(feed.panel) and ue.valid(feed.capture)
        local seatedNow=canBlend and travel>=seated or false
        if seatedNow~=body.glassOnly then
            ue.call(scenePath..'SetHiddenInGame',body.root,seatedNow,true)
            ue.call(scenePath..'SetHiddenInGame',body.armRoot,seatedNow,true)
            if seatedNow then
                -- Propagating the shell's hidden flag also stops SceneCapture.
                -- Keep both the image source and the glass live during the fade.
                ue.call(scenePath..'SetHiddenInGame',feed.capture,false,false)
                ue.call(scenePath..'SetHiddenInGame',feed.panel,false,false)
                -- A menu can cover the entire lift. Resume the native view
                -- directly if no prop was visible on the preceding tick.
                if body.visible then body.finderBlend={last=now,frames=0} end
            else
                body.finderBlend=nil
            end
            body.glassOnly=seatedNow
        end
        body.finderAlpha=canBlend and 1 or nil
        local blend=body.finderBlend
        if blend then
            if now>blend.last then
                blend.frames=blend.frames+1
                blend.last=now
            end
            if blend.frames>=2 then
                blend.start=blend.start or now
                local t=math.min(1,(now-blend.start)/.065)
                body.finderAlpha=1-smooth(t)
                if t>=1 then body.finderBlend=nil end
            end
        elseif seatedNow then
            body.finderAlpha=0
        end
    end

    -- Animate in camera space so the arm solver shares the actual grip
    -- transform. A reversal starts at the last sampled orientation.
    local function orientation(body,active,now,inspect)
        local target=(active.previewAspect or 1)<1 and 1 or 0
        if body.orientationTarget~=target then
            body.turnFrom=body.orientation or target
            body.turnTime=now+(body.move and body.move.reframe and .06 or 0)
            body.orientationTarget=target
        end
        local t=math.max(0,math.min(1,(now-body.turnTime)/.32))
        body.orientation=body.turnFrom+(target-body.turnFrom)*smooth(t)
        body.turn=90*body.orientation*(1-inspect)
    end

    local traceColor={R=0,G=0,B=0,A=0}
    local legs={{'thigh_r','calf_r','foot_r'},{'thigh_l','calf_l','foot_l'}}

    -- Sweep the camera from the eye. The world trace ignores the player, so
    -- check the animated leg segments separately without changing their pose.
    local function clearance(active,body,eye,rotation,pos,checkLegs)
        local pitch,yaw=math.rad(rotation.Pitch),math.rad(rotation.Yaw)
        local cp,sp,cy,sy=math.cos(pitch),math.sin(pitch),math.cos(yaw),math.sin(yaw)
        local forward,side,up=pos.X+1.7,pos.Y,pos.Z
        local dx=(forward*cp-up*sp)*cy-side*sy
        local dy=(forward*cp-up*sp)*sy+side*cy
        local dz=forward*sp+up*cp
        local length=math.sqrt(dx*dx+dy*dy+dz*dz)
        local limit=length
        local system=ue.object('/Script/Engine.Default__KismetSystemLibrary')
        local hit={}
        local target={X=eye.X+dx,Y=eye.Y+dy,Z=eye.Z+dz}
        if system.SphereTraceSingle and system:SphereTraceSingle(active.pawn,eye,target,9.6,0,true,
                {active.pawn,body.actor},0,hit,true,traceColor,traceColor,0) then
            limit=math.max(0,hit.Distance-1)
        end
        if checkLegs and ue.valid(active.pawn.Mesh) then
            for _,leg in ipairs(legs) do
                local previous
                for _,name in ipairs(leg) do
                    local joint=ue.call(scenePath..'GetSocketLocation',active.pawn.Mesh,FName(name))
                    if previous then
                        -- Overlapping spheres along the thigh and shin cover
                        -- the gap between sockets even with a bent knee.
                        for i=0,5 do
                            local f=i/5
                            local x=previous.X+(joint.X-previous.X)*f-eye.X
                            local y=previous.Y+(joint.Y-previous.Y)*f-eye.Y
                            local z=previous.Z+(joint.Z-previous.Z)*f-eye.Z
                            local along=(x*dx+y*dy+z*dz)/length
                            local overlap=18^2-(x*x+y*y+z*z-along*along)
                            if along>0 and overlap>0 then
                                limit=math.min(limit,along-math.sqrt(overlap))
                            end
                        end
                    end
                    previous=joint
                end
            end
        end
        return math.max(0,limit/length)
    end

    function model.tick(active, now, capturing)
        if not active.viewmodel then return end
        safely(active, function()
            local body = active.viewmodel
            if not ue.valid(body.actor) then error("Camera body left the world") end
            assert(ue.valid(active.pawn) and ue.valid(active.pc) and ue.valid(active.firstPerson),
                "Camera owner left the world")
            local p = sample(body, now)
            body.setFlash(active.exposure and active.exposure.flash==true or false)
            local inspect=screen.tick(active,body,now)
            orientation(body,active,now,inspect)
            local grip=body.gripAt and math.min(1,math.max(0,(now-body.gripAt)/.30)) or 1
            local sway,eye,rotation=bob(active,body,now)
            -- The body is absent throughout the raised viewfinder and capture.
            local travel=math.max(0,p)*(1-inspect)
            local blocked=active.menuOpen or capturing or (active.studio~=nil and not body.inspecting)
            local leaving=body.inspecting or (body.move and body.move.to<1)
            handoff(active,body,now,travel,active.raised and not leaving and not active.studio)
            local settled=body.finderAlpha==0 or (travel>=1 and not body.finderBlend)
            local hidden=blocked or (settled and not leaving) or (p<=-1 and inspect<=0)
            if active.raised and active.ui and active.ui.setAtEye then
                active.ui.setAtEye(travel>=1 and not active.studio and not active.menuOpen,body.glassOnly)
            end
            if hidden then
                if body.visible~=false then ue.call(actorPath.."SetActorHiddenInGame",body.actor,true) end
                body.visible=false
                return
            end
            local lift, drop = math.min(1,travel/.48), math.max(0,-p)
            if lift>.48 then
                local t=(lift-.48)/.52
                lift=.48+.52*t*(1+t-t*t)
            end
            inspect=math.min(inspect,1-lift)
            grip=1-.16*(1-grip)^2-.045*drop*drop
            local carry=1-lift-inspect
            local angle=math.rad(body.turn)
            local s,c=math.sin(angle),math.cos(angle)
            -- Pivot about the eyepiece at the eye. In carry, tuck the wrist
            -- under the body and move it forward to clear the bottom edge.
            local x=30-15*lift+2*inspect-8*drop+carry*(3*s+1.8*s*c)
            local y=(6+2*s)*carry+4*drop-4.5*lift*s
            local z=(-6+3.4*s-2*s*c)*carry-4.5*lift*c-25*drop
            local tilt,roll=-6*carry-12*drop,-5*carry-8*drop
            local amount=carry*(1-drop)
            local move=sway.pose
            x,y,z=x+amount*move.X,y+amount*move.Y,z+amount*move.Z
            tilt,roll=tilt+amount*move.Pitch,roll+body.turn+amount*move.Roll*(1-.55*s)
            local yaw=amount*move.Yaw
            local dt=math.max(0,math.min(.05,now-(body.poseTime or now)))
            body.poseTime=now
            local down=smooth(math.max(0,math.min(1,(-rotation.Pitch-35)/40)))
            body.down=(body.down or 0)+(down-(body.down or 0))*(1-math.exp(-dt*10))
            down=body.down
            local tuck=amount*down*(.3+.7*(sway.slideWeight or 0))
            x,y,z=x-7.5*tuck,y+3.5*tuck,z+4.5*tuck
            local arc=4*lift*(1-lift)*(1-inspect)
            local frame={position={X=x+.7*arc,Y=y+.8*arc,Z=z+.6*arc},
                rotation={Pitch=tilt+2*arc,Yaw=yaw-1.5*arc,Roll=roll-3*arc},
                lift=lift,inspect=inspect,carry=amount,portrait=s}
            if amount>0 and not active.studio then
                local elapsed=now-(body.clearanceAt or -1)
                if elapsed>=.033 or elapsed<0 then
                    local ok,limit=pcall(clearance,active,body,eye,rotation,frame.position,
                        rotation.Pitch<-25 or (sway.slideWeight or 0)>.1)
                    if not ok then
                        if not body.traceFailed then log('Carry clearance unavailable '..tostring(limit)) end
                        body.traceFailed=true
                        limit=1
                    end
                    -- A brief contact should only pull the hand in a little.
                    -- Keep the camera visible even when a sweep starts inside a wall.
                    body.clearanceTarget=math.min(4.5,frame.position.X*(1-limit))
                    body.clearanceAt=now
                end
                local current=body.clearance or 0
                local delta=body.clearanceTarget-current
                local response=delta>0 and 8 or 4
                body.clearance=current+delta*(1-math.exp(-dt*response))
                if math.abs(delta)<.005 then body.clearance=body.clearanceTarget end
                local scale=1-amount*body.clearance/frame.position.X
                local pos=frame.position
                pos.X,pos.Y,pos.Z=pos.X*scale,pos.Y*scale,pos.Z*scale
                x,y,z=x*scale,y*scale,z*scale
            else
                body.clearance,body.clearanceAt,body.clearanceTarget=nil,nil,nil
            end
            if body.armRoot then hands.tick(body,grip,frame,sway)
            else hands.tick(body,grip,{position=zero,rotation={Pitch=0,Yaw=0,Roll=0}},sway) end
            if body.viewRoot then
                assert(ue.valid(body.viewRoot),'Player view left the world')
                approach(active,body,frame,travel)
                -- The parent already follows the player's view. Submit only
                -- changes in the local transform, including optical zoom.
                local prev,pos,rot=body.lastRootPose,frame.position,frame.rotation
                if not prev or prev.X~=pos.X or prev.Y~=pos.Y or prev.Z~=pos.Z
                        or prev.Pitch~=rot.Pitch or prev.Yaw~=rot.Yaw or prev.Roll~=rot.Roll then
                    ue.call(scenePath..'K2_SetRelativeLocationAndRotation',body.root,pos,rot,false,ue.discardHit(),true)
                    prev=prev or {}
                    prev.X,prev.Y,prev.Z=pos.X,pos.Y,pos.Z
                    prev.Pitch,prev.Yaw,prev.Roll=rot.Pitch,rot.Yaw,rot.Roll
                    body.lastRootPose=prev
                end
            else
            local location = eye
            local pitch, yaw = math.rad(rotation.Pitch), math.rad(rotation.Yaw)
            local cp,sp,cy,sy = math.cos(pitch),math.sin(pitch),math.cos(yaw),math.sin(yaw)
            local position = {
                X=location.X+x*cp*cy-y*sy-z*sp*cy,
                Y=location.Y+x*cp*sy+y*cy-z*sp*sy,
                Z=location.Z+x*sp+z*cp,
            }
            ue.call(actorPath.."K2_SetActorLocationAndRotation",body.actor,position,
                {Pitch=rotation.Pitch+tilt,Yaw=rotation.Yaw+yaw,Roll=roll},false,ue.discardHit(),true)
            end
            if (body.inspectAmount or 0)>0 then screen.focus(active,body,frame.position.X) end
            if body.visible~=true then ue.call(actorPath.."SetActorHiddenInGame",body.actor,false) end
            body.visible=true
            if not body.finderUnavailable and active.previewFov then
                local ok,err=pcall(finder.tick,active,body,now)
                if not ok then
                    pcall(finder.release,body)
                    body.finderUnavailable=true
                    log("Live viewfinder unavailable for this session: "..tostring(err))
                end
            end
        end)
    end

    return model
end
