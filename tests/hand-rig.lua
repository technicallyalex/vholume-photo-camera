-- A small articulated fixture, with the same named arm/finger chains and
-- material slots as the inspected Robert mesh. No extracted game assets.
local rig={order={},bones={},parents={}}
local function bone(name,parent,x,y,z)
    rig.order[#rig.order+1]=name;rig.parents[name]=parent or 'None'
    rig.bones[name]={Translation={X=x,Y=y,Z=z},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
end
bone('root',nil,0,0,0);bone('spine_05','root',0,0,135)
for _,side in ipairs({'l','r'}) do
    -- Robert faces +Y; its right arm is on negative rig X.
    local sign=side=='l' and 1 or -1
    bone('clavicle_'..side,'spine_05',sign*12,0,140)
    bone('upperarm_'..side,'clavicle_'..side,sign*18,0,140)
    bone('lowerarm_'..side,'upperarm_'..side,sign*44,0,136)
    bone('hand_'..side,'lowerarm_'..side,sign*69,0,131)
    bone('lowerarm_twist_01_'..side,'lowerarm_'..side,sign*52,0,134)
    for i,finger in ipairs({'thumb','index','middle','ring','pinky'}) do
        local y=(i-3)*1.2
        for joint=1,3 do
            bone(finger..'_0'..joint..'_'..side,joint==1 and 'hand_'..side or finger..'_0'..(joint-1)..'_'..side,
                sign*(69+joint*2),y,131)
        end
    end
end
rig.asset={valid=true,kind='skeletal asset',Materials={}}
for _,name in ipairs({'SkinnyHead','SkinnyHands','SkinnyJacket','SkinnyTrousers','SkinnyFeet'}) do
    rig.asset.Materials[#rig.asset.Materials+1]={MaterialSlotName=name}
end
function rig.dispatch(fn,receiver,args)
    if fn=='GetNumBones' then return true,#rig.order
    elseif fn=='GetBoneName' then return true,rig.order[args[1]+1]
    elseif fn=='GetParentBone' then return true,rig.parents[args[1]]
    elseif fn=='GetBoneTransformByName' then return true,assert(rig.bones[args[1]])
    elseif fn=='SetBoneTransformByName' then
        receiver.pose=rawget(receiver,'pose') or {};receiver.pose[args[1]]=args[2]
        return true
    elseif fn=='HideBoneByName' then
        receiver.hiddenBones=rawget(receiver,'hiddenBones') or {};receiver.hiddenBones[args[1]]=true
        return true
    elseif fn=='GetNumLODs' then return true,1 end
    return false
end
return rig
