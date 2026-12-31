-- Rigid camera shell in lens space. Build once, then share the neutral
-- vertices between equips. All moving parts still follow the existing rig.
local groups = {}
local function face(group, a, b, c, d)
    local ax,ay,az = b.X-a.X,b.Y-a.Y,b.Z-a.Z
    local bx,by,bz = c.X-a.X,c.Y-a.Y,c.Z-a.Z
    local x,y,z = ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx
    local length = math.sqrt(x*x+y*y+z*z)
    local normal = {X=x/length,Y=y/length,Z=z/length}
    local first = #group.positions
    for i,point in ipairs({a,b,c,d}) do
        group.positions[first+i]=point
        group.normals[first+i]=normal
        -- Project the material on the dominant face, at a consistent scale.
        local u = math.abs(y)>math.abs(x) and point.X or point.Y
        local v = math.abs(z)>math.abs(x) and math.abs(z)>math.abs(y) and point.X or point.Z
        group.uv[first+i]={X=.5+u/16,Y=.5-v/16}
    end
    local triangles=group.triangles
    triangles[#triangles+1]=first
    triangles[#triangles+1]=first+2
    triangles[#triangles+1]=first+1
    if d then
        triangles[#triangles+1]=first
        triangles[#triangles+1]=first+3
        triangles[#triangles+1]=first+2
    end
end

local function ring(x,y,z,halfWidth,halfHeight,corner)
    local points={}
    for i=0,3 do
        local a=math.pi*.5*i
        local yc=y+((i==0 or i==3) and 1 or -1)*(halfWidth-corner)
        local zc=z+(i<2 and 1 or -1)*(halfHeight-corner)
        -- A single flat chamfer keeps the corners of the stamped plates crisp.
        for step=0,1 do
            local angle=a+step*math.pi*.5
            points[#points+1]={X=x,Y=yc+corner*math.cos(angle),Z=zc+corner*math.sin(angle)}
        end
    end
    return points
end

local function casting(name,x,y,z,depth,width,height,radius,bevel)
    local group=groups[name]
    if not group then
        group={positions={},triangles={},normals={},uv={}}
        groups[name]=group
    end
    local rear,front=x-depth/2,x+depth/2
    local w,h=width/2,height/2
    local rings={
        ring(rear,y,z,w-bevel,h-bevel,radius-bevel),
        ring(rear+bevel,y,z,w,h,radius),
        ring(front-bevel,y,z,w,h,radius),
        ring(front,y,z,w-bevel,h-bevel,radius-bevel),
    }
    for i=1,#rings[1] do
        local j=i%#rings[1]+1
        for k=1,3 do
            local a,b=rings[k],rings[k+1]
            face(group,a[i],a[j],b[j],b[i])
        end
        face(group,{X=rear,Y=y,Z=z},rings[1][j],rings[1][i])
        face(group,{X=front,Y=y,Z=z},rings[4][i],rings[4][j])
    end
end

-- Satin aluminium casting and two thin rolled lips around the leather wrap.
casting('edge',0,0,0,4.8,14,8,.12,.045)
casting('metal',0,0,3.57,4.92,14.04,1.19,.1,.035)
casting('metal',0,0,-3.89,4.92,14.04,.48,.09,.032)
casting('leather',2.43,0,-.25,.20,13.1,6.38,.1,.035)
casting('leather',-2.43,0,-.3,.20,13.72,6.3,.1,.035)
casting('leather',.08,6.38,-.44,5.05,1.52,6.53,.15,.05)
casting('edge',-2.58,-.48,-.3,.14,10.82,6.13,.075,.025)
casting('rubber',-2.68,-.48,-.3,.13,10.34,5.86,.055,.018)

-- A separate control strip seats all four buttons outside the LCD bezel.
casting('edge',-2.57,5.95,-.27,.20,1.54,5.55,.09,.03)
-- Faceted prism shoulders, with a flat shoe deck above the live eyepiece.
local function prism(x,halfWidth,z)
    return {X=x,Y=halfWidth,Z=z}
end
local crown=groups.metal
local function shoulder(side)
    local a,b=prism(-2.45,side*3.14,4.12),prism(2.22,side*3.14,4.12)
    local c,d=prism(1.46,side*1.91,5.64),prism(-1.82,side*1.91,5.64)
    if side<0 then
        face(crown,a,b,c,d)
        face(crown,prism(-2.45,0,4.12),a,d,prism(-1.82,0,5.64))
        face(crown,b,prism(2.22,0,4.12),prism(1.46,0,5.64),c)
    else
        face(crown,d,c,b,a)
        face(crown,a,prism(-2.45,0,4.12),prism(-1.82,0,5.64),d)
        face(crown,prism(2.22,0,4.12),b,c,prism(1.46,0,5.64))
    end
end
shoulder(1)
shoulder(-1)
casting('metal',-.18,0,5.64,3.29,3.83,.12,.045,.022)
casting('rubber',-2.62,0,4.52,1.2,3.24,2.38,.12,.048)
casting('glass',-3.25,0,4.5,.15,2.25,1.4,.065,.025)
casting('rubber',-2.62,6.11,3.08,.31,1.39,.66,.08,.035)
casting('metal',-.1,-7.03,2.67,1.56,.44,.85,.1,.035)
casting('edge',.07,0,5.74,2.31,2.24,.16,.065,.035)
for _,side in ipairs({-1,1}) do
    casting('metal',.07,side*.99,5.89,2.24,.21,.22,.045,.02)
end
casting('edge',-.4,3.64,5.07,.74,1.66,.16,.07,.035)
casting('edge',-.4,2.88,5.15,.87,.74,.31,.11,.04)
casting('edge',.1,-4.8,5.13,2.1,.48,.15,.05,.02)
casting('metal',-.82,-4.8,5.23,.36,.56,.14,.04,.02)
local function dial(y)
    local group=groups.edge
    for i=0,35 do
        local angle=i*math.pi/18
        local function point(radius,offset,z)
            return {X=.1+radius*math.cos(angle+offset),Y=y+radius*math.sin(angle+offset),Z=z}
        end
        local a,b=point(1.23,-.066,4.14),point(1.23,.066,4.14)
        local c,d=point(1.23,-.066,4.88),point(1.23,.066,4.88)
        local e,f=point(1.32,0,4.14),point(1.32,0,4.88)
        face(group,a,e,f,c)
        face(group,e,b,d,f)
        face(group,c,f,d)
    end
end
dial(-4.8)
dial(4.7)
-- One compact flash housing, with a recessed calculator dial on the rear.
-- Keep the scale and switch marks in the same mesh as the rear plate.
local shell=groups
groups={}
casting('edge',.20,0,7.85,2.64,3.94,3.47,.16,.075)
casting('rubber',-1.14,0,7.89,.16,3.68,3.22,.14,.055)
casting('edge',-1.25,0,7.91,.11,3.48,3.03,.10,.04)
casting('metal',1.53,0,8.41,.12,3.62,1.83,.09,.03)
casting('diffuser',1.62,0,8.41,.10,3.32,1.55,.07,.025)
casting('rubber',-1.32,-.89,6.68,.13,.94,.31,.055,.025)
casting('metal',-1.4,-.68,6.68,.10,.37,.24,.035,.015)
casting('rubber',-1.32,1.10,6.68,.13,.62,.31,.055,.025)
casting('lamp',-1.4,1.1,6.68,.09,.44,.16,.03,.015)
local function dialPoint(r,angle,x)
    return {X=x,Y=math.cos(angle)*r,Z=8.17+math.sin(angle)*r}
end
local function track(name,r1,r2,start,stop,x)
    local group=groups[name]
    if not group then
        group={positions={},triangles={},normals={},uv={}}
        groups[name]=group
    end
    face(group,dialPoint(r1,start,x),dialPoint(r1,stop,x),
        dialPoint(r2,stop,x),dialPoint(r2,start,x))
end
for i=0,47 do
    local a,b=i*math.pi/24,(i+1)*math.pi/24
    track('metal',1.11,1.17,a,b,-1.33)
    track('edge',.16,1.11,a,b,-1.35)
    track('metal',.16,.23,a,b,-1.37)
    if i>=3 and i<=19 then track('mint',1.02,1.08,a,b,-1.37) end
    if i>=9 and i<=24 then track('scaleRed',.93,.98,a,b,-1.37) end
    if i%2==0 then
        track('diffuser',i%6==0 and .63 or .74,.88,a,a+.045,-1.38)
    end
end
casting('diffuser',-1.38,0,7.78,.04,.09,.26,.02,.01)
return shell,groups
