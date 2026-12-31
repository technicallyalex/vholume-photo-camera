-- The eyepiece has its own low-resolution view along the physical lens.
-- The rear LCD remains available for the controls and Studio.
local directory=assert(debug.getinfo(1,'S').source:match('^@(.+[\\/])'))
return function(ue, configure)
    local finder = {}
    local actor = '/Script/Engine.Actor:'
    local scene = '/Script/Engine.SceneComponent:'
    local capture = '/Script/Engine.SceneCaptureComponent2D'
    local primitive = '/Script/Engine.PrimitiveComponent:'
    local material = '/Script/Engine.MaterialInstanceDynamic:'
    local frameInterval = 1 / 60
    local clockTolerance = .00075
    local black = {R=0,G=0,B=0,A=1}
    local identity = {
        Rotation={X=0,Y=0,Z=0,W=1}, Translation={X=0,Y=0,Z=0}, Scale3D={X=1,Y=1,Z=1},
    }

    local function attach(body, component, position, rotation)
        ue.call(scene..'SetMobility',component,2)
        assert(ue.call(scene..'K2_AttachToComponent',component,body.root,FName('None'),0,0,0,false),
            'Cannot attach live viewfinder')
        ue.call(scene..'K2_SetRelativeLocationAndRotation',component,position,rotation,false,ue.discardHit(),true)
    end

    -- Fit a level rectangle inside the moving eyepiece. Only the panel
    -- transform changes during a turn, never the texture allocation.
    function finder.halfWidth(aspect,angle)
        local c,s=math.cos(angle),math.sin(angle)
        return math.min(1.1/(c+s/aspect),.61875/(s+c/aspect))
    end

    local function resize(active, feed, aspect, detail)
        local w,h=320,180
        if aspect<1 then w,h=h,w end
        local width = math.min(w, math.floor(h * aspect + .5))
        local height = math.min(h, math.floor(w / aspect + .5))
        local target = ue.object('/Script/Engine.Default__KismetRenderingLibrary'):CreateRenderTarget2D(
            active.pc,width*detail,height*detail,6,black,false,false)
        assert(ue.valid(target),'Live viewfinder texture unavailable')
        feed.capture.TextureTarget = target
        ue.call(material..'SetTextureParameterValue',feed.material,FName('SlateUI'),target)
        feed.turn=nil
        feed.target = target
        feed.aspect = aspect
        feed.detail = detail
    end

    local function create(active, body)
        -- Allocate and disable automatic capture before registering the component.
        local feed = {}
        body.finderFeed = feed
        feed.capture = ue.call(actor..'AddComponentByClass',body.actor,ue.object(capture),true,identity,true)
        assert(ue.valid(feed.capture),'Live viewfinder capture unavailable')
        feed.capture.bCaptureEveryFrame = false
        feed.capture.bCaptureOnMovement = false
        feed.capture.bAlwaysPersistRenderingState = true
        -- The glass is drawn into the main scene before its tone mapper.
        -- Feed it scene-linear HDR so the player's exposure, atmosphere
        -- and color grade survive a single display transform. The glass
        -- owns its opacity, so scene alpha must not cut holes in the sky.
        feed.capture.CaptureSource = 1 -- SCS_SceneColorHDRNoAlpha
        ue.call(actor..'FinishAddComponent',body.actor,feed.capture,true,identity)
        attach(body,feed.capture,{X=7.5,Y=0,Z=-.3},{Pitch=0,Yaw=0,Roll=0})

        feed.panel = ue.call(actor..'AddComponentByClass',body.actor,
            ue.object('/Script/Engine.StaticMeshComponent'),true,identity,false)
        assert(ue.valid(feed.panel),'Live viewfinder surface unavailable')
        configure(feed.panel)
        attach(body,feed.panel,{X=-3.34,Y=0,Z=4.5},{Pitch=0,Yaw=90,Roll=90})
        local plane = ue.load('/Engine/BasicShapes/Plane.Plane')
        assert(ue.valid(plane) and ue.call('/Script/Engine.StaticMeshComponent:SetStaticMesh',feed.panel,plane),
            'Live viewfinder plane unavailable')
        -- The translucent widget pass composites after foreground DOF.
        -- Keep the eyepiece solid, with the shell still in the opaque pass.
        local shader = ue.load('/Engine/EngineMaterials/Widget3DPassThrough.Widget3DPassThrough')
        feed.translucent=ue.valid(shader)
        if not feed.translucent then
            shader=ue.load('/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque')
        end
        assert(ue.valid(shader),'Live viewfinder material unavailable')
        feed.material = ue.call(primitive..'CreateDynamicMaterialInstance',feed.panel,0,shader,FName('LiveViewfinder'))
        assert(ue.valid(feed.material),'Cannot create live viewfinder material')
        ue.call(material..'SetVectorParameterValue',feed.material,FName('TintColorAndOpacity'),{R=1,G=1,B=1,A=1})
        ue.call(material..'SetScalarParameterValue',feed.material,FName('OpacityFromTexture'),0)
        -- A separate translucent layer shades the glass only. It is never
        -- baked into the capture target or the full-screen finder.
        if feed.translucent then
            local shade=ue.call(actor..'AddComponentByClass',body.actor,
                ue.object('/Script/Engine.StaticMeshComponent'),true,identity,false)
            assert(ue.valid(shade),'Eyepiece shade unavailable')
            configure(shade)
            attach(body,shade,{X=-3.37,Y=0,Z=4.5},{Pitch=0,Yaw=90,Roll=90})
            assert(ue.call('/Script/Engine.StaticMeshComponent:SetStaticMesh',shade,plane),'Eyepiece shade plane unavailable')
            local tint=ue.call(primitive..'CreateDynamicMaterialInstance',shade,0,shader,FName('EyepieceShade'))
            local texture=ue.finderTexture and ue.finderTexture(active.pc,'Camera/eyepiece-shade')
                or ue.object('/Script/Engine.Default__KismetRenderingLibrary'):ImportFileAsTexture2D(
                    active.pc,directory..'../Assets/Camera/eyepiece-shade.png')
            assert(ue.valid(tint) and ue.valid(texture),'Eyepiece shade material unavailable')
            ue.call(material..'SetTextureParameterValue',tint,FName('SlateUI'),texture)
            ue.call(material..'SetScalarParameterValue',tint,FName('OpacityFromTexture'),1)
            shade.TranslucencySortPriority=1
            feed.shade,feed.shadeMaterial=shade,tint
        end
        ue.call('/Script/Engine.SceneCaptureComponent:HideActorComponents',feed.capture,body.actor,true)
        ue.call('/Script/Engine.SceneCaptureComponent:HideActorComponents',feed.capture,active.pawn,true)
        return feed
    end

    function finder.release(body)
        local feed = body.finderFeed
        body.finderFeed = nil
        if not feed then return end
        if ue.valid(feed.capture) then feed.capture.TextureTarget = nil end
        if ue.valid(feed.panel) then ue.call(scene..'SetVisibility',feed.panel,false,false) end
        if ue.valid(feed.shade) then ue.call(scene..'SetVisibility',feed.shade,false,false) end
    end

    function finder.tick(active, body, now)
        local fov, aspect = active.previewFov, active.previewAspect
        local feed = body.finderFeed
        local zoom=body.zoom or 0
        local detail=zoom>0 and 3 or 1
        local sameFraming = feed and feed.fov == fov and feed.aspect == aspect
            and feed.detail==detail and ue.valid(feed.target)
        local turn=body.turn or 0
        if sameFraming and turn==feed.turn and zoom==0 and not feed.atEye and now + clockTolerance < feed.nextFrame then return end
        feed = feed or create(active,body)
        assert(ue.valid(feed.capture) and ue.valid(feed.panel) and ue.valid(feed.material),
            'Live viewfinder left the world')
        if feed.aspect ~= aspect or feed.detail~=detail or not ue.valid(feed.target) then
            resize(active,feed,aspect,detail)
        end
        local turning=turn~=feed.turn
        if turning then
            local width=.02*finder.halfWidth(aspect,math.rad(turn))
            ue.call(scene..'K2_SetRelativeLocationAndRotation',feed.panel,
                {X=-3.34,Y=0,Z=4.5},{Pitch=turn,Yaw=90,Roll=90},false,ue.discardHit(),true)
            ue.call(scene..'SetRelativeScale3D',feed.panel,{X=width,Y=width/aspect,Z=1})
            if feed.shade then
                ue.call(scene..'K2_SetRelativeLocationAndRotation',feed.shade,
                    {X=-3.37,Y=0,Z=4.5},{Pitch=turn,Yaw=90,Roll=90},false,ue.discardHit(),true)
                ue.call(scene..'SetRelativeScale3D',feed.shade,{X=width,Y=width/aspect,Z=1})
            end
            feed.turn=turn
        end
        if feed.shade then
            local opacity=math.max(0,1-zoom*3)
            if opacity~=feed.shadeOpacity then
                ue.call(material..'SetVectorParameterValue',feed.shadeMaterial,FName('TintColorAndOpacity'),
                    {R=1,G=1,B=1,A=opacity})
                feed.shadeOpacity=opacity
            end
        end
        -- As the glass reaches the eye, sample from the actual viewpoint.
        -- Invert the model's zoom so parallax never follows the enlarged prop.
        if zoom>0 or feed.atEye or turning then
            local m=body.magnification or 1
            local t=math.min(1,zoom*3)
            ue.call(scene..'K2_SetRelativeLocationAndRotation',feed.capture,
                {X=-3.34+(10.84-22.5*t)/m,Y=0,Z=4.5-4.8*(1-t)/m},
                {Pitch=0,Yaw=0,Roll=-turn},false,ue.discardHit(),true)
            ue.call(material..'SetVectorParameterValue',feed.material,FName('TintColorAndOpacity'),
                {R=1,G=1,B=1,A=body.finderAlpha or 1})
            feed.atEye=zoom>0
        end
        -- previewFov already uses the film gate's horizontal width, including
        -- portrait crops. A second aspect correction widens the glass view.
        if not sameFraming then
            feed.capture.FOVAngle = fov
        end
        ue.call(capture..':CaptureScene',feed.capture)
        feed.fov = fov
        -- Carry the deadline across frames so the refresh rate does not
        -- round down again at each capture. Never queue catch-up captures.
        local deadline = sameFraming and feed.nextFrame or now
        if now - deadline >= frameInterval then deadline = now end
        feed.nextFrame = deadline + frameInterval
    end

    return finder
end
