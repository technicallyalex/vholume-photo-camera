-- Warming the media backend must never play an extra cue or retain a
-- component after cancellation, travel or a failed file open.
local original = StaticConstructObject
local opened, messages = {}, {}
local made, destroyed, closed, fail = 0, 0, 0, false
local ue = {
    valid=function(obj) return obj and obj.valid end,
    object=function(path) return path end,
    load=function() return nil end
}
function StaticConstructObject(_,outer)
    assert(outer.valid)
    return {valid=true}
end
function ue.call(path,ctx,arg)
    assert(ctx.valid)
    if path:match(':AddComponentByClass$') then
        made=made+1
        return {valid=true}
    elseif path:match(':OpenFile$') then
        assert(ctx.NativeAudioOut==false)
        opened[#opened+1]={file=arg,play=ctx.PlayOnOpen}
        return not fail
    elseif path:match(':Close$') then
        closed=closed+1
    elseif path:match(':K2_DestroyComponent$') then
        destroyed=destroyed+1
        ctx.valid=false
    end
end
local audio=dofile(scripts..'audio.lua')(ue,'asset/',function(msg) messages[#messages+1]=msg end)
local active={pc={valid=true}}
assert(not audio.prepare(nil))
assert(made==0)
assert(audio.prepare(active.pc))
assert(#opened==1 and opened[1].file=='asset/Sounds/equip.mp4' and opened[1].play==false)
audio.finishPreparation()
audio.finishPreparation()
assert(closed==1 and destroyed==1 and #messages==0)
fail=true
assert(not audio.prepare(active.pc))
assert(#messages==1 and destroyed==2 and closed==2 and not opened[2].play)
fail=false
audio.play(active,'equip',1)
audio.play(active,'raise',2)
assert(opened[3].play and opened[4].play and opened[4].file=='asset/Sounds/raise.mp4')
audio.release(active)
assert(made==3 and closed==made and destroyed==made and #messages==1)
local newAudio, originalOpen = dofile(scripts..'audio.lua'), io.open
for _, installed in ipairs({false,true}) do
    io.open=function(path,mode)
        assert(mode=='rb' and path:match('^asset/Sounds/%a+%.mp4$'))
        if installed then return {close=function() end} end
    end
    local player=newAudio(ue,'asset/',error)
    io.open=originalOpen
    for _,cue in ipairs({'aperture','speed','iso','exposure','autoiso','mode','shutter',
        'focus','fine','frame','ratio','film','saved','open','navigate','tab','select','close',
        'start','place','rotate','pose','undo','finish','equip','raise','lower','stow',
        'lens','walk','af_lock','af_miss','dof'}) do
        local count=#opened
        player.play(active,cue,count+3)
        local core=({aperture=true,mode=true,shutter=true,focus=true,frame=true,equip=true,
            raise=true,lower=true,stow=true,lens=true,walk=true,af_lock=true,af_miss=true,dof=true})[cue]
        if not installed and not core then
            assert(#opened==count)
        else
            assert(#opened==count+1 and opened[#opened].file=='asset/Sounds/'..cue..'.mp4')
        end
    end
    if installed then
        assert(active.soundChannels.tab.player~=active.soundChannels.handling.player)
        assert(active.soundChannels.button.player~=active.soundChannels.handling.player)
        assert(active.soundChannels.button.player~=active.soundChannels.tab.player)
        player.play(active,'tab',90)
        player.play(active,'select',90.01)
        assert(opened[#opened-1].file=='asset/Sounds/tab.mp4' and opened[#opened].file=='asset/Sounds/select.mp4')
    end
    player.release(active)
end
assert(made==destroyed)
print('PASS: 33 independent audio paths and legacy kit fallback.')
local varied=newAudio(ue,scripts..'../Assets/',error)
local last
local heard={}
io.open=function(path,mode)
    assert(mode=='rb' and path:match('/Sounds/Variations/select%-%d%.mp4$'))
    return {close=function() end}
end
for i=1,32 do
    varied.play(active,'select',100+i)
    local file=opened[#opened].file
    assert(file~=last,'Repeated the same click twice')
    if i==1 then assert(file:match('/Sounds/select%.mp4$')) end
    heard[file]=true
    last=file
end
local count=0
for _ in pairs(heard) do count=count+1 end
assert(count>=3)
varied.play(active,'shutter',140,1)
assert(opened[#opened].file:match('/Sounds/Timed/48000%.mp4$'))
varied.release(active)
io.open=originalOpen
print('PASS: varied clicks without consecutive repeats and exact timed shutter path.')
-- Run the actual input handlers with no game or media device.
local file=assert(io.open(scripts..'main.lua'))
local source=file:read('*a')
file:close()
local code=[[
local function noop() end
local function gameplay() return {GetRealTimeSeconds=function()return 2 end} end
local updateLabels, updateExposure, refreshStudio=noop,noop,noop
local pending
local active={raised=true,exposure={},ui={playEffect=function(effect)assert(effect=='aperture')end},studio={focus=noop}}
local pad={pressed={},repeating={},held={},layer=function()return 'focus' end}
local binds={persist=function()return true end,wheel=1}
local exposure={mode=2,auto=false}
function exposure.step(key,n)
    if key=='mode' then exposure.mode=(exposure.mode+n-1)%4+1 end
    return true
end
local cues={}
local audio={play=function(_,cue) cues[#cues+1]=cue end}
local studioCards={'photos','lens','film','frame','exposure','subjects','about'}
local studioInputs={left='left',right='right',click='click',enter='enter'}
local input={}
local function justPressed(k) return input[k] end
local function object() return {GetMousePositionOnViewport=function() return {X=10,Y=10} end} end
]]
for _,name in ipairs({'present','adjustExposure','studioExposure','mouseDial','controllerTick','switchStudioCard','changeKeyPage','keybindTick','studioTick'}) do
    code=code..assert(source:match('local function '..name..'%b().-\nend'))..'\n'
end
assert((loadstring or load)(code..[[
for _,key in ipairs({'aperture','shutter','iso','mode'}) do
    binds.dial=key
    mouseDial(active)
end
adjustExposure(active,'mode',4)
active.exposure.isoAuto=true
adjustExposure(active,'iso',1)
studioExposure(active,{action='exposureMode',step=2},{})
studioExposure(active,{action='exposureMode',step=2},{})
studioExposure(active,{action='auto'},{})
pad.pressed.b=true
controllerTick(active,4)
assert(table.concat(cues,',')=='aperture,speed,iso,exposure,exposure,autoiso,autoiso')
active.studioCard=1
assert(switchStudioCard(active,2,5))
assert(not switchStudioCard(active,2,6))
assert(not switchStudioCard(active,nil,7))
assert(switchStudioCard(active,7,8))
assert(#cues==9 and cues[8]=='tab' and cues[9]=='tab')
active.studioLayoutCheck=100
local target
active.studio={tick=noop,focus=noop,tab=noop,focused=function() return target end,
    pointer=function(_,_,clicked) if clicked then return target end end}
pad.pressed={}
input={right=true}
studioTick(active,10)
assert(active.studioCard==1 and #cues==10 and cues[10]=='tab')
target={action='card',card=7}
input={click=true}
studioTick(active,11)
studioTick(active,12)
assert(active.studioCard==7 and #cues==11 and cues[11]=='tab')
target={action='card',card=2}
input={enter=true}
studioTick(active,13)
assert(active.studioCard==2 and #cues==12 and cues[12]=='tab', tostring(active.studioCard)..' '..table.concat(cues,','))
input={}
active.controller=true
pad.pressed.rb=true
target={action='card',card=4}
studioTick(active,14)
assert(active.studioCard==4 and #cues==13 and cues[13]=='tab', tostring(active.studioCard)..' '..table.concat(cues,','))
studioTick(active,15)
assert(#cues==14 and cues[14]=='navigate')
cancelKeyCapture,buildOptions=noop,noop
binds.groups={{'A',{'k1'}},{'B',{'k2'}}}
active.keyPage=1
active.controller=false
pad.pressed={}
input={right=true}
studioTick(active,16)
assert(active.keyPage==2 and #cues==15 and cues[15]=='tab')
target={action='bindPage',step=1}
input={click=true}
studioTick(active,17)
studioTick(active,18)
assert(active.keyPage==1 and #cues==16 and cues[16]=='tab')
active.keyPage=nil
target={action='credits',step=1}
active.studioCard=7
active.studio.pageCredits=noop
studioTick(active,19)
assert(#cues==17 and cues[17]=='select')
target=nil
studioTick(active,20)
assert(#cues==17)
print('PASS: settings tab sound once per mouse, keyboard and controller change.')
]]))()
print('PASS: exposure wheel, settings and controller dispatch, no duplicate or blocked clicks.')
StaticConstructObject=original
print('PASS: silent media preparation, failure cleanup, normal cue autoplay and channel reuse.')

