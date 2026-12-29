-- Draw menu render targets onto a physical rear screen. No Slate window or
-- WidgetComponent visibility/ticking is needed for this surface.
-- Pointer input is a ray/plane intersection, so controls follow perspective.
return function(ue,cameraPose,log)
    local screen={width=1024,height=576,physicalWidth=10,physicalHeight=5.625}
    local actor="/Script/Engine.Actor:"
    local scene="/Script/Engine.SceneComponent:"
    local primitive='/Script/Engine.PrimitiveComponent:'
    local material='/Script/Engine.MaterialInstanceDynamic:'
    local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
    local function dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
    local function sub(a,b) return {X=a.X-b.X,Y=a.Y-b.Y,Z=a.Z-b.Z} end
    local function add(a,b) return {X=a.X+b.X,Y=a.Y+b.Y,Z=a.Z+b.Z} end
    local function mul(a,b) return {X=a.X*b,Y=a.Y*b,Z=a.Z*b} end
    local function axes(rotation)
        local p,y,r=math.rad(rotation.Pitch),math.rad(rotation.Yaw),math.rad(rotation.Roll)
        local cp,sp,cy,sy,cr,sr=math.cos(p),math.sin(p),math.cos(y),math.sin(y),math.cos(r),math.sin(r)
        return {X=cp*cy,Y=cp*sy,Z=sp},
            {X=sr*sp*cy-cr*sy,Y=sr*sp*sy+cr*cy,Z=-sr*cp},
            {X=-cr*sp*cy-sr*sy,Y=-cr*sp*sy+sr*cy,Z=cr*cp}
    end
    function screen.hit(origin,direction,center,rotation)
        local normal,right,up=axes(rotation)
        local denominator=dot(direction,normal)
        if denominator>=-1e-6 then return end -- back side / parallel
        local distance=dot(sub(center,origin),normal)/denominator
        if distance<=0 then return end
        local localPoint=sub(add(origin,mul(direction,distance)),center)
        local u=.5-dot(localPoint,right)/screen.physicalWidth
        local v=.5-dot(localPoint,up)/screen.physicalHeight
        if u<0 or u>=1 or v<0 or v>=1 then return end
        return u*screen.width,v*screen.height
    end

    function screen.layout(active,portrait)
        if active.viewmodelFailed then return end
        local scale=2
        local ok,size=pcall(function() return ue.object('/Script/UMG.Default__WidgetLayoutLibrary'):GetViewportSize(active.pc) end)
        if ok and size and type(size.X)=='number' then scale=math.max(2,math.min(4,math.ceil(size.X/screen.width))) end
        return {width=portrait and screen.height or screen.width,height=portrait and screen.width or screen.height,
            dpi=1,pixelScale=scale,portrait=portrait}
    end

    local function restoreView(active,body,blend)
        if not body.inspector then return end
        if ue.valid(active.pc) then
            local pawn=ue.object("/Script/Engine.Default__GameplayStatics"):GetPlayerPawn(active.pc,0)
            local samePawn=ue.valid(pawn) and ue.valid(active.pawn) and pawn:GetAddress()==active.pawn:GetAddress()
            local target=samePawn and active.raised and ue.valid(active.camera) and active.camera
                or (ue.valid(pawn) and pawn or active.pc)
            if ue.valid(target) then
                ue.call("/Script/Engine.PlayerController:SetViewTargetWithBlend",active.pc,target,blend,1,0,false)
            end
        end
    end
    function screen.close(active,now)
        local body=active.viewmodel
        if not body or not body.inspecting then return end
        body.inspecting=false
        -- OnlyOwnerSee follows the view actor's ownership chain, not the
        -- controller. Follow the same destination as restoreView.
        if ue.valid(body.actor) and ue.valid(active.pawn) then
            ue.call(actor..'SetOwner',body.actor,active.raised and ue.valid(active.camera) and active.camera or active.pawn)
        end
        body.inspectMove={from=body.inspectAmount or 0,to=0,time=now,duration=.28}
        restoreView(active,body,.28)
    end
    function screen.release(active,body)
        local firstError
        local function cleanup(action)
            local ok,err=pcall(action)
            if not ok and not firstError then firstError=err end
        end
        cleanup(function() if ue.valid(body.displayMaterial) then
            ue.call(material..'SetVectorParameterValue',body.displayMaterial,FName('TintColorAndOpacity'),{R=0,G=0,B=0,A=1})
            ue.call(material..'SetTextureParameterValue',body.displayMaterial,FName('SlateUI'),nil)
        end end)
        body.displayUI=nil
        -- Keep the outgoing inspection camera alive during ordinary close blends.
        -- At teardown, finish the view change before destroying it.
        cleanup(function() restoreView(active,body,0) end)
        cleanup(function() if ue.valid(body.inspector) then ue.call(actor.."K2_DestroyActor",body.inspector) end end)
        body.inspector=nil
        if firstError then error(firstError) end
    end

    function screen.bind(active,body,ui,rect,now,configure,inspect)
        inspect=inspect~=false
        assert(ui.renderer,'Camera menu has no LCD renderer')
        local target=ui.renderer.ensureTarget and ui.renderer.ensureTarget() or ui.renderer.target
        assert(ue.valid(target),'Camera menu has no LCD render target')
        if not ue.valid(body.display) then
            body.display=ue.call(actor.."AddComponentByClass",body.actor,
                ue.object("/Script/Engine.SceneComponent"),true,identity,false)
            assert(ue.valid(body.display),"Cannot create the camera's rear display")
            ue.call(scene..'SetMobility',body.display,2)
            assert(ue.call(scene.."K2_AttachToComponent",body.display,body.root,FName("None"),0,0,0,false),
                "Cannot attach the camera's rear display")
            ue.call(scene.."K2_SetRelativeLocationAndRotation",body.display,
                {X=-2.79,Y=0,Z=-.3},{Pitch=0,Yaw=180,Roll=0},false,ue.discardHit(),true)
            body.panel=ue.call(actor..'AddComponentByClass',body.actor,ue.object('/Script/Engine.StaticMeshComponent'),true,identity,false)
            assert(ue.valid(body.panel),'Cannot create the physical LCD panel')
            configure(body.panel)
            assert(ue.call(scene..'K2_AttachToComponent',body.panel,body.display,FName('None'),0,0,0,false),'Cannot attach LCD panel')
            local plane=ue.load('/Engine/BasicShapes/Plane.Plane')
            assert(ue.valid(plane) and ue.call('/Script/Engine.StaticMeshComponent:SetStaticMesh',body.panel,plane),'LCD plane unavailable')
            local shader=ue.load('/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque')
            assert(ue.valid(shader),'LCD surface material unavailable')
            body.displayMaterial=ue.call(primitive..'CreateDynamicMaterialInstance',body.panel,0,shader,FName('CameraLCD'))
            assert(ue.valid(body.displayMaterial),'Cannot create the LCD material')
            ue.call(material..'SetVectorParameterValue',body.displayMaterial,FName('TintColorAndOpacity'),{R=1,G=1,B=1,A=1})
            ue.call(material..'SetScalarParameterValue',body.displayMaterial,FName('OpacityFromTexture'),1)
            -- Keep the font texture referenced by a native object across menu
            -- pages and deferred Canvas draws. The plane only renders slot 0.
            body.fontMaterial=ue.call(primitive..'CreateDynamicMaterialInstance',body.panel,1,shader,FName('CameraLCDFont'))
        end
        -- The plane's local X is the LCD text baseline. Turn it back across
        -- the short side when the grip is below the lens.
        local vertical=not inspect and ui.portraitLCD
        local width,height=screen.physicalWidth,screen.physicalHeight
        if vertical then width,height=height,width end
        ue.call(scene..'K2_SetRelativeLocationAndRotation',body.panel,{X=0,Y=0,Z=0},
            {Pitch=vertical and 90 or 0,Yaw=-90,Roll=90},false,ue.discardHit(),true)
        ue.call(scene..'SetRelativeScale3D',body.panel,{X=width/100,Y=height/100,Z=1})
        if inspect and not ue.valid(body.inspector) then
            local location,rotation=cameraPose(active)
            body.inspector=active.pawn:GetWorld():SpawnActor(ue.object("/Script/Engine.CameraActor"),location,rotation)
            assert(ue.valid(body.inspector),"Cannot create the settings inspection camera")
            ue.call(actor.."SetReplicates",body.inspector,false)
            ue.call(actor.."SetOwner",body.inspector,active.pawn)
            body.inspectorLens=ue.call(actor.."GetComponentByClass",body.inspector,ue.object("/Script/Engine.CameraComponent"))
            assert(ue.valid(body.inspectorLens),"settings inspection camera has no lens")
            ue.call("/Script/Engine.CameraComponent:SetFieldOfView",body.inspectorLens,36)
            ue.call("/Script/Engine.CameraComponent:SetConstraintAspectRatio",body.inspectorLens,true)
            -- A UI inspection lens must not inherit level DOF/motion blur over
            -- the text. These overrides affect only this temporary view actor.
            local pp=body.inspectorLens.PostProcessSettings
            pp.bOverride_DepthOfFieldFocalDistance=true;pp.DepthOfFieldFocalDistance=0
            pp.bOverride_MotionBlurAmount=true;pp.MotionBlurAmount=0
            pp.bOverride_BloomIntensity=true;pp.BloomIntensity=0
            pp.bOverride_GrainIntensity=true;pp.GrainIntensity=0
            body.inspectorLens.PostProcessBlendWeight=1
        end
        if inspect then ue.call("/Script/Engine.CameraComponent:SetAspectRatio",body.inspectorLens,rect.width/rect.height) end
        body.displayUI=ui
        if ue.valid(body.fontMaterial) and ui.renderer.glyphAtlas then
            ue.call(material..'SetTextureParameterValue',body.fontMaterial,FName('SlateUI'),ui.renderer.glyphAtlas())
        end
        ui.renderer.tick(now)
        ue.call(material..'SetTextureParameterValue',body.displayMaterial,FName('SlateUI'),target)
        local luminance=inspect and 1 or .4
        ue.call(material..'SetVectorParameterValue',body.displayMaterial,FName('TintColorAndOpacity'),{R=luminance,G=luminance,B=luminance,A=1})
        if log then log('LCD Canvas bound ('..(inspect and 'Camera Settings' or 'camera')..'): '..tostring(ui.renderer.pixelWidth or screen.width)..'x'..tostring(ui.renderer.pixelHeight or screen.height)) end
        if inspect and not body.inspecting then
            -- The inspection CameraActor is the view actor. Merely owning
            -- both actors with the pawn leaves the presentation invisible.
            ue.call(actor..'SetOwner',body.actor,body.inspector)
            body.inspecting=true
            body.inspectMove={from=body.inspectAmount or 0,to=1,time=now,duration=.28}
            ue.call("/Script/Engine.PlayerController:SetViewTargetWithBlend",active.pc,body.inspector,.28,1,0,false)
        end
        ui.mapPointer=function(px,py)
            if not px or not py or not body.inspecting or (body.inspectAmount or 0)<.999
                    or not ue.valid(body.display) or not ue.valid(active.pc) then return end
            local manager=active.pc.PlayerCameraManager
            if not ue.valid(manager) then return end
            local location=ue.call("/Script/Engine.PlayerCameraManager:GetCameraLocation",manager)
            local rotation=ue.call("/Script/Engine.PlayerCameraManager:GetCameraRotation",manager)
            local fov=ue.call("/Script/Engine.PlayerCameraManager:GetFOVAngle",manager)
            local forward,right,up=axes(rotation)
            local tangent=math.tan(math.rad(fov)/2)
            local x=(px*rect.dpi/rect.width*2-1)*tangent
            local y=(1-py*rect.dpi/rect.height*2)*tangent*rect.height/rect.width
            local direction=add(forward,add(mul(right,x),mul(up,y)))
            return screen.hit(location,direction,
                ue.call(scene.."K2_GetComponentLocation",body.display),
                ue.call(scene.."K2_GetComponentRotation",body.display))
        end
        ui.releaseSurface=function()
            if body.displayUI==ui then
                body.displayUI=nil
                if ue.valid(body.displayMaterial) then
                    ue.call(material..'SetVectorParameterValue',body.displayMaterial,FName('TintColorAndOpacity'),{R=0,G=0,B=0,A=1})
                    ue.call(material..'SetTextureParameterValue',body.displayMaterial,FName('SlateUI'),nil)
                end
            end
        end
    end

    function screen.tick(active,body,now)
        if body.displayUI and body.displayUI.renderer then
            local renderer = body.displayUI.renderer
            if not ue.valid(renderer.target) then
                local target = renderer.ensureTarget()
                ue.call(material..'SetTextureParameterValue',body.displayMaterial,FName('SlateUI'),target)
            end
            renderer.tick(now)
        end
        local move=body.inspectMove
        if move then
            local t=math.min(1,math.max(0,(now-move.time)/move.duration))
            body.inspectAmount=move.from+(move.to-move.from)*t*t*(3-2*t)
            if t==1 then body.inspectMove=nil end
        end
        if body.inspecting then
            assert(ue.valid(body.inspector) and ue.valid(body.display),"Settings display left the world")
            local location,rotation=cameraPose(active)
            local last=body.lastInspectorPose
            if not last or last.actor~=body.inspector or last.X~=location.X or last.Y~=location.Y
                    or last.Z~=location.Z or last.Pitch~=rotation.Pitch or last.Yaw~=rotation.Yaw then
                ue.call(actor.."K2_SetActorLocationAndRotation",body.inspector,location,rotation,false,ue.discardHit(),true)
                last=last or {}
                last.actor,last.X,last.Y,last.Z=body.inspector,location.X,location.Y,location.Z
                last.Pitch,last.Yaw=rotation.Pitch,rotation.Yaw
                body.lastInspectorPose=last
            end
        end
        return body.inspectAmount or 0
    end
    return screen
end
