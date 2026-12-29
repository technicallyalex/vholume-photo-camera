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
audio.prepare(nil)
assert(made==0)
audio.prepare(active.pc)
assert(#opened==1 and opened[1].file=='asset/Sounds/equip.mp4' and opened[1].play==false)
audio.finishPreparation()
audio.finishPreparation()
assert(closed==1 and destroyed==1 and #messages==0)
fail=true
audio.prepare(active.pc)
assert(#messages==1 and destroyed==2 and closed==2 and not opened[2].play)
fail=false
audio.play(active,'equip',1)
audio.play(active,'raise',2)
assert(opened[3].play and opened[4].play and opened[4].file=='asset/Sounds/raise.mp4')
audio.release(active)
assert(made==3 and closed==made and destroyed==made and #messages==1)
StaticConstructObject=original
print('PASS: silent media preparation, failure cleanup, normal cue autoplay and channel reuse.')
