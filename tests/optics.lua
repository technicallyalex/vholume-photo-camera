local beforeType=math.type
math.type=math.type or function(n) return n==math.floor(n) and 'integer' or 'float' end
local cvars={}
local sys={}
function sys:GetConsoleVariableIntValue(n) return cvars[n] or 0 end
sys.GetConsoleVariableFloatValue=sys.GetConsoleVariableIntValue
function sys:ExecuteConsoleCommand(pc,line)
    local key,value=line:match('^(%S+) (%S+)$');cvars[key]=assert(tonumber(value))
end
local ue={valid=function(x) return x~=nil end}
local exposure={dofBoost=4,dofStrengths={1,2,4,8}}
local optics=dofile(scripts..'optics.lua')(ue,function() return sys end,nil,function() end,{},exposure)
local a={raised=true,pc={},focalLength=50,lens={PostProcessSettings={}},exposure={aperture=1},
    rect={filmWidth=36,fullWidth=1920,w=1920}}
cvars['r.DOF.Kernel.MaxForegroundRadius']=.025
cvars['r.DOF.Kernel.MaxBackgroundRadius']=.025
cvars['r.DOF.Scatter.ForegroundCompositing']=1
optics.apply(a)
assert(cvars['r.DOF.Kernel.MaxForegroundRadius']<=.0125,'boost expands the foreground halo footprint')
assert(cvars['r.DOF.Kernel.MaxBackgroundRadius']<=.025,'boost expands the background footprint beyond the native limit')
assert(cvars['r.DOF.Scatter.ForegroundCompositing']==0,'additive foreground scatter leaks across occluders')
assert(a.lens.PostProcessSettings.DepthOfFieldFstop==.125,'DOF strength no longer affects the optical aperture')
a.liftingFinder=true
optics.apply(a)
assert(a.lens.PostProcessSettings.DepthOfFieldFocalDistance==0)
a.liftingFinder=nil
optics.apply(a)
assert(a.lens.PostProcessSettings.DepthOfFieldFocalDistance==optics.distance)
optics.release(a,a.pc)
assert(cvars['r.DOF.Kernel.MaxForegroundRadius']==.025)
assert(cvars['r.DOF.Scatter.ForegroundCompositing']==1)
optics.apply(a)
cvars['r.DOF.Scatter.ForegroundCompositing']=2 -- another tool changes it
optics.release(a,a.pc)
assert(cvars['r.DOF.Scatter.ForegroundCompositing']==2,'cleanup overwrote an external renderer change')

local carry = {
    pc = {},
    firstPerson = {
        FieldOfView = 90,
        PostProcessBlendWeight = .6,
        PostProcessSettings = {
            bOverride_DepthOfFieldFocalDistance = false,
            DepthOfFieldFocalDistance = 480,
            bOverride_DepthOfFieldFstop = false,
            DepthOfFieldFstop = 4,
            bOverride_DepthOfFieldMinFstop = false,
            DepthOfFieldMinFstop = 1,
            bOverride_DepthOfFieldSensorWidth = true,
            DepthOfFieldSensorWidth = 24,
            bOverride_DepthOfFieldDepthBlurRadius = true,
            DepthOfFieldDepthBlurRadius = .1,
        },
    },
    viewmodel = {visible=true, bob={weight=0, travelSpeed=0}},
}
local pp = carry.firstPerson.PostProcessSettings
cvars['r.DOF.Kernel.MaxBackgroundRadius'] = .03
optics.tickCarry(carry,false)
assert(not carry.carryBlur and pp.DepthOfFieldFocalDistance==480)
carry.viewmodel.bob.travelSpeed = 125
optics.tickCarry(carry,false)
assert(carry.carryBlur and pp.bOverride_DepthOfFieldFocalDistance)
assert(cvars['r.DOF.Kernel.MaxBackgroundRadius']==.0005 and cvars['r.DOF.Kernel.MaxForegroundRadius']==.0025)
local walkingFstop = pp.DepthOfFieldFstop
carry.viewmodel.bob = {weight=0,travelSpeed=750}
optics.tickCarry(carry,false)
assert(pp.DepthOfFieldFstop < walkingFstop,'airborne travel does not increase carry blur')
local airborneFstop = pp.DepthOfFieldFstop
carry.viewmodel.bob = {weight=1,travelSpeed=1550}
optics.tickCarry(carry,false)
assert(pp.DepthOfFieldFstop < airborneFstop,'faster travel does not increase carry blur')
assert(carry.firstPerson.PostProcessBlendWeight==.6,'carry changed the game camera blend')
for _, state in ipairs({'studio','raised','menuOpen','stowAt'}) do
    carry[state] = true
    optics.tickCarry(carry,false)
    assert(not carry.carryBlur and pp.DepthOfFieldFocalDistance==480 and not pp.bOverride_DepthOfFieldFocalDistance,
        'carry focus leaked into '..state)
    assert(cvars['r.DOF.Kernel.MaxBackgroundRadius']==.03 and cvars['r.DOF.Kernel.MaxForegroundRadius']==.025)
    carry[state] = nil
    optics.tickCarry(carry,false)
    assert(carry.carryBlur)
end
carry.viewmodel.inspectMove = true
optics.tickCarry(carry,false)
assert(not carry.carryBlur,'carry blur during Studio transition')
carry.viewmodel.inspectMove = nil
optics.tickCarry(carry,false)
optics.tickCarry(carry,true)
assert(not carry.carryBlur and pp.DepthOfFieldSensorWidth==24,'capture did not restore stock postprocess')
optics.tickCarry(carry,false)
pp.DepthOfFieldFstop = 11 -- another writer takes over
optics.release(carry,carry.pc)
assert(pp.DepthOfFieldFstop==11 and pp.DepthOfFieldFocalDistance==480)
math.type=beforeType
print('PASS: bounded foreground/background blur at strongest boost, retained optical strength and conditional renderer restoration.')
print('PASS: movement-paced carry softness, original camera settings restored for Studio/finder/capture and externally owned settings retained.')
