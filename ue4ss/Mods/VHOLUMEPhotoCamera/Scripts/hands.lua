-- Pose a private copy of the game's articulated hands. Never alter the pawn's
-- mesh, animation instance, bones, materials or source assets.
return function(ue)
    local hands = {}
    local skin = "/Script/Engine.SkinnedMeshComponent:"
    local pose = "/Script/Engine.PoseableMeshComponent:"
    local scene = "/Script/Engine.SceneComponent:"
    local atan2=math.atan2 or math.atan
    local function add(a,b) return {X=a.X+b.X,Y=a.Y+b.Y,Z=a.Z+b.Z} end
    local function sub(a,b) return {X=a.X-b.X,Y=a.Y-b.Y,Z=a.Z-b.Z} end
    local function mul(a,s) return {X=a.X*s,Y=a.Y*s,Z=a.Z*s} end
    local function dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
    local function cross(a,b) return {X=a.Y*b.Z-a.Z*b.Y,Y=a.Z*b.X-a.X*b.Z,Z=a.X*b.Y-a.Y*b.X} end
    local function length(a) return math.sqrt(dot(a,a)) end
    local function unit(a)
        local n=length(a);assert(n>1e-7,"Degenerate hand rig vector")
        return mul(a,1/n)
    end
    local function inverse(q) return {X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W} end
    local function product(a,b)
        return {X=a.W*b.X+a.X*b.W+a.Y*b.Z-a.Z*b.Y,
            Y=a.W*b.Y-a.X*b.Z+a.Y*b.W+a.Z*b.X,
            Z=a.W*b.Z+a.X*b.Y-a.Y*b.X+a.Z*b.W,
            W=a.W*b.W-a.X*b.X-a.Y*b.Y-a.Z*b.Z}
    end
    local function rotate(q,v)
        local t=mul(cross(q,v),2)
        return add(v,add(mul(t,q.W),cross(q,t)))
    end
    local function axisAngle(axis,angle)
        axis=unit(axis);local s=math.sin(angle/2)
        return {X=axis.X*s,Y=axis.Y*s,Z=axis.Z*s,W=math.cos(angle/2)}
    end
    local function between(a,b)
        a,b=unit(a),unit(b)
        local d=math.max(-1,math.min(1,dot(a,b)))
        if d<-.99999 then
            local axis=cross(a,math.abs(a.Z)<.9 and {X=0,Y=0,Z=1} or {X=0,Y=1,Z=0})
            return axisAngle(axis,math.pi)
        end
        local c=cross(a,b);local n=math.sqrt(2*(1+d))
        return {X=c.X/n,Y=c.Y/n,Z=c.Z/n,W=n/2}
    end
    -- Two-bone IK with an explicit elbow pole and preserved segment lengths.
    function hands.solve(shoulder,elbow,wrist,target,pole)
        local a,b=length(sub(elbow,shoulder)),length(sub(wrist,elbow))
        assert(a>1e-4 and b>1e-4,"Hand rig has zero-length arm bones")
        local direction=unit(sub(target,shoulder))
        local distance=math.max(math.abs(a-b)+.001,math.min(a+b-.001,length(sub(target,shoulder))))
        local side=sub(pole,shoulder)
        side=sub(side,mul(direction,dot(side,direction)))
        if length(side)<1e-6 then side=cross(direction,{X=0,Y=0,Z=1}) end
        if length(side)<1e-6 then side=cross(direction,{X=0,Y=1,Z=0}) end
        local along=(a*a-b*b+distance*distance)/(2*distance)
        local height=math.sqrt(math.max(0,a*a-along*along))
        return add(shoulder,add(mul(direction,along),mul(unit(side),height))),add(shoulder,mul(direction,distance))
    end

    -- Robert faces +Y (right arm on negative X). Rotate it -90 degrees and keep its torso behind
    -- the eye. Targets below are in the physical camera body's local space.
    local meshScale=.75
    local offset={X=-1,Y=-2,Z=-123}
    local function toRig(p) p=mul(sub(p,offset),1/meshScale);return {X=-p.Y,Y=p.X,Z=p.Z} end
    local function dirRig(p) return {X=-p.Y,Y=p.X,Z=p.Z} end
    local function dirRigRotation(q) return {X=-q.Y,Y=q.X,Z=q.Z,W=q.W} end
    local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
    local function name(value) return type(value)=="string" and value or value:ToString() end

    local fitted
    -- The cooked skeleton is immutable. Keep only the numeric reference
    -- pose, never the warm-up component, its materials or borrowed structs.
    local reference
    function hands.create(body,root,configure,prepareOnly)
        local asset=ue.load("/Game/Characters/Robert/RobertSkinny/SK_RobertSkinny.SK_RobertSkinny")
        assert(ue.valid(asset),"Articulated player hand mesh unavailable")
        local mesh=ue.call("/Script/Engine.Actor:AddComponentByClass",body.actor,
            ue.object("/Script/Engine.PoseableMeshComponent"),true,identity,false)
        assert(ue.valid(mesh),"Cannot create camera hands")
        body.hands={mesh=mesh,bones={},order={},arms={}}
        configure(mesh)
        assert(ue.call(scene.."K2_AttachToComponent",mesh,root,FName("None"),0,0,0,false),"Cannot attach camera hands")
        ue.call(scene.."K2_SetRelativeLocationAndRotation",mesh,offset,{Pitch=0,Yaw=-90,Roll=0},false,ue.discardHit(),true)
        ue.call(scene..'SetRelativeScale3D',mesh,{X=meshScale,Y=meshScale,Z=meshScale})
        ue.call(skin.."SetSkinnedAssetAndUpdate",mesh,asset,true)
        ue.call(skin.."SetForcedLOD",mesh,1)
        local kept,slots=0,{}
        local materials=asset.Materials
        for index=1,#materials do
            local slot=name(materials[index].MaterialSlotName)
            local visible=slot=="SkinnyHands" or slot=="SkinnyJacket"
            if visible then kept=kept+1;slots[#slots+1]=index-1 end
            for lod=0,ue.call(skin.."GetNumLODs",mesh)-1 do
                ue.call(skin.."ShowMaterialSection",mesh,index-1,-1,visible,lod)
            end
        end
        assert(kept==2,"Player hand and sleeve sections changed")
        local h=body.hands
        -- Reuse a cooked opaque character shader with Robert's own atlas.
        -- The stock skinny material dithers/fades close to the camera.
        local opaque=ue.load('/Game/Characters/Robert/Mi_RobertBodyBoudim.Mi_RobertBodyBoudim')
        local atlas=ue.load('/Game/Characters/Robert/RobertSkinny/T_2026_Robert_03.T_2026_Robert_03')
        assert(ue.valid(opaque) and ue.valid(atlas) and ue.valid(opaque.Parent) and opaque.Parent.BlendMode==0,
            'Opaque character material unavailable')
        local primitive='/Script/Engine.PrimitiveComponent:'
        h.material=ue.call(primitive..'CreateDynamicMaterialInstance',mesh,slots[1],opaque,FName('CameraRightHand'))
        assert(ue.valid(h.material),'Cannot shade the camera hand')
        ue.call('/Script/Engine.MaterialInstanceDynamic:SetTextureParameterValue',h.material,FName('Texture'),atlas)
        ue.call('/Script/Engine.MaterialInstanceDynamic:SetVectorParameterValue',h.material,FName('Albedo Tint'),{R=1,G=1,B=1,A=1})
        for i=2,#slots do ue.call(primitive..'SetMaterial',mesh,slots[i],h.material) end
        local count=ue.call(skin.."GetNumBones",mesh)
        assert(count>20 and count<=512,"Unexpected player hand skeleton")
        local key=asset.GetAddress and asset:GetAddress()
        if key and reference and reference.key==key and #reference.order==count then
            h.bones,h.order=reference.bones,reference.order
            h.forward,h.normal=reference.forward,reference.normal
            ue.call(skin..'HideBoneByName',mesh,FName('clavicle_l'),0)
            if prepareOnly then h.mesh,h.material=nil,nil;return h end
            hands.tick(body,1,{position={X=30,Y=6,Z=-6},rotation={Pitch=-6,Yaw=0,Roll=-5}})
            return
        end
        for i=0,count-1 do
            local n=name(ue.call(skin.."GetBoneName",mesh,i))
            local parent=name(ue.call(skin.."GetParentBone",mesh,FName(n)))
            local ref=ue.call(pose.."GetBoneTransformByName",mesh,FName(n),1)
            if prepareOnly then
                -- Only numbers survive disposal of the hidden component.
                local p,q=ref.Translation,ref.Rotation
                ref={Translation={X=p.X,Y=p.Y,Z=p.Z},Rotation={X=q.X,Y=q.Y,Z=q.Z,W=q.W}}
            end
            h.bones[n]={ref=ref,parent=parent};h.order[#h.order+1]=n
        end
        local middle,index,little=h.bones.middle_01_r,h.bones.index_01_r,h.bones.pinky_01_r
        assert(middle and index and little,'Finger bones unavailable')
        h.forward=unit(sub(middle.ref.Translation,h.bones.hand_r.ref.Translation))
        h.normal=unit(cross(sub(index.ref.Translation,little.ref.Translation),h.forward))
        for _,n in ipairs(h.order) do
            local bone=h.bones[n];local parent=h.bones[bone.parent]
            if parent then
                bone.localPosition=rotate(inverse(parent.ref.Rotation),sub(bone.ref.Translation,parent.ref.Translation))
                bone.localRotation=product(inverse(parent.ref.Rotation),bone.ref.Rotation)
            end
            local side=n:match("_([lr])$")
            local inherited=parent and parent.arm
            bone.arm=n=="upperarm_r" and side or inherited
        end
        assert(h.bones.clavicle_l,'Left arm visibility bone unavailable')
        ue.call(skin..'HideBoneByName',mesh,FName('clavicle_l'),0)
        if prepareOnly then
            if key then
                reference={key=key,bones=h.bones,order=h.order,forward=h.forward,normal=h.normal}
            end
            h.mesh,h.material=nil,nil
            return h
        end
        hands.tick(body,1,{position={X=30,Y=6,Z=-6},rotation={Pitch=-6,Yaw=0,Roll=-5}})
    end

    local function blend(a,b,t)
        local d=a.X*b.X+a.Y*b.Y+a.Z*b.Z+a.W*b.W
        if d<0 then b={X=-b.X,Y=-b.Y,Z=-b.Z,W=-b.W};d=-d end
        local x,y=1-t,t
        if d<.9995 then
            local angle=math.acos(math.max(-1,math.min(1,d)));local sn=math.sin(angle)
            x,y=math.sin((1-t)*angle)/sn,math.sin(t*angle)/sn
        end
        local q={X=a.X*x+b.X*y,Y=a.Y*x+b.Y*y,Z=a.Z*x+b.Z*y,W=a.W*x+b.W*y}
        local n=math.sqrt(q.X*q.X+q.Y*q.Y+q.Z*q.Z+q.W*q.W)
        return {X=q.X/n,Y=q.Y/n,Z=q.Z/n,W=q.W/n}
    end
    local function orientation(r)
        return product(product(axisAngle({X=0,Y=0,Z=1},math.rad(r.Yaw)),
            axisAngle({X=0,Y=1,Z=0},-math.rad(r.Pitch))),axisAngle({X=1,Y=0,Z=0},-math.rad(r.Roll)))
    end
    -- Seat the palm against the right grip, with a high diagonal thumb brace
    -- beside the top plate and a curled index pad over the shutter.
    local wristPoint={X=-6.9,Y=9.8,Z=-.6}
    local contacts={
        index={X=.1,Y=4.7,Z=5.48},
        middle={X=3.24,Y=4.86,Z=.58},
        ring={X=3.2,Y=5.15,Z=-1.1},
        pinky={X=3.13,Y=5.7,Z=-2.65},
        thumb={X=-3.42,Y=4.17,Z=4.08},
    }
    local fingers={'thumb','index','middle','ring','pinky'}
    local function chainPose(h,hand,locals,chain)
        local transforms={hand_r=hand}
        for _,n in ipairs(chain or h.order) do
            local b=h.bones[n];local parent=transforms[b.parent]
            if parent then
                transforms[n]={Translation=add(parent.Translation,rotate(parent.Rotation,b.localPosition)),
                    Rotation=product(parent.Rotation,locals[n] or b.localRotation),Scale3D=b.ref.Scale3D}
            end
        end
        return transforms
    end
    local function tip(h,transforms,finger)
        local b=h.bones[finger..'_03_r'];local prev=h.bones[finger..'_02_r']
        local t=transforms[finger..'_03_r']
        local tail=mul(rotate(inverse(b.ref.Rotation),sub(b.ref.Translation,prev.ref.Translation)),.75)
        return add(t.Translation,rotate(t.Rotation,tail))
    end
    -- Fit each articulated finger to the camera's actual shutter/grip surfaces.
    -- CCD changes local rotations only: every phalanx keeps its original length.
    local function fit(h,hand,target,padTargets,preparing)
        local locals={}
        -- Each solver iteration only changes one finger. Follow its actual
        -- parents up to the palm, including any intermediate helper bones.
        local chains={}
        for _,finger in ipairs(fingers) do
            local n=finger..'_03_r'
            local chain={}
            while n~='hand_r' do
                assert(h.bones[n] and #chain<#h.order,'Invalid finger chain')
                table.insert(chain,1,n)
                n=h.bones[n].parent
            end
            chains[finger]=chain
        end
        h.hingeAngles={}
        for _,finger in ipairs({'thumb'}) do
            for iteration=1,28 do
                if preparing and iteration%12==0 then coroutine.yield() end
                for joint=3,1,-1 do
                    local n=finger..'_0'..joint..'_r';local b=h.bones[n]
                    local t=chainPose(h,hand,locals,chains[finger]);local current=t[n]
                    local a,c=sub(tip(h,t,finger),current.Translation),sub(target[finger],current.Translation)
                    if length(a)>1e-5 and length(c)>1e-5 then
                        local delta=between(a,c)
                        -- Small iterations and bounded joint deviation prevent
                        -- a distal joint folding back through the palm.
                        delta=blend({X=0,Y=0,Z=0,W=1},delta,.55)
                        local rotation=product(inverse(t[b.parent].Rotation),product(delta,current.Rotation))
                        local relative=product(inverse(b.localRotation),rotation)
                        local angle=2*math.acos(math.min(1,math.abs(relative.W)))
                        local limit=math.rad(finger=='thumb' and 125 or joint==1 and 95 or 100)
                        if angle>limit then rotation=blend(b.localRotation,rotation,limit/angle) end
                        locals[n]=rotation
                    end
                end
            end
        end
        -- Each finger has an MCP bend/splay and two flexion hinges. Only the
        -- thumb retains full opposition. Arbitrary ball-joint CCD can reach a
        -- point while turning the finger pads away from the camera.
        for _,finger in ipairs({'index','middle','ring','pinky'}) do
            local parameters={}
            for joint=1,3 do
                local n=finger..'_0'..joint..'_r';local b=h.bones[n]
                local nextBone=h.bones[finger..'_0'..math.min(3,joint+1)..'_r']
                local previous=h.bones[finger..'_0'..math.max(1,joint-1)..'_r']
                local direction=joint==3 and sub(b.ref.Translation,previous.ref.Translation) or sub(nextBone.ref.Translation,b.ref.Translation)
                parameters[joint]={flex=math.rad(25),splay=0,
                    axis=rotate(inverse(b.ref.Rotation),unit(cross(h.normal,unit(direction)))),
                    side=rotate(inverse(b.ref.Rotation),h.normal)}
            end
            local function rotation(joint)
                local n=finger..'_0'..joint..'_r';local p=parameters[joint]
                return product(h.bones[n].localRotation,product(axisAngle(p.side,p.splay),axisAngle(p.axis,p.flex)))
            end
            for joint=1,3 do locals[finger..'_0'..joint..'_r']=rotation(joint) end
            for iteration=1,55 do
                if preparing and iteration%12==0 then coroutine.yield() end
                for joint=3,1,-1 do
                    for pass=1,(joint==1 and 2 or 1) do
                        local n=finger..'_0'..joint..'_r';local b=h.bones[n];local parameter=parameters[joint]
                        local transforms=chainPose(h,hand,locals,chains[finger]);local current=transforms[n]
                        local base=product(transforms[b.parent].Rotation,b.localRotation)
                        local axis=pass==2 and rotate(base,parameter.side)
                            or rotate(product(base,axisAngle(parameter.side,parameter.splay)),parameter.axis)
                        local a,c=sub(tip(h,transforms,finger),current.Translation),sub(target[finger],current.Translation)
                        local distal=h.bones[finger..'_03_r'];local endPose=transforms[finger..'_03_r']
                        local normal=rotate(endPose.Rotation,rotate(inverse(distal.ref.Rotation),mul(h.normal,-1)))
                        local desired=padTargets[finger]
                        local weight=1.4/(meshScale*meshScale)
                        local numerator=dot(axis,cross(a,c))+weight*dot(axis,cross(normal,desired))
                        local denominator=dot(a,c)-dot(a,axis)*dot(c,axis)
                            +weight*(dot(normal,desired)-dot(normal,axis)*dot(desired,axis))
                        local delta=math.max(-.30,math.min(.30,atan2(numerator,denominator)*.7))
                        if pass==2 then
                            local minimum=math.rad(finger=='index' and -47 or -18)
                            parameter.splay=math.max(minimum,math.min(math.rad(28),parameter.splay+delta))
                        else
                            -- Spread the curl across both joints so the end
                            -- does not hook around a straight middle segment.
                            local minimum=math.rad(joint==1 and -10 or joint==2 and 10 or 0)
                            local maximum=math.rad(joint==1 and 90 or joint==2 and 105 or 67)
                            parameter.flex=math.max(minimum,math.min(maximum,parameter.flex+delta))
                        end
                        locals[n]=rotation(joint)
                    end
                end
            end
            h.hingeAngles[finger]={}
            for joint=1,3 do h.hingeAngles[finger][joint]={bend=math.deg(parameters[joint].flex),splay=math.deg(parameters[joint].splay)} end
        end
        return locals
    end
    function hands.prepare(h)
        hands.tick({hands=h},1,{position={X=30,Y=6,Z=-6},rotation={Pitch=-6,Yaw=0,Roll=-5}},nil,true)
    end
    -- Stagger the index and thumb so one stays planted as the other shifts.
    local function adjustment(h,frame,motion)
        if not motion or not motion.time or (frame.carry or 0)<.99 then
            h.nextShift=nil
            return 0
        end
        local now=motion.time
        if not h.nextShift then h.nextShift=now+5.5 end
        local elapsed=now-h.nextShift
        if elapsed<0 then return 0 end
        if elapsed>=1 then
            h.shifts=(h.shifts or 0)+1
            h.nextShift=now+6+(h.shifts*3.71)%5
            return 0
        end
        return elapsed
    end

    local function pulse(t)
        if t<=0 or t>=1 then return 0 end
        return math.sin(math.pi*t)^2
    end

    function hands.tick(body,grip,frame,motion,preparing)
        local h=body.hands
        if not h then return end
        assert(preparing or ue.valid(h.mesh),'Camera hands left the world')
        frame=frame or h.frame;assert(frame,'Camera grip frame missing')
        local swing=motion and (motion.swing or math.sin(2*math.pi*motion.phase)*motion.weight) or 0
        -- View rotation is inherited from the parent. At rest or inspecting
        -- settings the camera-relative rig does not need another IK solve.
        local prev=h.frame
        local shift=adjustment(h,frame,motion)
        if h.updateArm and prev and shift==h.lastShift and grip==h.lastGrip and frame.lift==prev.lift
                and frame.inspect==prev.inspect and frame.carry==prev.carry and frame.portrait==prev.portrait
                and math.abs(swing-h.lastSwing)<1e-6 and ue.valid(h.operator) and ue.valid(h.glove) then
            local a,b,c,d=frame.position,prev.position,frame.rotation,prev.rotation
            if math.abs(a.X-b.X)+math.abs(a.Y-b.Y)+math.abs(a.Z-b.Z)<1e-6
                    and math.abs(c.Pitch-d.Pitch)+math.abs(c.Yaw-d.Yaw)+math.abs(c.Roll-d.Roll)<1e-6 then
                return
            end
        end
        h.frame,h.lastSwing,h.lastGrip=frame,swing,grip
        h.lastShift=shift
        local q=orientation(frame.rotation)
        local function point(v) return toRig(add(frame.position,rotate(q,v))) end
        local function direction(v) return dirRig(rotate(q,v)) end
        local upper,lower,hand=h.bones.upperarm_r,h.bones.lowerarm_r,h.bones.hand_r
        local target=point(wristPoint)
        local pole=toRig({X=0,Y=28+2*swing,Z=-30-2*swing})
        -- Transport the entire settled arm in the camera's rotating frame.
        -- Preserve the elbow plane while solving the two fixed bone lengths.
        -- Return to the free elbow pole on approach to the eye and in Studio.
        local carry=h.readyArm and frame.carry or 0
        local turn
        if carry>0 then
            local ready=h.readyArm
            turn=product(dirRigRotation(q),inverse(ready.rotation))
            local side=rotate(turn,ready.elbowFromWrist)
            local axis=unit(sub(target,upper.ref.Translation))
            side=rotate(axisAngle(axis,math.rad(2.5)*swing),side)
            local free=sub(pole,upper.ref.Translation)
            local function radial(v) return sub(v,mul(axis,dot(axis,v))) end
            local old,new=radial(free),radial(side)
            if length(old)>1e-5 and length(new)>1e-5 then
                local swivel=atan2(dot(axis,cross(old,new)),dot(old,new))
                -- With the grip underneath the lens, keep the elbow on
                -- the player's right instead of sweeping it across the body.
                local follow=carry*(1-.65*(frame.portrait or 0))
                pole=add(upper.ref.Translation,rotate(axisAngle(axis,follow*swivel),old))
            end
        end
        local elbow,wrist=hands.solve(upper.ref.Translation,lower.ref.Translation,hand.ref.Translation,target,pole)
        -- Tilt toward the shutter so the index reaches from the palm with a
        -- gentle arc. The palm turns inward to keep the thumb behind the LCD.
        local forward=unit(direction({X=1,Y=-.17,Z=.21}))
        -- The cross(index-minus-pinky, forward) basis points dorsally on the
        -- right hand. Index is above pinky when this faces outward (+Y).
        local normal=direction({X=-.13,Y=1,Z=-.11})
        local align=between(h.forward,forward)
        local rotated=rotate(align,h.normal)
        local projected=unit(sub(normal,mul(forward,dot(normal,forward))))
        local angle=atan2(dot(cross(rotated,projected),forward),dot(rotated,projected))
        local palm=product(axisAngle(forward,angle),align)
        local handPose={Rotation=product(palm,hand.ref.Rotation),Translation=wrist,Scale3D=hand.ref.Scale3D}
        local targetPoints={};for finger,p in pairs(contacts) do targetPoints[finger]=point(p) end
        local padTargets={index=direction({X=0,Y=0,Z=-1}),middle=direction({X=-1,Y=0,Z=0}),
            ring=direction({X=-1,Y=0,Z=0}),pinky=direction({X=-.70710678,Y=-.70710678,Z=0})}
        if not h.closed then
            -- The first pose is always the neutral closed grip. Reuse the
            -- fitted joint angles only for an identical reference skeleton.
            local parts={}
            for _,n in ipairs(h.order) do
                local b=h.bones[n]
                if b.arm then
                    local p,r=b.ref.Translation,b.ref.Rotation
                    parts[#parts+1]=table.concat({n,b.parent,p.X,p.Y,p.Z,r.X,r.Y,r.Z,r.W},',')
                end
            end
            local key=table.concat(parts,';')
            h.bindingKey=key
            if fitted and fitted.key==key then
                h.closed,h.hingeAngles=fitted.closed,fitted.angles
            else
                h.closed=fit(h,handPose,targetPoints,padTargets,preparing)
                fitted={key=key,closed=h.closed,angles=h.hingeAngles}
            end
        end
        local locals={}
        grip=math.max(0,math.min(1,grip))
        if preparing then return end
        for n,qc in pairs(h.closed) do locals[n]=blend(h.bones[n].localRotation,qc,grip) end
        local transforms=chainPose(h,handPose,locals)
        -- Pivot the thumb up the camera shoulder for Studio. During the
        -- lift, reach toward the finder and settle the index on the release.
        local function pivot(finger,bone,degrees)
            if degrees==0 then return end
            local axis=direction({X=1,Y=0,Z=0})
            local center=transforms[bone].Translation
            local parent=transforms[h.bones[bone].parent].Rotation
            local angle=math.rad(degrees)*grip
            locals[bone]=product(axisAngle(rotate(inverse(parent),axis),angle),locals[bone])
            targetPoints[finger]=add(center,rotate(axisAngle(axis,angle),sub(targetPoints[finger],center)))
        end
        local inspect,lift=frame.inspect or 0,frame.lift or 0
        if inspect>0 or lift>0 or shift>0 then
            pivot('thumb','thumb_01_r',-13*inspect+4*lift-4*pulse((shift-.35)/.65))
            pivot('index','index_02_r',3*lift+6*pulse(shift/.62))
            transforms=chainPose(h,handPose,locals)
        end
        local upperQ=product(between(sub(lower.ref.Translation,upper.ref.Translation),sub(elbow,upper.ref.Translation)),upper.ref.Rotation)
        local lowerQ=product(between(sub(hand.ref.Translation,lower.ref.Translation),sub(wrist,elbow)),lower.ref.Rotation)
        -- Share axial pronation with the forearm, instead of putting all of
        -- the sprint bank into a sharply twisted wrist.
        local forearmAxis=unit(sub(wrist,elbow))
        local delta=product(product(palm,lower.ref.Rotation),inverse(lowerQ))
        local projection=dot(delta,forearmAxis)
        local twist={X=forearmAxis.X*projection,Y=forearmAxis.Y*projection,Z=forearmAxis.Z*projection,W=delta.W}
        local magnitude=math.sqrt(projection*projection+delta.W*delta.W)
        if magnitude>1e-5 then
            twist={X=twist.X/magnitude,Y=twist.Y/magnitude,Z=twist.Z/magnitude,W=twist.W/magnitude}
            lowerQ=product(blend({X=0,Y=0,Z=0,W=1},twist,.55),lowerQ)
        end
        if not h.readyArm then
            -- hands.create always samples a neutral, closed grip first.
            h.readyArm={rotation=dirRigRotation(q),upper=upperQ,lower=lowerQ,
                elbowFromWrist=sub(elbow,wrist),upperAxis=sub(elbow,upper.ref.Translation)}
        elseif turn then
            -- Correct only the swing needed to reach the new endpoint.
            -- Transporting both twists avoids winding the cuff at the wrist.
            local ready=h.readyArm
            local function follow(current,neutral,original,solved)
                local correction=between(rotate(turn,original),solved)
                return blend(current,product(correction,product(turn,neutral)),carry)
            end
            upperQ=follow(upperQ,ready.upper,ready.upperAxis,sub(elbow,upper.ref.Translation))
            lowerQ=follow(lowerQ,ready.lower,ready.elbowFromWrist,sub(elbow,wrist))
        end
        transforms.upperarm_r={Rotation=upperQ,Translation=upper.ref.Translation,Scale3D=upper.ref.Scale3D}
        transforms.lowerarm_r={Rotation=lowerQ,Translation=elbow,Scale3D=lower.ref.Scale3D}
        -- Twist helpers follow their forearm instead of retaining the bind pose.
        for _,n in ipairs(h.order) do
            local b=h.bones[n]
            if b.arm and not transforms[n] and transforms[b.parent] then
                local parent=transforms[b.parent]
                transforms[n]={Rotation=product(parent.Rotation,b.localRotation),
                    Translation=add(parent.Translation,rotate(parent.Rotation,b.localPosition)),Scale3D=b.ref.Scale3D}
            end
        end
        h.contactErrors={};h.wristError=length(sub(wrist,target))*meshScale
        h.gripPoints={}
        local function cameraPoint(p)
            local v=add(offset,mul({X=p.Y,Y=-p.X,Z=p.Z},meshScale))
            return rotate(inverse(q),sub(v,frame.position))
        end
        for _,finger in ipairs(fingers) do h.contactErrors[finger]=length(sub(tip(h,transforms,finger),targetPoints[finger]))*meshScale end
        for _,finger in ipairs(fingers) do
            for joint=1,3 do local n=finger..'_0'..joint..'_r';h.gripPoints[n]=cameraPoint(transforms[n].Translation) end
            h.gripPoints[finger..'_tip']=cameraPoint(tip(h,transforms,finger))
        end
        h.pose=transforms
        if h.updateArm then
            local ok,err=pcall(h.updateArm,transforms,grip,inspect,lift,shift)
            if ok then return end
            h.restoreMesh(err)
        end
        for _,n in ipairs(h.order) do
            if h.bones[n].arm then ue.call(pose..'SetBoneTransformByName',h.mesh,FName(n),assert(transforms[n],n),1) end
        end
    end
    return hands
end
