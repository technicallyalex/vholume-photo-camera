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
local function pose(s)
    local clock=s.cycles*tau
    local reach=sin(clock*.293)
    local shift=sin(clock*.171+.6)
    local t=s.phase*tau+.13*shift+.09*reach
    local sweep=sin(t-.35)
    local lift=cos(2*t+.35*reach-.55)
    local run=s.sprint
    local gain=s.weight*(.36+.61*smooth((s.speed-340)/930))*(1+.12*reach-.06*shift)
    local forward=s.forward
    local cross=s.lateral
    local wall=s.wallWeight
    local push=sin(t+.45)
    local lean=s.wallLean
    local impact=s.impact
    -- Tuck the elbow toward the ribs, right edge down. The wall contact
    -- moves the arm inboard from the supporting side, with a longer float
    -- between pushes. A jump has inertia but no continuing footfalls.
    local tuck=2.85*smooth((s.travelSpeed-180)/1050)
    local float=.74*push-.19*lift
    s.swing=(gain+wall)*push
    s.pose={
        X=-1.25*run+gain*(.45*forward*cos(t)-.07*lift)+.45*wall*cos(t),
        Y=tuck-1.55*run+gain*(.48*push+.11*cross*lift)-.48*cross-lean*(.82+.48*push),
        Z=3.55*run+(gain+wall)*float+.36*wall-.56*s.accel-.68*impact,
        Pitch=9.4*run+(gain+wall)*(1.26*cos(t)-.48*lift)-1.5*s.accel-1.7*impact,
        Yaw=-4*run+gain*.95*cos(t)-2.2*cross-lean*(1.9+.95*cos(t)),
        Roll=33*s.bank+gain*1.9*sweep-2.5*cross-lean*(5.8+1.9*sweep),
    }
end

-- wallSide is nil off the wall, -1 on the left, +1 on the right, or
-- zero when a wall run is active but the camera faces the wall directly.
function motion.tick(state,now,velocity,yaw,grounded,wallSide)
    local s=state or {time=now,speed=0,phase=0,cycles=0,accel=0,lateral=0}
    local dt=math.max(0,now-s.time);s.time=now
    local planar=math.sqrt(velocity.X^2+velocity.Y^2)
    local vertical=velocity.Z or 0
    local travelSpeed=math.sqrt(planar*planar+vertical*vertical)
    local wall=wallSide~=nil
    local ground=not wall and grounded~=false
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
    local vz=(ground or wall) and 0 or clamp(vertical/950,-1,1)
    s.vertical=follow(s.vertical or 0,vz,dt,.19)
    s.impact=follow(s.impact or 0,vz-s.vertical,dt,.065)
    s.hz=math.min(2.65,s.speed/(240+.25*s.speed))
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
