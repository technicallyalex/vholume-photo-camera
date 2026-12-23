-- Private operator mesh. The camera rig supplies component-space IK.
local directory=assert(debug.getinfo(1,'S').source:match('^@(.+[\\/])'))
local assets=directory..'../Assets/Camera/'
local data
return function(ue,active,h,root,configure)
    data=data or dofile(assets..'arm-data.lua')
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
    ue.call(scene..'K2_SetRelativeLocationAndRotation',arm,{X=-1,Y=-2,Z=-123},{Pitch=0,Yaw=-90,Roll=0},false,{},true)
    ue.call(scene..'SetRelativeScale3D',arm,{X=.75,Y=.75,Z=.75})
    local shader=ue.load('/Game/Materials/M_DreamUV_BC.M_DreamUV_BC')
    local mid=ue.call(primitive..'CreateDynamicMaterialInstance',arm,0,shader,FName('OriginalOperatorCloth'))
    assert(ue.valid(mid),'Original arm material unavailable')
    local tex=ue.object('/Script/Engine.Default__KismetRenderingLibrary'):ImportFileAsTexture2D(active.pc,assets..'arm-albedo.png')
    assert(ue.valid(tex),'Original arm texture unavailable')
    ue.call('/Script/Engine.MaterialInstanceDynamic:SetTextureParameterValue',mid,FName('Tex'),tex)
    ue.call('/Script/Engine.MaterialInstanceDynamic:SetVectorParameterValue',mid,FName('Albedo Tint'),{R=1,G=1,B=1,A=1})

    local positions,normals,uv,skin={}, {}, {}, {}
    local function rotate(q,x,y,z)
        local a,b,c=2*(q.Y*z-q.Z*y),2*(q.Z*x-q.X*z),2*(q.X*y-q.Y*x)
        return x+q.W*a+q.Y*c-q.Z*b,y+q.W*b+q.Z*a-q.X*c,z+q.W*c+q.X*b-q.Y*a
    end
    for i,v in ipairs(data.vertices) do
        positions[i]={X=0,Y=0,Z=0};normals[i]={X=0,Y=0,Z=0};uv[i]={X=v[3][1],Y=v[3][2]}
        skin[i]={}
        for _,influence in ipairs(v[4]) do
            local name,weight=data.bones[influence[1]],influence[2]
            local ref=h.bones[name].ref
            local p,r=ref.Translation,ref.Rotation
            local inv={X=-r.X,Y=-r.Y,Z=-r.Z,W=r.W}
            local x,y,z=rotate(inv,v[1][1]-p.X,v[1][2]-p.Y,v[1][3]-p.Z)
            local a,b,c=rotate(inv,v[2][1],v[2][2],v[2][3])
            skin[i][#skin[i]+1]={name=name,weight=weight,x=x,y=y,z=z,a=a,b=b,c=c}
        end
    end
    local function skinTo(pose)
        for i,support in ipairs(skin) do
            local px,py,pz,nx,ny,nz=0,0,0,0,0,0
            for _,influence in ipairs(support) do
                local bone=pose[influence.name]
                local r,t,w=bone.Rotation,bone.Translation,influence.weight
                local x,y,z=rotate(r,influence.x,influence.y,influence.z)
                local a,b,c=rotate(r,influence.a,influence.b,influence.c)
                px,py,pz=px+(x+t.X)*w,py+(y+t.Y)*w,pz+(z+t.Z)*w
                nx,ny,nz=nx+a*w,ny+b*w,nz+c*w
            end
            positions[i].X,positions[i].Y,positions[i].Z=px,py,pz
            local norm=math.sqrt(nx*nx+ny*ny+nz*nz)
            if norm<.00001 then norm=1 end
            normals[i].X,normals[i].Y,normals[i].Z=nx/norm,ny/norm,nz/norm
        end
    end
    skinTo(h.pose)
    ue.call(proc..':CreateMeshSection_LinearColor',arm,0,positions,data.triangles,normals,uv,{},{},{},{},{},false,false)
    assert(ue.call(proc..':GetNumSections',arm)==1,'Original arm section was not created')
    ue.call(scene..'SetVisibility',h.mesh,false,false)
    -- Static carry and Studio have no per-frame vertex upload. Compare
    -- all deform joints so independent thumb and trigger motion still uploads.
    local last=h.pose
    local function unchanged(pose)
        for _,name in ipairs(data.bones) do
            local a,b=last[name],pose[name]
            local p,t=a.Translation,b.Translation
            local q,r=a.Rotation,b.Rotation
            if math.abs(p.X-t.X)+math.abs(p.Y-t.Y)+math.abs(p.Z-t.Z)>.0001
                or math.abs(q.X-r.X)+math.abs(q.Y-r.Y)+math.abs(q.Z-r.Z)+math.abs(q.W-r.W)>.00001 then return false end
        end
        return true
    end
    h.updateArm=function(pose)
        assert(ue.valid(arm),'Operator mesh left the world')
        if unchanged(pose) then return end
        last=pose
        skinTo(pose)
        ue.call(proc..':UpdateMeshSection_LinearColor',arm,0,positions,normals,uv,{},{},{},{},{},false)
    end
    return arm,#positions,#data.triangles/3
end
