return function(ue, pose)
    local motion = {}
    local actorPath = "/Script/Engine.Actor:"
    local scenePath = "/Script/Engine.SceneCaptureComponent2D:"
    local captureClass = "/Script/Engine.SceneCaptureComponent2D"
    local rendering = "/Script/Engine.Default__KismetRenderingLibrary"
    local zero, uvSize = {X=0,Y=0}, {X=1,Y=1}
    local black = {R=0,G=0,B=0,A=1}
    local identity = {
        Rotation={X=0,Y=0,Z=0,W=1}, Translation={X=0,Y=0,Z=0}, Scale3D={X=1,Y=1,Z=1},
    }
    local sampleInterval = 1 / 60
    local movingInterval = 1 / 180

    function motion.dimensions(rect)
        local units = math.min(rect.w / rect.columns, math.floor(3840 / math.max(rect.columns,rect.rows)))
        return units * rect.columns, units * rect.rows
    end

    local function target(shot, format)
        local rt = ue.object(rendering):CreateRenderTarget2D(
            shot.owner.pc,shot.width,shot.height,format,black,false,false)
        assert(ue.valid(rt), "Cannot allocate exposure render target")
        return rt
    end

    local function sample(shot, location, rotation)
        shot.location,shot.rotation=location,rotation
        ue.call(actorPath.."K2_SetActorLocationAndRotation",shot.actor,location,rotation,false,ue.discardHit(),true)
        ue.call(scenePath.."CaptureScene",shot.capture)
        if ue.valid(shot.rawCapture) then ue.call(scenePath.."CaptureScene",shot.rawCapture) end
        shot.samples = (shot.samples or 0) + 1
    end

    local function draw(shot, source, destination, weight, blend)
        local lib = ue.object(rendering)
        local out = {}
        -- Use one table for all out params. UE4SS writes Canvas by name
        -- and copies the render context struct's fields into that table.
        lib:BeginDrawCanvasToRenderTarget(shot.owner.pc,destination,out,out,out)
        local ok, err = pcall(function()
            assert(ue.valid(out.Canvas), "Cannot open exposure render canvas")
            ue.call("/Script/Engine.Canvas:K2_DrawTexture",out.Canvas,source,zero,
                {X=shot.width,Y=shot.height},zero,uvSize,{R=weight,G=weight,B=weight,A=1},blend,0,zero)
        end)
        lib:EndDrawCanvasToRenderTarget(shot.owner.pc,out)
        if not ok then error(err) end
    end

    function motion.start(shot, rect)
        if shot.png==nil then shot.png=true end -- Earlier platform overlays produce PNG only.
        local active = shot.owner
        local location, rotation = pose(active)
        shot.actor = active.pawn:GetWorld():SpawnActor(ue.object("/Script/Engine.SceneCapture2D"),location,rotation)
        assert(ue.valid(shot.actor), "Cannot create exposure camera")
        shot.capture = ue.call(actorPath.."GetComponentByClass",shot.actor,ue.object(captureClass))
        assert(ue.valid(shot.capture), "Exposure camera has no capture component")
        shot.capture.bCaptureEveryFrame = false
        shot.capture.bCaptureOnMovement = false
        shot.capture.bAlwaysPersistRenderingState = true
        shot.capture.CaptureSource = shot.png and 9 or 8 -- Tone mapped PNG / untonemapped HDR
        shot.capture.PostProcessSettings = active.lens.PostProcessSettings
        shot.capture.PostProcessBlendWeight = 1
        local pp = shot.capture.PostProcessSettings
        -- The exposure itself integrates motion. Avoid blurring each sample twice.
        pp.bOverride_MotionBlurAmount = true
        pp.MotionBlurAmount = 0
        local function neutral(component)
            local raw = component.PostProcessSettings
            for _,field in ipairs({"ColorSaturation","ColorContrast","ColorGamma","ColorGain"}) do
                raw["bOverride_"..field]=true
                raw[field]={X=1,Y=1,Z=1,W=1}
            end
            raw.bOverride_ColorOffset=true;raw.ColorOffset={X=0,Y=0,Z=0,W=0}
            raw.bOverride_FilmGrainIntensity=true;raw.FilmGrainIntensity=0
            raw.bOverride_ColorGradingIntensity=true;raw.ColorGradingIntensity=0
        end
        if not shot.png then neutral(shot.capture) end
        local tangent = math.tan(math.rad(active.lens.FieldOfView) / 2) * rect.w / rect.fullWidth
        shot.capture.FOVAngle = math.deg(2 * math.atan(tangent * math.max(1,rect.h/rect.w)))
        ue.call("/Script/Engine.SceneCaptureComponent:HideActorComponents",shot.capture,active.pawn,true)
        shot.sampleTarget = target(shot,6) -- RTF_RGBA16f
        shot.capture.TextureTarget = shot.sampleTarget
        -- A dormant component keeps the accumulator reachable by Unreal's GC.
        local function retain(rt)
            local holder=ue.call(actorPath.."AddComponentByClass",shot.actor,ue.object(captureClass),false,identity,true)
            assert(ue.valid(holder),"Cannot retain photo render target")
            holder.bCaptureEveryFrame=false;holder.bCaptureOnMovement=false;holder.TextureTarget=rt
            ue.call(actorPath.."FinishAddComponent",shot.actor,holder,false,identity)
            return holder
        end
        -- The sRGB resolve survives until the next render frame too.
        if shot.png then shot.outputTarget=target(shot,3);retain(shot.outputTarget) end
        if shot.duration>0 then
            shot.sumTarget=target(shot,6);retain(shot.sumTarget)
            ue.object(rendering):ClearRenderTarget2D(active.pc,shot.sumTarget,black)
        end
        if shot.png and shot.exr then
            shot.rawTarget=target(shot,6)
            shot.rawCapture=retain(shot.rawTarget)
            shot.rawCapture.bAlwaysPersistRenderingState=true
            shot.rawCapture.CaptureSource=8
            shot.rawCapture.FOVAngle=shot.capture.FOVAngle
            shot.rawCapture.PostProcessSettings=shot.capture.PostProcessSettings
            shot.rawCapture.PostProcessBlendWeight=1
            neutral(shot.rawCapture)
            ue.call("/Script/Engine.SceneCaptureComponent:HideActorComponents",shot.rawCapture,active.pawn,true)
            if shot.duration>0 then
                shot.rawSumTarget=target(shot,6);retain(shot.rawSumTarget)
                ue.object(rendering):ClearRenderTarget2D(active.pc,shot.rawSumTarget,black)
            end
        end
        sample(shot,location,rotation)
    end

    local function flashPower(shot)
        local owner=shot.owner
        local eye,rotation=pose(owner)
        local pitch,yaw=math.rad(rotation.Pitch),math.rad(rotation.Yaw)
        local reach=850
        local xy=math.cos(pitch)*reach
        local point={X=eye.X+xy*math.cos(yaw),Y=eye.Y+xy*math.sin(yaw),Z=eye.Z+reach*math.sin(pitch)}
        local hit={}
        local system=ue.object("/Script/Engine.Default__KismetSystemLibrary")
        local distance=300
        if system:LineTraceSingle(owner.pawn,eye,point,0,true,{owner.pawn,shot.actor},0,hit,true,black,black,0) then
            distance=hit.Distance
        end
        -- Meter the center of the frame. A close wall needs much less power
        -- than a portrait, and a distant background should stay dark.
        local power=math.max(1400,math.min(18500,12000*(distance/300)^2))
        return power*math.max(1,math.min(30,shot.duration/sampleInterval))
    end

    local function fire(shot)
        local light=ue.call(actorPath.."AddComponentByClass",shot.actor,
            ue.object("/Script/Engine.SpotLightComponent"),false,identity,false)
        assert(ue.valid(light),"Flash unavailable")
        shot.light=light
        ue.call("/Script/Engine.SceneComponent:SetMobility",light,2)
        ue.call("/Script/Engine.SceneComponent:K2_SetRelativeLocationAndRotation",light,
            {X=12,Y=0,Z=8},{Pitch=0,Yaw=0,Roll=0},false,ue.discardHit(),true)
        -- The flash occupies only the first sample of a timed exposure.
        -- Compensate for its reduced weight without lighting the whole trail.
        ue.call("/Script/Engine.LightComponent:SetIntensity",light,flashPower(shot))
        ue.call("/Script/Engine.LightComponent:SetLightColor",light,{R=.87,G=.94,B=1,A=1},false)
        ue.call("/Script/Engine.LocalLightComponent:SetAttenuationRadius",light,850)
        ue.call("/Script/Engine.SpotLightComponent:SetOuterConeAngle",light,42)
        ue.call("/Script/Engine.SpotLightComponent:SetInnerConeAngle",light,16)
        light.CastShadows=true
    end

    local function extinguish(shot)
        if shot.light then
            ue.call("/Script/Engine.SceneComponent:SetVisibility",shot.light,false,false)
            shot.light=nil
        end
    end

    function motion.warmup(shot,final)
        if final and shot.flash then fire(shot) end
        sample(shot,pose(shot.owner))
    end

    local function angle(a,b)
        return (b-a+180)%360-180
    end

    local function integrate(shot,dt,elapsed)
        local start,view=shot.location,shot.rotation
        local finish,rotation=pose(shot.owner)
        local dx,dy,dz=finish.X-start.X,finish.Y-start.Y,finish.Z-start.Z
        local pitch,yaw=angle(view.Pitch,rotation.Pitch),angle(view.Yaw,rotation.Yaw)
        local distance=math.sqrt(dx*dx+dy*dy+dz*dz)
        local pixels=(math.sqrt(pitch*pitch+yaw*yaw)+distance*.18)*shot.width/shot.capture.FOVAngle
        -- Re-render along the measured path instead of shifting a flat image.
        -- Prefer smaller intervals to a burst of five full scene renders.
        -- A stationary camera still samples moving subjects at 60 Hz.
        shot.interval=pixels>1 and movingInterval or sampleInterval
        local count=math.min(2,math.max(1,math.ceil(pixels/2)))
        if distance>150 or math.abs(yaw)>45 or math.abs(pitch)>45 then count=1 end
        local weight=dt/(shot.duration*count)
        for i=0,count-1 do
            if i>0 then
                local t=i/count
                sample(shot,{X=start.X+dx*t,Y=start.Y+dy*t,Z=start.Z+dz*t},
                    {Pitch=view.Pitch+pitch*t,Yaw=view.Yaw+yaw*t,Roll=0})
            end
            draw(shot,shot.sampleTarget,shot.sumTarget,weight,3)
            if shot.rawTarget then draw(shot,shot.rawTarget,shot.rawSumTarget,weight,3) end
            if i==0 then extinguish(shot) end
        end
        if elapsed<shot.duration then sample(shot,finish,rotation) end
    end

    function motion.tick(shot, now)
        local elapsed = math.min(shot.duration,math.max(0,now - shot.startedAt))
        local dt = elapsed - shot.accumulated
        if dt > 0 and (elapsed == shot.duration or dt >= (shot.interval or sampleInterval)) then
            integrate(shot,dt,elapsed)
            shot.accumulated = elapsed
        end
        return elapsed == shot.duration, shot.duration - elapsed
    end

    -- The engine reads back the target and queues encoding on its image
    -- workers. Keep the targets alive until the corresponding files validate.
    local function export(rt,path,format)
        local lib=ue.object("/Script/ImageWriteQueue.Default__ImageWriteBlueprintLibrary")
        ue.call("/Script/ImageWriteQueue.ImageWriteBlueprintLibrary:ExportToDisk",lib,rt,path,
            {Format=format,CompressionQuality=format==0 and -1 or 0,bOverwriteFile=false,bAsync=true})
    end

    function motion.resolve(shot)
        extinguish(shot)
        local source=shot.sumTarget or shot.sampleTarget
        if shot.png then
            draw(shot,source,shot.outputTarget,1,0)
        end
    end

    function motion.save(shot)
        local source=shot.sumTarget or shot.sampleTarget
        if shot.png then export(shot.outputTarget,shot.partPath,0) end
        if shot.exr then
            local raw=shot.rawSumTarget or shot.rawTarget or source
            export(raw,shot.exrPartPath,3)
        end
    end

    function motion.release(shot)
        if ue.valid(shot.actor) then ue.call(actorPath.."K2_DestroyActor",shot.actor) end
        local lib = ue.object(rendering)
        for _,name in ipairs({"sampleTarget","sumTarget","outputTarget","rawTarget","rawSumTarget"}) do
            local rt=shot[name]
            if ue.valid(rt) then lib:ReleaseRenderTarget2D(rt) end
            shot[name]=nil
        end
        shot.actor,shot.capture,shot.rawCapture,shot.light = nil,nil,nil,nil
        shot.location,shot.rotation=nil,nil
    end

    return motion
end
