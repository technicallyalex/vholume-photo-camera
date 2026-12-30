-- Distance-paced first-person item animation. Poses are in view centimeters and
-- degrees. The wrist follows this item pose; the shoulder stays in view space.
local motion={}
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function smooth(x) x=clamp(x,0,1);return x*x*(3-2*x) end
local function follow(a,b,dt,tau) return b+(a-b)*math.exp(-dt/tau) end
-- Integrate cadence over the smoothed speed, rather than charging the whole
-- frame at its final speed. Held input then advances the same stride at any FPS.
local function stride(old,target,dt)
    if dt<=0 then return 0 end
    local tau,cap=.14,2.65
    local limit=cap*240/(1-.25*cap)
    local function area(start,seconds)
        local a=240+.25*target
        local b=.25*(start-target)
        return target/a*seconds-960*tau/a*math.log((a+b*math.exp(-seconds/tau))/(a+b))
    end
    local last=follow(old,target,dt,tau)
    if old<=limit and last<=limit then return math.max(0,area(old,dt)) end
    if old>=limit and last>=limit then return dt*cap end
    local cross=clamp(-tau*math.log((limit-target)/(old-target)),0,dt)
    if old<limit then return area(old,cross)+(dt-cross)*cap end
    return cross*cap+area(limit,dt-cross)
end
-- Ground and wall contact share one floating push per stride. The smaller
-- return load keeps the second footfall without a second hard camera kick.
local sin,cos,tau=math.sin,math.cos,2*math.pi

-- Sample a repeatable random value at each knot, in stride space. The
-- smooth join keeps velocity continuous even when a frame crosses a knot.
-- Keep the arithmetic exact on Lua builds that use doubles for integers.
local function sample(index,seed)
    local n=(index+seed)%65521
    n=(n*n+37*n+17)%65521
    return ((n*n+131*n+53)%65521)/32760-1
end

local function variation(distance,seed)
    local index=math.floor(distance)
    local blend=smooth(distance-index)
    local low=sample(index,seed)
    return low+(sample(index+1,seed)-low)*blend
end

local function pose(s)
    local clock=s.cycles*tau
    local reach=sin(clock*.293)
    local shift=sin(clock*.171+.6)
    local depth=variation(s.cycles*.72,s.seed)
    local height=variation(s.cycles*.41,s.seed+137)
    local drift=variation(s.cycles*.53,s.seed+293)
    local t=s.phase*tau+.13*shift+.09*reach+.08*drift
    local sweep=sin(t-.35)
    local lift=cos(2*t+.35*reach-.55)
    local slide=s.slideWeight
    local run=s.sprint*(1-.68*slide)
    local gain=s.weight*(.36+.61*smooth((s.speed-340)/930))*(1+.09*reach-.05*shift)
    local forward=s.forward
    local wall=s.wallWeight
    local cross=s.lateral*(1-wall)
    local push=sin(t+.45)
    local lean=s.wallLean
    local impact=s.impact
    -- Tuck the elbow toward the ribs, right edge down. The wall contact
    -- moves the arm inboard from the supporting side, with a longer float
    -- between pushes. A jump has inertia but no continuing footfalls.
    local tuck=2.85*smooth((s.travelSpeed-180)/1050)
    -- Vary the center of the arc independently of its size. The hand
    -- follows the camera, and the elbow gets the same changing push.
    local load=gain+wall
    local float=(.74*push-.19*lift)*(1+.12*depth)+.11*height
    local side=load*.09*drift
    -- The slide floats on its own slow clock. The stride stops advancing and
    -- the elbow settles while the arm still responds to turns and braking.
    local glide=slide*smooth(s.speed/460)
    local driftZ=glide*.065*variation(s.glideTime*.8,s.seed+431)
    local driftY=glide*.08*variation(s.glideTime*.65,s.seed+587)
    local turn=4.2*cross+3.8*lean
    s.swing=load*(push*(1+.10*depth)+.08*drift)
    s.pose={
        X=-1.25*run+gain*(.45*forward*cos(t)-.07*lift)+.45*wall*cos(t)+.06*load*height,
        Y=tuck-1.55*run+gain*(.48*push+.11*cross*lift)-.48*cross-lean*(.82+.48*push)+side+driftY,
        Z=3.55*run+load*float+.36*wall-.56*s.accel-.68*impact+driftZ,
        Pitch=9.4*run+load*(1.26*cos(t)-.48*lift+.24*height)-1.5*s.accel-1.7*impact+2*driftZ,
        Yaw=-4*run+gain*.95*cos(t)+turn-lean*.95*cos(t)+.2*side+2*driftY,
        Roll=33*s.bank*(1-.6*slide)+gain*1.9*sweep-2.5*cross-lean*(5.8+1.9*sweep)+.32*load*drift,
    }
end

-- wallSide is nil off the wall, -1 on the left, +1 on the right, or
-- zero when a wall run is active but the camera faces the wall directly.
function motion.tick(state,now,velocity,yaw,grounded,wallSide,sliding)
    local s=state or {time=now,speed=0,phase=0,cycles=0,accel=0,lateral=0}
    -- A new equip starts a different pattern without touching Lua's global RNG.
    if not s.seed then s.seed=math.floor(s.time*1000)%65521 end
    local dt=math.max(0,now-s.time);s.time=now
    local planar=math.sqrt(velocity.X^2+velocity.Y^2)
    local vertical=velocity.Z or 0
    local travelSpeed=math.sqrt(planar*planar+vertical*vertical)
    local wall=wallSide~=nil
    local slide=not wall and sliding==true
    local ground=not wall and not slide and grounded~=false
    s.slideWeight=follow(s.slideWeight or 0,slide and 1 or 0,dt,.16)
    s.glideTime=(s.glideTime or 0)+(slide and dt or 0)
    local speed=wall and travelSpeed or planar
    s.travelSpeed=follow(s.travelSpeed or 0,travelSpeed,dt,.16)
    local old=s.speed;s.speed=follow(old,speed,dt,.14)
    if s.speed<.01 and speed==0 then s.speed=0 end
    local acceleration=dt>0 and (s.speed-old)/dt or 0
    s.accel=follow(s.accel,clamp(acceleration/1800,-1,1),dt,.16)
    if s.speed==0 and math.abs(s.accel)<.0001 then s.accel=0 end
    local a=math.rad(yaw or 0)
    s.lateral=follow(s.lateral,clamp((-velocity.X*sin(a)+velocity.Y*cos(a))/1100,-1,1),dt,.18)
    s.forward=follow(s.forward or 0,(velocity.X*cos(a)+velocity.Y*sin(a))/math.max(planar,250),dt,.16)
    if math.abs(s.lateral)<.0001 then s.lateral=0 end
    -- Relative vertical velocity gives a damped lift on takeoff and a
    -- compression on landing proportional to the preceding fall speed.
    local vz=(ground or wall or slide) and 0 or clamp(vertical/950,-1,1)
    s.vertical=follow(s.vertical or 0,vz,dt,.19)
    s.impact=follow(s.impact or 0,vz-s.vertical,dt,.065)
    s.hz=slide and 0 or math.min(2.65,s.speed/(240+.25*s.speed))
    if ground or wall then
        s.cycles=s.cycles+stride(old,speed,dt)
        s.phase=s.cycles%1
    end
    local strength=smooth(s.speed/460)
    s.weight=follow(s.weight or 0,ground and strength or 0,dt,.10)
    s.wallWeight=follow(s.wallWeight or 0,wall and strength or 0,dt,.12)
    s.wallLean=follow(s.wallLean or 0,(wallSide or 0)*strength,dt,.18)
    s.sprint=follow(s.sprint or 0,smooth((s.speed-650)/750),dt,.18)
    s.bank=follow(s.bank or 0,smooth((s.speed-540)/980),dt,.26)
    if s.weight<.00001 then s.weight=0 end
    if s.sprint<.00001 then s.sprint=0 end
    pose(s)
    return s
end
return motion
