local motion=dofile(scripts..'carry_motion.lua')
local function run(speed,fps)
    local s
    for i=0,5*fps do s=motion.tick(s,i/fps,{X=speed,Y=0,Z=500},0) end
    return s
end
local walk,jog,sprint=run(300,60),run(700,60),run(1500,60)
assert(walk.hz<jog.hz and jog.hz<sprint.hz and sprint.hz<=2.65)
assert(sprint.pose.Roll > 18 and sprint.pose.X < 0,'sprint must tuck and bank the right side down')
for _,fps in ipairs({5,15,30,60,144}) do
    local s=run(1500,fps)
    assert(math.abs(s.hz-sprint.hz)<.001)
    for i=1,4*fps do
        local previous=s.pose
        s=motion.tick(s,5+i/fps,{X=0,Y=0,Z=0},0)
        assert(math.abs(s.pose.Roll-previous.Roll)<220/fps+.25,'braking pose snaps fps='..fps..' frame='..i..' delta='..math.abs(s.pose.Roll-previous.Roll))
    end
    assert(s.speed==0 and math.abs(s.pose.Roll)<.001 and math.abs(s.pose.Z)<.001)
end
local delayed=run(1000,60);local oldPhase=delayed.phase
delayed=motion.tick(delayed,5.4,{X=1000,Y=0,Z=0},0)
assert(math.abs(((delayed.phase-oldPhase)%1)-(.4*delayed.hz)%1)<.0001,'frame delay slowed the stride clock')
local a=run(0,60);assert(a.pose.Roll==0 and a.pose.X==0 and a.hz==0,'idle cycle drifts')
local air=run(1000,60);local phase=air.phase
for i=1,120 do air=motion.tick(air,5+i/60,{X=1000,Y=0,Z=-900},0,false) end
assert(air.phase==phase and air.weight==0,'running cycle continues in the air')
assert(air.travelSpeed>1300,'airborne speed did not include vertical movement')
local vertical=motion.tick(nil,0,{X=0,Y=0,Z=0},0,false)
vertical=motion.tick(vertical,.08,{X=0,Y=0,Z=-800},0,false)
assert(vertical.travelSpeed>0 and vertical.travelSpeed<800 and vertical.weight==0,
    'vertical speed must ease in without starting a grounded gait')
local stopped=motion.tick(vertical,.14,{X=0,Y=0,Z=0},0,false)
assert(stopped.travelSpeed>0 and stopped.travelSpeed<800,'blur should decay at rest')
-- Identical held inputs split into different frame intervals must integrate
-- the same acceleration, cap crossing and braking distance. The fine-step run
-- is an independent numerical reference, including the cadence ceiling.
local function profile(fps)
    local s=motion.tick(nil,0,{X=0,Y=0,Z=0},0,true);local t=0;local stages={}
    for _,speed in ipairs({300,700,1400,2000,0})do
        for i=1,2*fps do t=t+1/fps;s=motion.tick(s,t,{X=speed,Y=0,Z=0},0,true)end
        stages[#stages+1]=s.phase
    end
    return stages
end
local reference={};local speed=0;local phase=0;local fine=6000
for _,target in ipairs({300,700,1400,2000,0})do
    local start=speed
    for i=1,2*fine do
        local midpoint=target+(start-target)*math.exp(-(i-.5)/fine/.14)
        phase=(phase+math.min(2.65,midpoint/(240+.25*midpoint))/fine)%1
    end
    speed=target+(start-target)*math.exp(-2/.14)
    reference[#reference+1]=phase
end
for _,fps in ipairs({5,15,30,60,144})do
    for i,phase in ipairs(profile(fps))do
        assert(math.abs((phase-reference[i]+.5)%1-.5)<.0001,'stride integration varies with FPS at stage '..i..', fps '..fps)
    end
end
-- Sample the same point in eight successive strides. Variations must be
-- perceptible without large discontinuities at a phase wrap.
local lo,hi=math.huge,-math.huge
for i=1,8 do
    sprint=motion.tick(sprint,sprint.time+1/sprint.hz,{X=1500,Y=0,Z=0},0,true)
    lo=math.min(lo,sprint.pose.Z);hi=math.max(hi,sprint.pose.Z)
end
assert(hi-lo>.12 and hi-lo<1.4,'stride depth does not vary naturally')
local function wallRun(side,fps,speed)
    local v={X=speed,Y=0,Z=500}
    local s=motion.tick(nil,0,v,0,false,side)
    local low,high=math.huge,-math.huge
    for i=1,3*fps do
        s=motion.tick(s,i/fps,v,0,false,side)
        if i>2*fps then low=math.min(low,s.pose.Z);high=math.max(high,s.pose.Z) end
    end
    assert(s.weight==0 and s.wallWeight>.99 and high-low>1,'no wall push')
    return s
end
local left,right=wallRun(-1,60,1300),wallRun(1,60,1300)
-- Matched velocities should keep the same push and pitch on the ground
-- and on a wall. Wall contact still has independent left/right bank.
local g,w
for i=0,300 do
    local v={X=1400,Y=0,Z=0}
    g=motion.tick(g,i/60,v,0,true)
    w=motion.tick(w,i/60,v,0,false,1)
    if i>=180 then
        assert(math.abs(g.pose.Z-w.pose.Z+.36)<.20 and math.abs(g.pose.Pitch-w.pose.Pitch)<.35)
        assert(g.pose.Y>.65 and w.pose.Y>-.1,'running grip crowded center')
    end
end
assert(left.pose.Roll-right.pose.Roll>7 and left.pose.Y>right.pose.Y,'wall lean did not mirror')
assert(left.hz>wallRun(1,60,700).hz and left.hz>run(1300,60).hz,'wall cadence ignores vertical travel')
for _,fps in ipairs({15,30,144}) do
    assert(math.abs(left.cycles-wallRun(-1,fps,1300).cycles)<.0001)
end
local exitPhase=left.phase
for i=1,120 do left=motion.tick(left,3+i/60,{X=1300,Y=0,Z=-850},0,false) end
assert(left.phase==exitPhase and left.wallWeight<.001 and left.weight==0)
left=motion.tick(left,5.06,{X=1300,Y=0,Z=0},0,true)
assert(left.impact>.3,'missing landing compression')
-- Compare the upper and lower limits independently. A vertical offset
-- alone would move both together without changing the length of the swing.
local function measure(speed,side,start)
    local v={X=speed,Y=0,Z=0}
    local state=motion.tick(nil,start,v,0,not side,side)
    local low,high,span,hand={},{},{},{}
    for i=1,45*240 do
        state=motion.tick(state,start+i/240,v,0,not side,side)
        local cycle=math.floor(state.cycles)
        if cycle>=40 then break end
        if cycle>=8 and cycle<40 then
            local pose=state.pose
            low[cycle]=math.min(low[cycle] or math.huge,pose.Z)
            high[cycle]=math.max(high[cycle] or -math.huge,pose.Z)
            span[cycle]=high[cycle]-low[cycle]
            if state.phase>.25 and not hand[cycle] then hand[cycle]=pose.Y end
        end
    end
    local function range(values)
        local min,max=math.huge,-math.huge
        for i=8,39 do
            min=math.min(min,values[i])
            max=math.max(max,values[i])
        end
        return max-min
    end
    local bottom,top,depth,sideways=range(low),range(high),range(span),range(hand)
    assert(bottom>.04 and top>.04 and depth>.06 and sideways>.03)
    assert(bottom<.6 and top<.6 and depth<.8 and sideways<.45)
    print(string.format('PASS: %d speed, wall %d, 32 strides. Low/high/depth/lateral ranges %.3f %.3f %.3f %.3f cm',
        speed,side or 0,bottom,top,depth,sideways))
end
for _,speed in ipairs({300,700,1500}) do
    measure(speed,nil,0)
    measure(speed,-1,0)
    measure(speed,1,0)
end
local function steady(fps,start)
    local s
    for i=0,6*fps do s=motion.tick(s,start+i/fps,{X=1200,Y=0,Z=0},0,true) end
    return s
end
local base=steady(60,0)
for _,fps in ipairs({5,15,30,144}) do
    local match=steady(fps,0)
    for key,value in pairs(base.pose) do assert(math.abs(match.pose[key]-value)<.001) end
    assert(math.abs(match.swing-base.swing)<.001)
end
assert(math.abs(steady(60,1.4).pose.Z-base.pose.Z)>.001,'new equip repeats the same pattern')

local function direction(v,yaw,ground,wall,slide)
    local s
    for i=0,180 do s=motion.tick(s,i/60,v,yaw,ground,wall,slide) end
    return s.pose.Yaw
end
local forward={X=1200,Y=0,Z=0}
local rightward={X=1200,Y=600,Z=0}
local leftward={X=1200,Y=-600,Z=0}
for _,ground in ipairs({true,false}) do
    local center=direction({X=math.sqrt(1200^2+600^2),Y=0,Z=0},0,ground)
    local rightTurn=direction(rightward,0,ground)
    local leftTurn=direction(leftward,0,ground)
    assert(rightTurn>center+1 and leftTurn<center-1)
    assert(math.abs(rightTurn+leftTurn-2*center)<.001)
    assert(math.abs(direction({X=-600,Y=1200,Z=0},90,ground)-rightTurn)<.001)
end
local rightWall=direction(forward,0,false,1)
local leftWall=direction(forward,0,false,-1)
assert(rightWall>leftWall+5)
assert(direction(rightward,0,true,nil,true)>direction(leftward,0,true,nil,true)+3)
print('PASS: directional carry in camera space, mirrored wall yaw, airborne travel and sliding turns.')

local function slideProfile(fps)
    local s=run(1500,fps)
    local phase=s.phase
    local low,high=math.huge,-math.huge
    for i=1,6*fps do
        local old=s.pose
        s=motion.tick(s,5+i/fps,{X=1500,Y=0,Z=0},0,true,nil,true)
        assert(s.phase==phase and s.hz==0,'footfalls continued during slide')
        assert(math.abs(s.pose.Roll-old.Roll)<150/fps+.25,'slide entry snapped')
        if i>2*fps then
            low=math.min(low,s.pose.Z)
            high=math.max(high,s.pose.Z)
        end
    end
    assert(high-low<.14 and math.abs(s.swing)<.001)
    local glide=s.pose.Z
    for i=1,2*fps do
        local old=s.pose
        s=motion.tick(s,11+i/fps,{X=1500,Y=0,Z=0},0,true)
        assert(math.abs(s.pose.Roll-old.Roll)<150/fps+.25,'slide exit snapped')
    end
    assert(s.hz>0 and s.weight>.99 and s.slideWeight<.001)
    return glide,high-low
end
local glide,range=slideProfile(60)
for _,fps in ipairs({5,15,30,144}) do assert(math.abs(slideProfile(fps)-glide)<.001) end
print(string.format('PASS: slide stride paused, smooth entry and exit, steady vertical range %.3f cm.',range))
print('PASS: distance-paced varied gait, right-down bank, mirrored wall stride, airborne release and landing.')


