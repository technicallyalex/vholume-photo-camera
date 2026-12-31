-- UE4SS b50986bd allocates native arrays for Lua table arguments. The
-- component copies their data before returning. Release only the temporary
-- input arrays from our own synchronous calls, never the component buffers.
local activeUpload
local installed={}
local function releaseUpdate(context,section,positions,normals,uv)
    if not activeUpload or context:get():GetAddress()~=activeUpload then return end
    positions:set(nil)
    normals:set(nil)
    uv:set(nil)
end
local function releaseCreate(context,section,positions,triangles,normals,uv)
    if not activeUpload or context:get():GetAddress()~=activeUpload then return end
    triangles:set(nil)
    releaseUpdate(context,section,positions,normals,uv)
end
local function upload(ue,path,mesh,...)
    if not RegisterHook then return ue.call(path,mesh,...) end
    if not installed[path] then
        local post=path:find(':CreateMeshSection',1,true) and releaseCreate or releaseUpdate
        RegisterHook(path,function() end,post)
        installed[path]=true
    end
    activeUpload=mesh:GetAddress()
    local ok,reason=pcall(ue.call,path,mesh,...)
    activeUpload=nil
    if not ok then error(reason,0) end
end

-- Private operator mesh. The camera rig supplies component-space IK.
local directory=assert(debug.getinfo(1,'S').source:match('^@(.+[\\/])'))
local assets=directory..'../Assets/Camera/'
local data=dofile(assets..'arm-data.lua')
-- Pack the cloth islands separately. Keep the long sleeve on the left,
-- palm on the right, and give each digit a tall strip for its own weave.
local function packUV()
    -- Reserve a separate cloth patch for each end cap. The authored cap UVs
    -- were flattened into a thin strip, which stretched the cuff at its lip.
    for _,vertex in ipairs(data.vertices) do
        local uv=vertex[3]
        local u,v=uv[1],1-uv[2]
        if v<.48 then
            uv[1]=.47*u
            uv[2]=1-(.02+v*1.46)
            if math.abs(v-.46)<.0021 and (math.abs(v-.46)>.00001 or u==.04 or u==.96) then
                uv[1]=.72+.27*u
                uv[2]=1-(.615+(v-.46)*25)
            elseif math.abs(v-.03)<.0021 and (math.abs(v-.03)>.00001 or u==.04 or u==.96) then
                uv[1]=.49+.21*u
                uv[2]=1-(.615+(v-.03)*31)
            end
        elseif v<.7 then
            uv[1]=.49+.51*u
            uv[2]=1-(.03+(v-.48)*2.4)
        else
            local finger=math.min(4,math.floor((v-.7)/.055))
            uv[1]=.2*(finger+u)
            uv[2]=1-(.72+(v-.7-finger*.055)*4.9)
        end
    end
end
packUV()

-- One camera is active at a time. Retain only Lua vertex buffers and
-- bone weights, keyed to the same neutral skeleton used by the grip fit.
-- Never keep a component, pose or world reference in this cache.
local function rotate(q,x,y,z)
    local a,b,c=2*(q.Y*z-q.Z*y),2*(q.Z*x-q.X*z),2*(q.X*y-q.Y*x)
    return x+q.W*a+q.Y*c-q.Z*b,y+q.W*b+q.Z*a-q.X*c,z+q.W*c+q.X*b-q.Y*a
end
local cached
local function bind(h)
    if cached and h.bindingKey and cached.key==h.bindingKey then
        return cached.sleeve,cached.hand
    end
    local function part()
        return {indices={},triangles={},positions={},normals={},uv={},skin={},basis={}}
    end
    local sleeve,hand=part(),part()
    local function vertex(part,id)
        if part.indices[id] then return part.indices[id] end
        local v=data.vertices[id+1]
        local i=#part.positions+1
        part.indices[id]=i-1
        local positions,normals,uv,skin=part.positions,part.normals,part.uv,part.skin
        positions[i]={X=0,Y=0,Z=0};normals[i]={X=0,Y=0,Z=0};uv[i]={X=v[3][1],Y=v[3][2]}
        skin[i]={}
        for _,influence in ipairs(v[4]) do
            local name,weight=data.bones[influence[1]],influence[2]
            local ref=h.bones[name].ref
            local p,r=ref.Translation,ref.Rotation
            local inv={X=-r.X,Y=-r.Y,Z=-r.Z,W=r.W}
            local x,y,z=rotate(inv,v[1][1]-p.X,v[1][2]-p.Y,v[1][3]-p.Z)
            local a,b,c=rotate(inv,v[2][1],v[2][2],v[2][3])
            part.basis[name]=part.basis[name] or {}
            skin[i][#skin[i]+1]={basis=part.basis[name],w=weight,x=x*weight,y=y*weight,z=z*weight,
                a=a*weight,b=b*weight,c=c*weight}
        end
        return i-1
    end
    for i=1,#data.triangles,3 do
        local part=hand
        for j=i,i+2 do
            for _,influence in ipairs(data.vertices[data.triangles[j]+1][4]) do
                if influence[1]<=2 then part=sleeve end
            end
        end
        for j=i,i+2 do part.triangles[#part.triangles+1]=vertex(part,data.triangles[j]) end
    end
    cached={key=h.bindingKey,sleeve=sleeve,hand=hand}
    return sleeve,hand
end

return function(ue,active,h,root,configure,prepareOnly)
    local sleeve,hand=bind(h)
    if prepareOnly then return end
    local actor='/Script/Engine.Actor:'
    local scene='/Script/Engine.SceneComponent:'
    local primitive='/Script/Engine.PrimitiveComponent:'
    local proc='/Script/ProceduralMeshComponent.ProceduralMeshComponent'
    local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
    local arm=ue.call(actor..'AddComponentByClass',active.viewmodel.actor,ue.object(proc),true,identity,false)
    assert(ue.valid(arm),'Procedural arm component unavailable')
    h.operator=arm
    configure(arm)
    assert(ue.call(scene..'K2_AttachToComponent',arm,root,FName('None'),0,0,0,false),'Cannot attach original arm')
    ue.call(scene..'K2_SetRelativeLocationAndRotation',arm,{X=-1,Y=-2,Z=-123},{Pitch=0,Yaw=-90,Roll=0},false,ue.discardHit(),true)
    ue.call(scene..'SetRelativeScale3D',arm,{X=.75,Y=.75,Z=.75})
    local shader=ue.load('/Game/Materials/M_DreamUV_BC.M_DreamUV_BC')
    local mid=ue.call(primitive..'CreateDynamicMaterialInstance',arm,0,shader,FName('OriginalOperatorCloth'))
    assert(ue.valid(mid),'Original arm material unavailable')
    local tex=ue.texture and ue.texture(active.pc,assets..'arm-albedo.png',4)
        or ue.object('/Script/Engine.Default__KismetRenderingLibrary'):ImportFileAsTexture2D(active.pc,assets..'arm-albedo.png')
    assert(ue.valid(tex),'Original arm texture unavailable')
    ue.call('/Script/Engine.MaterialInstanceDynamic:SetTextureParameterValue',mid,FName('Tex'),tex)
    ue.call('/Script/Engine.MaterialInstanceDynamic:SetVectorParameterValue',mid,FName('Albedo Tint'),{R=1,G=1,B=1,A=1})

    -- Triangles touching an arm weight stay in rig space. All remaining
    -- triangles follow the wrist as one rigid object until the grip changes.
    -- Boundary vertices are fully hand-weighted and match in both spaces.
    local glove=ue.call(actor..'AddComponentByClass',active.viewmodel.actor,ue.object(proc),true,identity,false)
    assert(ue.valid(glove),'Glove component unavailable')
    h.glove=glove
    configure(glove)
    assert(ue.call(scene..'K2_AttachToComponent',glove,arm,FName('None'),0,0,0,false),'Cannot attach glove')
    ue.call(primitive..'SetMaterial',glove,0,mid)
    local function skinTo(part,pose,initial)
        local mesh=part==hand and glove or arm
        local positions,normals=part.positions,part.normals
        local inv,origin
        if part==hand then
            local q=pose.hand_r.Rotation
            inv={X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W}
            origin=pose.hand_r.Translation
        end
        -- Compose the wrist inverse once per bone. Reuse its basis across
        -- every weighted point and normal, including during grip transitions.
        local ox,oy,oz=0,0,0
        if inv then ox,oy,oz=rotate(inv,origin.X,origin.Y,origin.Z) end
        for name,m in pairs(part.basis) do
            local b=pose[name]
            local q,t=b.Rotation,b.Translation
            m.xx,m.yx,m.zx=rotate(q,1,0,0)
            m.xy,m.yy,m.zy=rotate(q,0,1,0)
            m.xz,m.yz,m.zz=rotate(q,0,0,1)
            m.tx,m.ty,m.tz=t.X,t.Y,t.Z
            if inv then
                m.xx,m.yx,m.zx=rotate(inv,m.xx,m.yx,m.zx)
                m.xy,m.yy,m.zy=rotate(inv,m.xy,m.yy,m.zy)
                m.xz,m.yz,m.zz=rotate(inv,m.xz,m.yz,m.zz)
                m.tx,m.ty,m.tz=rotate(inv,m.tx,m.ty,m.tz)
            end
        end
        for i,support in ipairs(part.skin) do
            local px,py,pz,nx,ny,nz=-ox,-oy,-oz,0,0,0
            for j=1,#support do
                local v=support[j]
                local m,x,y,z,w=v.basis,v.x,v.y,v.z,v.w
                local a,b,c=v.a,v.b,v.c
                px=px+m.xx*x+m.xy*y+m.xz*z+m.tx*w
                py=py+m.yx*x+m.yy*y+m.yz*z+m.ty*w
                pz=pz+m.zx*x+m.zy*y+m.zz*z+m.tz*w
                nx=nx+m.xx*a+m.xy*b+m.xz*c
                ny=ny+m.yx*a+m.yy*b+m.yz*c
                nz=nz+m.zx*a+m.zy*b+m.zz*c
            end
            positions[i].X,positions[i].Y,positions[i].Z=px,py,pz
            local norm=math.sqrt(nx*nx+ny*ny+nz*nz)
            if norm<.00001 then norm=1 end
            normals[i].X,normals[i].Y,normals[i].Z=nx/norm,ny/norm,nz/norm
        end
        if initial then
            upload(ue,proc..':CreateMeshSection_LinearColor',mesh,0,positions,part.triangles,normals,part.uv,{},{},{},{},{},false,false)
            assert(ue.call(proc..':GetNumSections',mesh)==1,'Operator mesh section was not created')
        else
            -- UVs are immutable section data. Empty optional streams keep
            -- the coordinates supplied at creation without marshalling
            -- thousands of identical vectors through UE4SS every frame.
            upload(ue,proc..':UpdateMeshSection_LinearColor',mesh,0,positions,normals,{},{},{},{},{},{},false)
        end
    end
    local function place(pose)
        ue.call(scene..'K2_SetRelativeTransform',glove,{Rotation=pose.hand_r.Rotation,
            Translation=pose.hand_r.Translation,Scale3D=identity.Scale3D},false,ue.discardHit(),true)
    end
    place(h.pose)
    skinTo(sleeve,h.pose,true)
    skinTo(hand,h.pose,true)
    ue.call(scene..'SetVisibility',h.mesh,false,false)
    local last,lastGrip,lastInspect,lastLift=h.pose,1,0,0
    local function unchanged(pose,bones)
        for name in pairs(bones) do
            local a,b=last[name],pose[name]
            local p,t=a.Translation,b.Translation
            local q,r=a.Rotation,b.Rotation
            if math.abs(p.X-t.X)+math.abs(p.Y-t.Y)+math.abs(p.Z-t.Z)>.0001
                or math.abs(q.X-r.X)+math.abs(q.Y-r.Y)+math.abs(q.Z-r.Z)+math.abs(q.W-r.W)>.00001 then return false end
        end
        return true
    end
    local lastShift=0
    h.updateArm=function(pose,grip,inspect,lift,shift)
        assert(ue.valid(arm) and ue.valid(glove),'Operator mesh left the world')
        if not unchanged(pose,sleeve.basis) then
            place(pose)
            skinTo(sleeve,pose)
        end
        if shift~=lastShift or grip~=lastGrip or inspect~=lastInspect or lift~=lastLift then
            skinTo(hand,pose)
            lastShift=shift
            lastGrip,lastInspect,lastLift=grip,inspect,lift
        end
        last=pose
    end
    return arm,#data.vertices,#data.triangles/3
end, upload, data
