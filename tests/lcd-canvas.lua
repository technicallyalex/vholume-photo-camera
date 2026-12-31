local draws,released,ended={},0,0
local function object() return {valid=true} end
local lib={valid=true}
local expectedScale,imports,fontAtlas=2,0
function lib:CreateRenderTarget2D(pc,w,h,format) assert(w==1024*expectedScale and h==576*expectedScale and format==2);return object() end
function lib:ImportFileAsTexture2D() imports=imports+1;fontAtlas=object();return fontAtlas end
function lib:ClearRenderTarget2D() end
function lib:BeginDrawCanvasToRenderTarget(pc,target,a,b,c)
    assert(a==b and b==c and next(a)==nil,'stale render target output')
    assert(not target.lastContext or target.lastContext==a,'allocated another retained canvas output')
    target.lastContext=a
    a.Canvas=object()
end
function lib:EndDrawCanvasToRenderTarget() ended=ended+1 end
function lib:ReleaseRenderTarget2D() released=released+1 end
local ue={valid=function(o) return type(o)=='table' and o.valid end,load=function() return object() end,
    object=function() return lib end,call=function(path,receiver,...)
        draws[#draws+1]={path=path,args={...}}
        if path:match('K2_TextSize$') then error('K2_TextSize is native C++ only, not a reflected function') end
        if path:match('K2_StrLen$') then local args={...};return {X=#args[2]*8,Y=16} end
    end}
local renderer=dofile(scripts..'lcd_canvas.lua')(ue,object(),{width=1024,height=576})
local proxy=renderer.ue
local widget=proxy.object('/Script/UMG.Default__WidgetBlueprintLibrary'):Create()
local root=renderer.construct(proxy.object('/Script/UMG.CanvasPanel'),widget.WidgetTree)
widget.WidgetTree.RootWidget=root
local border=renderer.construct(proxy.object('/Script/UMG.Border'),widget.WidgetTree)
local slot=proxy.call('/Script/UMG.CanvasPanel:AddChildToCanvas',root,border)
slot:SetPosition({X=20,Y=30});slot:SetSize({X=200,Y=80})
border:SetBrushColor({R=.1,G=.2,B=.3,A=1})
local label=renderer.construct(proxy.object('/Script/UMG.TextBlock'),widget.WidgetTree)
local textSlot=proxy.call('/Script/UMG.CanvasPanel:AddChildToCanvas',root,label)
textSlot:SetPosition({X=24,Y=34});textSlot:SetSize({X=160,Y=32})
label:SetText('CAMERA READY');label:SetFont({FontObject=object(),Size=24})
label:SetColorAndOpacity({SpecifiedColor={R=1,G=1,B=1,A=1}})
label:SetAutoWrapText(true)
renderer.tick(0);assert(ended==1 and renderer.lastFrame.texts==1 and renderer.lastFrame.quads==1)
assert(renderer.width==1024 and renderer.pixelWidth==2048 and renderer.lastFrame.glyphs==11,'LCD must supersample actual glyphs without scaling hit coordinates')
for _,d in ipairs(draws) do assert(not d.path:match('K2_DrawText$'),'LCD still enlarges bitmap font glyphs') end
local count=#draws;renderer.tick(1);assert(#draws==count,'unchanged LCD redrawn')
fontAtlas.valid=false
label:SetText('50 mm');renderer.tick(2);assert(ended==2)
assert(imports==2,'a collected transient glyph atlas was not reimported')
label:SetText('50 mm');renderer.tick(2.1);assert(ended==2,'identical queue/status value redrew LCD')
label:SetText('‹ 50 mm ±');renderer.tick(2.2);assert(renderer.lastFrame.glyphs==6,'UTF-8 glyphs split into bytes')
local collected=renderer.target
collected.valid=false
assert(renderer.ensureTarget()~=collected,'Collected carry render target was not reconstructed on rebind')
renderer.tick(2.3);assert(renderer.lastFrame.glyphs==6,'Recovered target was not repainted')
proxy.call('/Script/UMG.Widget:SetVisibility',label,2)
renderer.tick(3);assert(renderer.lastFrame.texts==0)
local clip=renderer.construct(proxy.object('/Script/UMG.CanvasPanel'))
local cs=proxy.call('/Script/UMG.CanvasPanel:AddChildToCanvas',root,clip)
cs:SetPosition({X=100,Y=200});cs:SetSize({X=20,Y=10});proxy.call('/Script/UMG.Widget:SetClipping',clip,1)
local sprite=renderer.construct(proxy.object('/Script/UMG.Image'))
local ss=proxy.call('/Script/UMG.CanvasPanel:AddChildToCanvas',clip,sprite)
ss:SetPosition({X=0,Y=0});ss:SetSize({X=160,Y=60})
renderer.tick(3.1)
assert(renderer.lastFrame.quads==1,'unbound sprite painted a white rectangle over the LCD')
sprite:SetBrushFromTexture(object())
proxy.call('/Script/UMG.Widget:SetRenderTranslation',sprite,{X=-60,Y=-20})
renderer.tick(3.2)
local quad=draws[#draws].args
assert(quad[2].X==200 and quad[2].Y==400 and quad[3].X==40 and quad[3].Y==20,'sprite escaped the LCD cell clipping')
assert(math.abs(quad[4].X-3/8)<1e-9 and math.abs(quad[4].Y-2/6)<1e-9 and quad[5].X==1/8,'sprite UV does not select its atlas cell')
renderer.sprite(sprite,clip)
local before=#draws
proxy.call('/Script/UMG.Widget:SetRenderTranslation',sprite,{X=-40,Y=-20})
renderer.tick(3.4)
assert(#draws==before+1,'sprite-only update redrew static controls')
proxy.call('/Script/UMG.Widget:SetRenderTranslation',sprite,{X=-20,Y=-20})
proxy.call('/Script/UMG.Widget:SetVisibility',label,3)
label:SetText('A'..string.char(240,159,147,183)..'B')
renderer.tick(3.6)
assert(renderer.lastFrame.glyphs==3,'unsupported Unicode must produce one fallback glyph')
proxy.call('/Script/UMG.Widget:SetVisibility',widget,2)
renderer.tick(4);assert(renderer.lastFrame.quads==0,'hidden menu still draws its background')
local shared=dofile(scripts..'lcd_canvas.lua')(ue,object(),{width=1024,height=576,panelOwner=renderer})
assert(shared.target==renderer.target and renderer.dirty and not renderer.drawnAt)
shared.release();shared.release()
assert(released==0 and renderer.target,'settings freed the carry target')
renderer.release();renderer.release();assert(released==1)
assert(not widget:IsValid())
expectedScale=4
local large=dofile(scripts..'lcd_canvas.lua')(ue,object(),{width=1024,height=576,pixelScale=4})
assert(large.width==1024 and large.height==576 and large.pixelWidth==4096 and large.pixelHeight==2304)
expectedScale=2
local small=dofile(scripts..'lcd_canvas.lua')(ue,object(),{width=1024,height=576,panelOwner=large})
assert(small.target~=large.target and not small.borrowed,'wrong resolution borrowed')
small.release();large.release();assert(released==3)
print('PASS: matched panel handoff, invalidation, independent scaled targets and single release.')
print('PASS: direct LCD render target, real Canvas draw calls, named out parameters, dirty updates, visibility and idempotent release.')
