local build=dofile(scripts..'viewmodel.lua')
local calls,actors,logs,meshes={}, {}, {}, {}
local failAt,parts
local previousHook=RegisterHook
local meshPosts={}
function RegisterHook(path,pre,post)
    assert(not meshPosts[path],'mesh cleanup registered twice')
    meshPosts[path]=post
end
local function exerciseCleanup(path,receiver,count)
    local post=assert(meshPosts[path])
    local freed=0
    local function outParam()
        local done=false
        return {set=function(_,value)
            assert(value==nil and not done,'bad release of native mesh input')
            done=true
            freed=freed+1
        end}
    end
    post({get=function() return {GetAddress=function() return -1 end} end},0)
    assert(freed==0,'touched another mesh')
    post({get=function() return receiver end},0,outParam(),outParam(),outParam(),outParam())
    assert(freed==count,'missing mesh array cleanup')
end
local rig=dofile(scripts..'../../../../tests/hand-rig.lua')
local function object(kind)
    return {kind=kind,valid=true,ImportFileAsTexture2D=function() return object('texture') end,
        CreateRenderTarget2D=function(_,_,w,h) return {valid=true,width=w,height=h} end}
end
local ue={valid=function(o) return o~=nil and o.valid==true end, object=object, load=object}
local scratchHit={}
function ue.discardHit() return scratchHit end
ue.load=function(path)
    if path:match('SK_RobertSkinny') then return rig.asset end
    local o=object(path)
    if path:match('Mi_RobertBodyBoudim') then o.Parent=object('opaque material');o.Parent.BlendMode=0 end
    return o
end
function ue.call(path,receiver,...)
    assert(ue.valid(receiver),'dispatch to invalid '..tostring(receiver and receiver.kind))
    local args={...};calls[#calls+1]={path=path,receiver=receiver,args=args}
    local fn=path:match(':([^:]+)$')
    local handled,value=rig.dispatch(fn,receiver,args)
    if handled then return value end
    if fn=='AddComponentByClass' then
        if args[1].kind=='/Script/Engine.StaticMeshComponent' then
            parts=(parts or 0)+1
            if parts==failAt then error('injected component failure') end
        end
        local component=object(args[1].kind)
        function component:GetAddress() return self end
        if args[1].kind=='/Script/Engine.StaticMeshComponent' then meshes[#meshes+1]=component end
        return component
    elseif fn=='CreateDynamicMaterialInstance' then local m=object('material');m.parent=args[2];return m
    elseif fn=='SetTextureParameterValue' then receiver[args[1]]=args[2]
    elseif fn=='SetVectorParameterValue' or fn=='SetScalarParameterValue' then receiver[args[1]]=args[2]
    elseif fn=='SetHiddenInGame' then receiver.hidden=args[1]
    elseif fn=='CreateMeshSection_LinearColor' then
        exerciseCleanup(path,receiver,4)
        assert(#args[2]>100 and #args[2]==#args[4] and #args[2]==#args[5])
        assert(#args[3]%3==0)
        for _,index in ipairs(args[3]) do assert(index>=0 and index<#args[2]) end
        receiver.sections=1;receiver.vertices=#args[2];receiver.triangles=#args[3]/3
    elseif fn=='GetNumSections' then return receiver.sections
    elseif fn=='SetVisibility' then receiver.visible=args[1]
    elseif fn=='SetRelativeScale3D' then receiver.scale=args[1]
    elseif fn=='GetFOVAngle' then return 51.3
    elseif fn=='SetOwner' then receiver.owner=args[1]
    elseif fn=='UpdateMeshSection_LinearColor' then
        assert(not receiver.failed,'simulated mesh upload failure')
        exerciseCleanup(path,receiver,3)
        receiver.uploads=(receiver.uploads or 0)+1
    elseif fn=='SetStaticMesh' then return true
    elseif fn=='K2_AttachToComponent' then receiver.parent=args[1];return true
    elseif fn=='K2_SetRelativeLocationAndRotation' then
        assert(args[3]==false and type(args[4])=='table')
        assert(not receiver.hitScratch or receiver.hitScratch==args[4],'transform allocated another retained sweep table')
        receiver.hitScratch=args[4]
        receiver.transformWrites=(receiver.transformWrites or 0)+1
        receiver.relativeLocation,receiver.relativeRotation=args[1],args[2]
    elseif fn=='GetVelocity' then return receiver.velocity or {X=0,Y=0,Z=0}
    elseif fn=='K2_DestroyActor' then receiver.valid=false
    elseif fn=='CaptureScene' then receiver.samples=(receiver.samples or 0)+1
    elseif fn=='SetActorHiddenInGame' then receiver.hidden=args[1]
    elseif fn=='K2_SetActorLocationAndRotation' then receiver.location,receiver.rotation=args[1],args[2] end
end
local world={}
function world:SpawnActor()
    local a=object('actor');actors[#actors+1]=a;return a
end
local function active()
    return {pawn={valid=true,GetWorld=function() return world end},pc=object('controller'),firstPerson=object('player camera'),
        location={X=100,Y=200,Z=300},rotation={Pitch=0,Yaw=0,Roll=0}}
end
local function pose(a) return a.location,a.rotation end
local function near(a,b) assert(math.abs(a-b)<1e-9,tostring(a)..' ~= '..tostring(b)) end
local vm=build(ue,pose,function(s) logs[#logs+1]=s end)
-- Two overlapping faces on the same plane have undefined depth ordering.
for i,a in ipairs(vm.parts) do
    for j=i+1,#vm.parts do
        local b=vm.parts[j]
        if a[1]=='Cube' and b[1]=='Cube' then
            for axis=1,3 do
                for _,sign in ipairs({-1,1}) do
                    local faceA=a[axis+2]+sign*a[axis+5]/2
                    local faceB=b[axis+2]+sign*b[axis+5]/2
                    if math.abs(faceA-faceB)<1e-6 then
                        local overlap=true
                        for other=1,3 do if other~=axis then
                            local lo=math.max(a[other+2]-a[other+5]/2,b[other+2]-b[other+5]/2)
                            local hi=math.min(a[other+2]+a[other+5]/2,b[other+2]+b[other+5]/2)
                            if hi-lo<=.01 then overlap=false end
                        end end
                        assert(not overlap,'coplanar overlapping camera faces: '..i..' and '..j)
                    end
                end
            end
        end
    end
end
-- A cancelled preload may never resume its stale rig or leak its hidden actor.
local function checkStartup()
    local pawn=active().pawn
    assert(not vm.prepare(pawn))
    assert(not vm.prepare(pawn))
    local first=actors[#actors]
    assert(first.hidden and not first.valid)
    assert(not vm.prepare(pawn))
    vm.cancelPreparation()
    assert(not vm.prepare(pawn))
    assert(actors[#actors]~=first and not actors[#actors].valid)
    local count=#actors
    local steps=0
    while not vm.prepare(pawn) do
        steps=steps+1
        assert(steps<40,'warmup stalled')
    end
    assert(steps>=10,'grip solve was not split across ticks')
    assert(vm.prepare(pawn) and #actors==count,'duplicated preparation')
    vm.cancelPreparation()
    assert(vm.prepare(pawn) and #actors==count,'prepared rig cache lost')
end
checkStartup()
do
    for stop=1,2 do
        local partial=active()
        assert(not vm.buildStep(partial))
        local body=partial.viewmodel
        assert(body.actor.hidden and not body.maskedArm and not body.hands)
        if stop==2 then
            assert(vm.buildStep(partial))
            assert(body.actor.hidden and not body.maskedArm and body.hands)
        end
        vm.release(partial)
        assert(not partial.viewmodel and not body.actor.valid)
        vm.release(partial)
    end
    print('PASS: partial equip remains hidden and can be cancelled at either construction stage.')
end
calls={} -- Count the visible actor separately from the two warmup actors.
print('PASS: bounded grip solve, cancelled startup, hidden actor cleanup and neutral pose reuse.')
local a=active()
vm.play(a,'equip',0);vm.tick(a,0,false)
assert(a.viewmodel.actor.hidden)
vm.tick(a,.23,false)
near(a.viewmodel.position,-.5)
assert(not a.viewmodel.actor.hidden)
vm.tick(a,.46,false)
near(a.viewmodel.position,0)
near(a.viewmodel.actor.location.X,130);near(a.viewmodel.actor.location.Y,206);near(a.viewmodel.actor.location.Z,294)
local count={}
for _,call in ipairs(calls) do
    local fn=call.path:match(':([^:]+)$');count[fn]=(count[fn] or 0)+1
    if fn=='SetReplicates' or fn=='SetActorEnableCollision' or fn=='SetCastShadow'
        or fn=='SetGenerateOverlapEvents' or fn=='SetVisibleInRayTracing' then
        assert(call.args[1]==false,fn)
    elseif fn=='SetOnlyOwnerSee' then assert(call.args[1])
    elseif fn=='SetCollisionEnabled' then assert(call.args[1]==0) end
end
assert(count.SetStaticMesh==#vm.parts and count.CreateDynamicMaterialInstance==7)
assert(count.SetOnlyOwnerSee==#vm.parts+2)
for _,name in ipairs({'metal','leather','trim','rubber'}) do
    local m=a.viewmodel.materials[name]
    assert(m.parent.kind=='/Game/Materials/M_DreamUV_BC.M_DreamUV_BC' and ue.valid(m.Tex),
        'camera finish must use the live-verified mesh-UV parent and its texture sampler')
end
for _,mesh in ipairs(meshes) do
    assert(mesh.bVisibleInReflectionCaptures==false and mesh.bVisibleInRealTimeSkyCaptures==false)
    assert(mesh.bHiddenInSceneCapture and mesh.bAffectDistanceFieldLighting==false
        and mesh.bAffectDynamicIndirectLighting==false)
end
assert(#logs==0)
vm.play(a,'raise',1);vm.tick(a,1.18,false)
near(a.viewmodel.position,.5);assert(not vm.ready(a))
local p=a.viewmodel.position
vm.play(a,'lower',1.18);near(a.viewmodel.move.from,p)
vm.tick(a,2,false);near(a.viewmodel.position,0);assert(not vm.ready(a))
near(vm.duration('raise'),.36);near(vm.duration('lower'),.30)
vm.play(a,'raise',2);vm.tick(a,2.25,false)
assert(not a.viewmodel.actor.hidden and not vm.ready(a),'live glass must stay visible through the push')
vm.tick(a,2.361,false)
assert(vm.ready(a) and a.viewmodel.actor.hidden)
vm.play(a,'lower',3);vm.tick(a,3.15,true)
assert(a.viewmodel.actor.hidden,'capture must hide the body even halfway through lowering')
vm.tick(a,3.301,false);assert(not a.viewmodel.actor.hidden);near(a.viewmodel.position,0)
a.studio={};vm.tick(a,4,false);assert(a.viewmodel.actor.hidden)
a.studio=nil;a.menuOpen=true;vm.tick(a,4.1,false);assert(a.viewmodel.actor.hidden)
a.menuOpen=false;vm.tick(a,4.2,false);assert(not a.viewmodel.actor.hidden)
a.rotation.Yaw=90;vm.tick(a,4.3,false)
near(a.viewmodel.actor.location.X,94);near(a.viewmodel.actor.location.Y,230)
a.rotation.Pitch=90;a.rotation.Yaw=0;vm.tick(a,4.4,false)
near(a.viewmodel.actor.location.X,106);near(a.viewmodel.actor.location.Z,330)
vm.play(a,'stow',5);vm.tick(a,5.38,false)
near(a.viewmodel.position,-1);assert(a.viewmodel.actor.hidden)
local last=a.viewmodel.actor
vm.release(a);assert(a.viewmodel==nil and not last.valid)
local n=#calls;vm.release(a);vm.tick(a,6,false);assert(#calls==n)
print('PASS: camera body construction, local visibility, no collision/shadows, reversal continuity, capture/menu hiding, head-relative pose and idempotent cleanup.')

-- Clock-based poses must agree across frame rates and finish after skipped frames.
for _,fps in ipairs({15,30,60,144}) do
    local b=active();vm.play(b,'equip',0)
    for f=0,math.floor(.46*fps) do vm.tick(b,f/fps,false) end
    vm.tick(b,.46,false);near(b.viewmodel.position,0)
    vm.play(b,'raise',1)
    for f=0,math.floor(.36*fps) do vm.tick(b,1+f/fps,false) end
    vm.tick(b,1.361,false);assert(vm.ready(b) and b.viewmodel.actor.hidden)
    vm.play(b,'stow',2);near(b.viewmodel.move.duration,.56)
    vm.tick(b,2.28,false);near(b.viewmodel.position,0);assert(not b.viewmodel.actor.hidden)
    vm.tick(b,9,false)
    assert(b.viewmodel.position==-1 and b.viewmodel.actor.hidden)
    vm.release(b)
end
local b=active();parts=0;failAt=3
vm.play(b,'equip',0)
assert(b.viewmodel==nil and b.viewmodelFailed and not actors[#actors].valid)
n=#calls;vm.play(b,'raise',1);vm.tick(b,2,false);assert(#calls==n)
failAt=nil
local c=active();vm.play(c,'equip',0);c.viewmodel.actor.valid=false
vm.tick(c,.2,false);assert(c.viewmodelFailed and c.viewmodel==nil)
assert(#logs==2)
local d=active();vm.play(d,'equip',0);local departed=d.viewmodel.actor
d.firstPerson.valid=false
vm.tick(d,.2,false);assert(d.viewmodelFailed and d.viewmodel==nil and not departed.valid)
assert(#logs==3)
print('PASS: 15/30/60/144 FPS, skipped frames, partial-construction failure, departed actor and no stale dispatch/retries.')

-- Equipment follows the final view, including camera shakes applied after the
-- Lua tick. Sampling the unshaken pawn camera adds a second relative bob.
local carried=active();local manager=object('camera manager');manager.RootComponent=object('view transform')
carried.pc.PlayerCameraManager=manager
vm.play(carried,'equip',0);vm.tick(carried,.46,false)
local root=carried.viewmodel.root
assert(root.parent==manager.RootComponent,'carried camera is not attached to the final view transform')
assert(carried.viewmodel.armRoot.parent==manager.RootComponent,'shoulder must have a stable view-space anchor')
assert(carried.viewmodel.hands.mesh.parent==carried.viewmodel.armRoot,'arm is rigidly parented to the item')
near(root.relativeLocation.X,30);near(root.relativeLocation.Y,6);near(root.relativeLocation.Z,-6)
near(root.relativeRotation.Pitch,-6);near(root.relativeRotation.Roll,-5)
local h=carried.viewmodel.hands
assert(h.glove.bHiddenInSceneCapture and h.operator.bHiddenInSceneCapture)
assert(h.updateArm and h.operator.parent==carried.viewmodel.armRoot and h.mesh.visible==false)
local original=dofile(scripts..'../Assets/Camera/arm-data.lua')
assert(h.glove.parent==h.operator and h.glove.vertices>1500 and h.operator.vertices<750)
assert(h.glove.triangles+h.operator.triangles==#original.triangles/3)
local uploads=h.operator.uploads
local initialWrites=root.transformWrites
local still=h.pose
vm.tick(carried,.53,false)
assert(initialWrites and root.transformWrites==initialWrites,'Static carry issued a transform')
assert(h.pose==still,'Settled camera repeated its hand solve')
assert(uploads==h.operator.uploads,'static glove uploads every tick')
carried.camera=object('optical camera')
vm.play(carried,'raise',.54);vm.tick(carried,.70,false)
assert(root.transformWrites>initialWrites,'Lift must still move camera')
assert(carried.viewmodel.actor.owner==carried.camera)
assert(h.updateArm and h.operator.uploads==(uploads or 0)+1 and h.frame.lift>0)
assert((h.glove.uploads or 0)>0,'Articulated fingers did not animate on lift')
h.operator.failed=true
vm.tick(carried,.73,false)
meshPosts['/Script/ProceduralMeshComponent.ProceduralMeshComponent:UpdateMeshSection_LinearColor'](
    {get=function() error('upload guard was not reset after failure') end})
assert(not h.updateArm and h.mesh.visible and h.operator.visible==false and h.mesh.pose.hand_r==h.pose.hand_r)
assert(not carried.viewmodelFailed,'mesh fallback disabled the camera')
vm.play(carried,'lower',.85)
assert(carried.viewmodel.actor.owner==carried.pawn)
print('PASS: operator mesh, static upload suppression, raise motion and fallback.')
print('PASS: one cleanup hook per mesh call, private arrays only, guard reset after failure.')
vm.release(carried)
print('PASS: carried presentation uses the final view attachment instead of unshaken world-space samples.')

local walking=active();walking.pc.PlayerCameraManager=manager;walking.pawn.velocity={X=700,Y=0,Z=0}
vm.play(walking,'equip',0)
local minZ,maxZ=math.huge,-math.huge
local gripUploads
for frame=0,180 do
    vm.tick(walking,frame/60,false)
    if frame>60 then
        local hands=walking.viewmodel.hands
        assert(hands.updateArm and hands.glove and hands.operator.uploads,'Walking lost the custom arm')
        gripUploads=gripUploads or hands.glove.uploads or 0
        assert((hands.glove.uploads or 0)==gripUploads,'Steady grip uploaded again while walking')
        local pos=walking.viewmodel.root.relativeLocation
        minZ,maxZ=math.min(minZ,pos.Z),math.max(maxZ,pos.Z)
        assert(math.abs(pos.Y-7.35)<.7 and math.abs(pos.Z+6)<.7,'jog cycle exceeds its amplitude limit')
        assert(walking.viewmodel.hands.wristError<.01,'wrist detached from moving camera')
    end
end
assert(maxZ-minZ>.3,'movement does not produce gentle carried bob')
walking.pawn.velocity={X=0,Y=0,Z=0}
for frame=181,300 do vm.tick(walking,frame/60,false) end
near(walking.viewmodel.bob.weight,0)
vm.release(walking)
print('PASS: restrained movement bob fades back to stillness at rest.')

local slide=active()
slide.pc.PlayerCameraManager=manager
slide.pawn.velocity={X=1200,Y=0,Z=0}
slide.pawn.SlideSoundLoopPlaying=true
slide.rotation.Pitch=-78
local traceDistance
local system=object('trace')
function system:SphereTraceSingle(pawn,from,to,radius,channel,complex,ignored,debug,hit)
    assert(ignored[1]==pawn and ignored[2]==slide.viewmodel.actor)
    hit.Distance=traceDistance
    return traceDistance~=nil
end
ue.object=function(path)
    if path:match('KismetSystemLibrary') then return system end
    return object(path)
end
vm.play(slide,'equip',0)
for i=0,90 do vm.tick(slide,i/60,false) end
local body=slide.viewmodel
assert(body.root.relativeLocation.X<25 and body.hands.wristError<.01 and not body.traceFailed)
traceDistance=22
vm.tick(slide,1.6,false)
assert(body.visible and body.clearance>0 and body.clearance<2 and body.hands.wristError<.01)
traceDistance=5
for i=97,150 do
    local old=body.clearance
    vm.tick(slide,i/60,false)
    assert(body.visible and body.clearance-old<.6 and body.clearance<=4.5)
end
assert(body.clearance>4)
traceDistance=nil
for i=151,270 do vm.tick(slide,i/60,false) end
assert(body.visible and body.clearance==0)
local originalCall=ue.call
slide.pawn.Mesh=object('legs')
ue.call=function(path,o,name,...)
    if path:match(':GetSocketLocation$') then
        local height=name:match('thigh') and 60 or name:match('calf') and 27 or 10
        return {X=105,Y=211,Z=300-height}
    end
    return originalCall(path,o,name,...)
end
vm.tick(slide,4.6,false)
assert(not body.traceFailed and body.visible and body.clearance>0,'raised knee missed')
ue.call,ue.object=originalCall,object
vm.release(slide)
print('PASS: slide tuck, wrist alignment, continuous wall clearance, recovery and raised knee.')

local idle=active()
idle.pc.PlayerCameraManager=manager
vm.play(idle,'equip',0)
vm.tick(idle,.5,false)
local hand=idle.viewmodel.hands
local initial=hand.gripPoints.index_tip
local sleeve=hand.operator.uploads
local maxShift=0
for i=1,390 do
    vm.tick(idle,.5+i/60,false)
    local tip=hand.gripPoints.index_tip
    maxShift=math.max(maxShift,math.abs(tip.Y-initial.Y)+math.abs(tip.Z-initial.Z))
    assert(hand.wristError<.01)
end
assert(maxShift>.05 and maxShift<1 and hand.glove.uploads>0)
assert(hand.operator.uploads==sleeve,'finger motion rebuilt the sleeve')
near(hand.gripPoints.index_tip.Z,initial.Z)
vm.release(idle)
print('PASS: occasional finger adjustment returns to grip without moving the sleeve.')

local stock=active()
local native=object('player')
stock.pawn.Mesh=native
stock.pawn.ParkourMovement={valid=true,WallrunNormal={X=0,Y=-1,Z=0}}
stock.pawn.velocity={X=1200,Y=0,Z=100}
stock.movement={valid=true,MovementMode=6}
local defaultCall=ue.call
local running=false
ue.call=function(path,o,...)
    if o==native then
        assert((...)=='upperarm_r','mask affected another bone')
        if path:match(':GetBoneIndex$') then return 38 end
        if path:match(':IsBoneHiddenByName$') then return o.mask==true end
        if path:match(':HideBoneByName$') then o.mask=true;return end
        if path:match(':UnHideBoneByName$') then o.mask=false;return end
        error('unexpected pawn change '..path)
    elseif o==stock.pawn.ParkourMovement then
        assert(path:match(':IsWallRunning$'))
        return running
    end
    return defaultCall(path,o,...)
end
vm.play(stock,'equip',0);vm.tick(stock,.5,false)
assert(native.mask and stock.viewmodel.bob.wallWeight==0,'custom movement treated as wall run')
local park=stock.pawn.ParkourMovement
park.SlideQueued=true
park.SlideTimePercent=.2
vm.tick(stock,.55,false)
assert(stock.viewmodel.bob.slideWeight==0,'queued or stationary slide timer started a slide')
park.SlideTimePercent=.24
vm.tick(stock,.6,false)
assert(stock.viewmodel.bob.slideWeight>0,'moving slide timer was ignored')
park.SlideTimePercent=1
stock.pawn.SlideSoundLoopPlaying=true
for i=1,90 do vm.tick(stock,.6+i/60,false) end
assert(stock.viewmodel.bob.slideWeight>.99 and stock.viewmodel.bob.hz==0)
assert(stock.viewmodel.hands.wristError<.01,'slide displaced the grip')
running=true
for i=1,90 do vm.tick(stock,2.1+i/60,false) end
assert(stock.viewmodel.bob.slideWeight<.001,'wall did not take priority over slide')
assert(stock.viewmodel.bob.wallLean>.95 and stock.viewmodel.hands.wristError<.01)
stock.pawn.ParkourMovement.valid=false
stock.movement.MovementMode=3
vm.tick(stock,5,false);assert(stock.viewmodel.bob.wallWeight<.001 and stock.viewmodel.bob.slideWeight<.001)
vm.release(stock);assert(not native.mask)
native.mask=true
vm.play(stock,'equip',5);vm.release(stock)
assert(native.mask,'restored a bone the game had hidden')
ue.call=defaultCall
print('PASS: slide timer, queued input, wall priority, airborne exit, invalid component and grip.')

local preview=active()
preview.previewFov=40
preview.previewAspect=16/9
vm.play(preview,'equip',0)
vm.tick(preview,.46,false)
local feed=assert(preview.viewmodel.finderFeed,'Finder requires neither raising nor Studio')
assert(feed.shade and feed.shadeMaterial.OpacityFromTexture==1 and feed.shadeOpacity==1)
assert(preview.viewmodel.casting and preview.viewmodel.casting.vertices>0)
assert(feed.capture.samples==1 and not feed.capture.bCaptureEveryFrame and not feed.capture.bCaptureOnMovement)
assert(feed.target.width==320 and feed.target.height==180)
assert(feed.capture.CaptureSource==1,'glass must use scene-linear HDR before the player tone mapper')
local function checkGlassTint(feed)
    local tint=feed.material.TintColorAndOpacity
    near(tint.R,1);near(tint.G,1);near(tint.B,1)
end
checkGlassTint(feed)
near(feed.capture.FOVAngle,40)
vm.tick(preview,.47,false)
assert(feed.capture.samples==1,'Finder scheduling must bound render cost')
preview.previewFov=23
vm.tick(preview,.48,false)
assert(feed.capture.samples==2,'Lens changes should refresh the visible finder at once')
near(feed.capture.FOVAngle,23)
preview.previewAspect=2/3
vm.tick(preview,.49,false)
assert(feed.target.width==180 and feed.target.height==270,'Portrait frame must retain aspect ratio')
near(feed.capture.FOVAngle,23) -- Portrait also uses the supplied horizontal gate.
vm.tick(preview,1,true)
assert(feed.capture.samples==3,'Finder must pause during photo capture')
vm.release(preview)
assert(not feed.capture.TextureTarget and not preview.viewmodel,'Finder target not released')
for _,fps in ipairs({30,60,144}) do
    local paced=active()
    paced.previewFov=40;paced.previewAspect=16/9
    vm.play(paced,'equip',0);vm.tick(paced,.5,false)
    local capture=paced.viewmodel.finderFeed.capture
    for i=1,fps do vm.tick(paced,.5+i/fps,false) end
    assert(capture.samples==1+math.min(fps,60),'Finder cadence drift at '..fps..' FPS')
    vm.release(paced)
end
print('PASS: live physical finder, lens/frame changes, render budget, and release.')

-- Check the actual window and arm attachment through the optical handoff.
local eye=active()
eye.pc.PlayerCameraManager=manager
eye.rect={w=1440,fullWidth=1920}
eye.previewFov=40;eye.previewAspect=16/9
local hud,matte
eye.ui={setAtEye=function(on,frame) hud,matte=on,frame end}
vm.play(eye,'equip',0);vm.tick(eye,.5,false)
local body=eye.viewmodel
local glass=body.finderFeed
assert(glass.material.parent.kind:match('Widget3DPassThrough$'),'eyepiece receives foreground DOF')
eye.raised=true;eye.camera=object('photo')
vm.play(eye,'raise',1)
local last=1
for i=0,21 do
    vm.tick(eye,1+i/60,false)
    assert(not hud and body.visible and not eye.viewmodelFailed)
    local m=body.magnification or 1
    assert(m>=last,'glass reverses during approach')
    if m>1 then
        near(body.root.scale.X,body.armRoot.scale.X)
        near(body.root.relativeLocation.X-3.34*m,11.66)
        near(body.root.relativeLocation.Z+4.5*m,0)
        assert(glass.detail==3)
    end
    last=m
end
assert(last>3.7)
assert(matte and body.root.hidden and body.armRoot.hidden and not glass.panel.hidden)
near(glass.shadeOpacity,0)
assert(glass.capture.hidden==false,'capture must stay live as the shell leaves the frame')
checkGlassTint(glass)
assert(body.finderAlpha>0 and body.finderAlpha<1)
near(glass.material.TintColorAndOpacity.A,body.finderAlpha)
vm.tick(eye,1.361,false);assert(hud and not vm.ready(eye))
vm.tick(eye,1.4,false);assert(hud and not body.visible and vm.ready(eye))
local samples=glass.capture.samples
vm.tick(eye,1.45,true);vm.tick(eye,1.50,false)
eye.menuOpen=true;vm.tick(eye,1.6,false)
eye.menuOpen=false;vm.tick(eye,1.7,false)
assert(glass.capture.samples==samples and not body.visible and vm.ready(eye),'capture or menu replayed the finder')
eye.raised=false
vm.play(eye,'lower',2);vm.tick(eye,2,false)
assert(body.visible and body.zoom==1,'blank frame at the start of lowering')
assert(not body.root.hidden and not body.armRoot.hidden)
near(glass.material.TintColorAndOpacity.A,1)
checkGlassTint(glass)
vm.tick(eye,2.06,false)
assert(body.visible and body.magnification)
vm.tick(eye,2.301,false)
near(body.root.scale.X,1);near(body.armRoot.scale.X,1)
near(body.armRoot.relativeLocation.X,0);near(glass.capture.relativeLocation.X,7.5)
assert(glass.detail==1 and not body.magnification)
vm.release(eye)
for _,fps in ipairs({15,30,60,144}) do
    local a=active()
    a.pc.PlayerCameraManager=manager
    a.rect=eye.rect;a.previewFov=40;a.previewAspect=16/9
    a.ui=eye.ui
    vm.play(a,'equip',0);vm.tick(a,.5,false)
    a.raised=true;a.camera=object('photo')
    vm.play(a,'raise',1)
    local b=a.viewmodel
    local frames,lastAlpha=0,1
    for i=1,math.ceil(.61*fps) do
        local now=1+i/fps
        vm.tick(a,now,false)
        vm.tick(a,now,false) -- a second call in a single frame must not advance the blend
        if b.glassOnly then
            frames=frames+1
            if frames<=3 then near(b.finderAlpha,1) end
            assert(b.finderAlpha<=lastAlpha)
            lastAlpha=b.finderAlpha
        end
    end
    assert(frames>3 and lastAlpha==0 and vm.ready(a) and not b.visible)
    vm.release(a)
end
print('PASS: live post-DOF glass, centered push, arm pivot, HUD handoff, and carried reset.')

-- UMG animation uses the same endpoints; the finder stays invisible until the
-- camera approaches the eye, and stow reaches zero opacity before removal.
local factory=dofile(scripts..'animation.lua')
local ui={notice=object('notice'),lens=object('lens'),pulseControl=function() end,tickControls=function() end}
local canvas=object('canvas')
local original=ue.call
function ue.call(path,receiver,...)
    local args={...}
    if path:match(':SetRenderOpacity$') then receiver.alpha=args[1] end
    if path:match(':SetRenderTranslation$') then receiver.offset=args[1] end
    return original(path,receiver,...)
end
factory(ue,ui,canvas,2,2,nil)
ui.flash=object('flash')
ui.playEffect('flash',0)
near(ui.flash.alpha,.65)
ui.tickEffects(.08);near(ui.flash.alpha,.65/4)
ui.tickEffects(.16);near(ui.flash.alpha,0)
ui.playEffect('raise',0)
ui.tickEffects(.26);assert(canvas.alpha==nil or canvas.alpha==1,'no timed overlay fade during lift')
ui.tickEffects(.36);assert(canvas.alpha==nil or canvas.alpha==1)
ui.playEffect('stow',1);near(canvas.alpha,1)
ui.tickEffects(1.38);near(canvas.alpha,0)
ui.playEffect('lower',2);near(canvas.alpha,0)
ui.tickEffects(2.301);near(canvas.alpha,1);near(canvas.offset.Y,0)
print('PASS: finder appears at the eye; equip/lower settle exactly; stow hides before disposal.')

-- A portrait crop is also a physical turn, independent of the HUD.
do
    local a=active()
    a.pc.PlayerCameraManager=manager
    a.rect={w=1440,fullWidth=1920}
    a.previewAspect=16/9;a.previewFov=40
    a.ui={setAtEye=function()end}
    vm.play(a,'equip',0);vm.tick(a,.6,false)
    local b=a.viewmodel
    local f=b.finderFeed
    a.previewAspect=9/16
    vm.tick(a,1,false);near(b.turn,0)
    local target=f.target
    assert(target.width==180 and target.height==320)
    for i=1,16 do
        vm.tick(a,1+i*.02,false)
        local angle=math.rad(b.turn)
        local x,y=f.panel.scale.X*50,f.panel.scale.Y*50
        assert(x*math.cos(angle)+y*math.sin(angle)<=1.100001)
        assert(y*math.cos(angle)+x*math.sin(angle)<=.618751)
        assert(f.target==target,'turn allocated an intermediate texture')
        near(f.panel.relativeRotation.Pitch,b.turn)
        near(f.capture.relativeRotation.Roll,-b.turn)
        if i==8 then near(b.turn,45) end
    end
    near(b.turn,90);near(b.root.relativeRotation.Roll,85)
    a.previewAspect=16/9;vm.tick(a,1.5,false);vm.tick(a,1.65,false)
    local angle=b.turn;assert(angle>0 and angle<90)
    a.previewAspect=9/16;vm.tick(a,1.65,false);near(b.turn,angle)
    vm.tick(a,2,false);near(b.turn,90)
    a.raised=true;a.camera=object('photo')
    vm.play(a,'raise',2)
    for i=1,36 do
        vm.tick(a,2+i/60,false)
        if b.visible and b.zoom>0 then
            near(b.root.relativeLocation.Y+4.5*b.root.scale.X,0)
            near(b.root.relativeLocation.Z,0)
        end
    end
    assert(vm.ready(a) and not b.visible)
    a.previewAspect=16/9;vm.reframe(a,3);vm.tick(a,3,false);vm.tick(a,3.22,false)
    assert(b.visible and not vm.ready(a));near(b.turn,45)
    for i=1,30 do vm.tick(a,3.22+i/60,false) end
    assert(vm.ready(a) and not b.visible);near(b.turn,0)
    vm.release(a)
    print('PASS: physical portrait roll, reversal, glass fit, optical centering and raised reframe.')
end
RegisterHook=previousHook
