local rig=dofile(scripts..'../../../../tests/hand-rig.lua')
local calls,actors,nodes,logs={},{},{},{}
local viewportAdds=0
local failDetach=false
local function node(kind)
    local n={valid=true,kind=kind,address=#nodes+1};nodes[#nodes+1]=n
    return setmetatable(n,{__index=function(_,key)
        -- Imported Unreal objects are not retained LCD drawing-tree nodes.
        if key=='_lcd' then return nil end
        return function(self,...)
            if key=='GetAddress' then return self.address end
            if key=='GetPlayerPawn' then local pc=(...);return pc.pawn end
            if key=='Create' then local w=node('widget');w.WidgetTree=node('tree');return w end
            if key=='ImportFileAsTexture2D' then return node('texture') end
            if key=='CreateRenderTarget2D' then return node('render target') end
            if key=='BeginDrawCanvasToRenderTarget' then local pc,target,out=...;out.Canvas=node('canvas') end
            if key=='SetText' then self.text=(...) end
        end
    end})
end
local ue={valid=function(n) return type(n)=='table' and rawget(n,'valid')==true end,object=node}
local scratchHit={}
function ue.discardHit() return scratchHit end
ue.load=function(path)
    if path:match('SK_RobertSkinny') then return rig.asset end
    local o=node(path)
    if path:match('Mi_RobertBodyBoudim') then o.Parent=node('opaque material');o.Parent.BlendMode=0 end
    return o
end
function ue.call(path,receiver,...)
    assert(ue.valid(receiver),'invalid receiver: '..path)
    local args={...};local fn=path:match(':([^:]+)$')
    calls[#calls+1]={fn=fn,receiver=receiver,args=args}
    local handled,result=rig.dispatch(fn,receiver,args)
    if handled then return result end
    if fn=='AddComponentByClass' then
        local c=node(args[1].kind);c.owner=receiver
        receiver.components=rawget(receiver,'components') or {};table.insert(receiver.components,c)
        return c
    elseif fn=='GetComponentByClass' then local lens=node('lens');lens.PostProcessSettings={};return lens
    elseif fn=='CreateDynamicMaterialInstance' or fn=='AddChildToCanvas' then return node(fn)
    elseif fn=='SetStaticMesh' or fn=='K2_AttachToComponent' then return true
    elseif fn=='SetViewTargetWithBlend' then receiver.target=args[1]
    elseif fn=='SetOwner' then receiver.owner=args[1]
    elseif fn=='GetPawn' then error('Controller:GetPawn is not exposed by the shipped game')
    elseif fn=='GetPlayerPawn' then return args[1].pawn
    elseif fn=='SetActorHiddenInGame' then receiver.hidden=args[1]
    elseif fn=='K2_SetActorLocationAndRotation' then receiver.location,receiver.rotation=args[1],args[2]
    elseif fn=='K2_GetComponentLocation' then return {X=29.21,Y=0,Z=0}
    elseif fn=='K2_GetComponentRotation' then return {Pitch=0,Yaw=180,Roll=0}
    elseif fn=='GetCameraLocation' then return {X=0,Y=0,Z=0}
    elseif fn=='GetCameraRotation' then return {Pitch=0,Yaw=0,Roll=0}
    elseif fn=='GetFOVAngle' then return 36
    elseif fn=='SetVectorParameterValue' and args[1]=='TintColorAndOpacity' then receiver.tint=args[2]
    elseif fn=='SetTextureParameterValue' then
        if failDetach and args[1]=='SlateUI' and args[2]==nil then error('injected display detach failure') end
        receiver.texture=args[2]
    elseif fn=='K2_TextSize' then error('K2_TextSize is not reflected')
    elseif fn=='K2_StrLen' then return {X=#args[2]*8,Y=16}
    elseif fn=='AddToViewport' then viewportAdds=viewportAdds+1
    elseif fn=='K2_DestroyActor' then
        receiver.valid=false
        for _,c in ipairs(rawget(receiver,'components') or {}) do c.valid=false end
    end
end
local world={}
function world:SpawnActor(class)
    local a=node(class.kind);actors[#actors+1]=a;return a
end
local function active()
    local pc=node('controller');pc.PlayerCameraManager=node('manager')
    local pawn=node('pawn');pawn.GetWorld=function() return world end;pc.pawn=pawn
    return {pawn=pawn,pc=pc,firstPerson=node('camera')}
end
local function pose() return {X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0} end
local vm=dofile(scripts..'viewmodel.lua')(ue,pose,function(s) logs[#logs+1]=s end)
local a=active();vm.play(a,'equip',0);vm.tick(a,.46,false)
assert(a.viewmodel and a.viewmodel.hands and #logs==0,logs[1])
local h=a.viewmodel.hands
local function distance(a,b) return math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2) end
local function near(a,b) assert(math.abs(a-b)<1e-7,tostring(a)..' ~= '..tostring(b)) end
for _,side in ipairs({'r'}) do
    local upper,lower,hand='upperarm_'..side,'lowerarm_'..side,'hand_'..side
    near(distance(h.mesh.pose[upper].Translation,h.mesh.pose[lower].Translation),distance(rig.bones[upper].Translation,rig.bones[lower].Translation))
    near(distance(h.mesh.pose[lower].Translation,h.mesh.pose[hand].Translation),distance(rig.bones[lower].Translation,rig.bones[hand].Translation))
    for n,t in pairs(h.mesh.pose) do
        near(t.Rotation.X^2+t.Rotation.Y^2+t.Rotation.Z^2+t.Rotation.W^2,1)
        assert(t.Translation.X==t.Translation.X and t.Translation.Y==t.Translation.Y and t.Translation.Z==t.Translation.Z,n)
    end
end
assert(h.mesh.hiddenBones and h.mesh.hiddenBones.clavicle_l,'left arm was not hidden')
assert(not h.mesh.pose.hand_l,'left hand should not receive an articulated grip')
assert(h.material,'private non-fading hand material missing')
local original=rig.bones.index_03_r.Translation
local hands=dofile(scripts..'hands.lua')(ue)
hands.tick(a.viewmodel,0);local open=h.mesh.pose.index_03_r.Translation
hands.tick(a.viewmodel,1);local closed=h.mesh.pose.index_03_r.Translation
assert(distance(open,closed)>.25,'fingers did not articulate')
hands.tick(a.viewmodel,.501);local half=h.mesh.pose.index_03_r.Translation
hands.tick(a.viewmodel,.502);local nextHalf=h.mesh.pose.index_03_r.Translation
assert(distance(half,nextHalf)>1e-6,'finger closing is quantized instead of continuous')
assert(h.gripPoints.index_01_r.Z>h.gripPoints.pinky_01_r.Z,'knuckles are not aligned down the vertical camera grip')
for _,finger in ipairs({'index','middle','ring','pinky'}) do
    for joint=2,3 do
        local hinge=h.hingeAngles[finger][joint]
        assert(hinge.splay==0 and hinge.bend>=0 and hinge.bend<=105,'distal finger joints twist sideways or hyperextend')
    end
end
for n,t in pairs(h.mesh.pose) do
    local parent=h.mesh.pose[rig.parents[n]]
    if parent then near(distance(t.Translation,parent.Translation),distance(rig.bones[n].Translation,rig.bones[rig.parents[n]].Translation)) end
end
assert(rig.bones.index_03_r.Translation==original,'reference rig mutated')
local shown={}
for _,call in ipairs(calls) do
    if call.fn=='ShowMaterialSection' then shown[call.args[1]]=call.args[3] end
end
assert(shown[0]==false and shown[1]==true and shown[2]==true and shown[3]==false and shown[4]==false)
print('PASS: right-hand grip and sleeve, opaque material, hidden left arm, preserved arm lengths, finger curl and unchanged reference rig.')

local s=dofile(scripts..'studio_screen.lua')(ue,pose)
-- Pressing 6 from stowed completes the inspection blend before the hand stops.
local direct={inspectAmount=1,inspectorLens=node('inspection lens')}
direct.inspectorLens.PostProcessSettings={}
s.focus(a,direct,29.7)
near(direct.inspectorLens.PostProcessSettings.DepthOfFieldFocalDistance,26.91)
s.focus(a,direct,32)
near(direct.inspectorLens.PostProcessSettings.DepthOfFieldFocalDistance,29.21)
local origin={X=0,Y=0,Z=0};local front={Pitch=0,Yaw=180,Roll=0}
local x,y=s.hit(origin,{X=1,Y=0,Z=0},{X=20,Y=0,Z=0},front)
near(x,512);near(y,288)
x,y=s.hit(origin,{X=20,Y=2,Z=1},{X=20,Y=0,Z=0},front)
near(x,716.8);near(y,185.6)
assert(s.hit(origin,{X=1,Y=1,Z=0},{X=20,Y=0,Z=0},front)==nil)
assert(s.hit(origin,{X=-1,Y=0,Z=0},{X=20,Y=0,Z=0},front)==nil)
assert(s.hit(origin,{X=0,Y=1,Z=0},{X=20,Y=0,Z=0},front)==nil)
assert(s.hit(origin,{X=1,Y=0,Z=0},{X=20,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0})==nil)
x,y=s.hit(origin,{X=0,Y=1,Z=0},{X=0,Y=20,Z=0},{Pitch=0,Yaw=-90,Roll=0})
near(x,512);near(y,288)
print('PASS: rear-display perspective hit mapping, off-screen/parallel/backface rejection and rotated display.')

local rect={width=1920,height=1080,dpi=1.5,columns=3,rows=2,portrait=false}
local ui={widget=node('Studio'),worldSurface=true,renderer={target=node('target'),tick=function() end}}
a.studio=ui
assert(vm.attachStudio(a,ui,rect,1))
assert(a.pc.target==a.viewmodel.inspector)
assert(a.viewmodel.actor.owner==a.viewmodel.inspector,'OnlyOwnerSee body is invisible to the Studio inspection view')
assert(a.viewmodel.displayMaterial.texture==ui.renderer.target)
assert(ui.mapPointer(640,360)==nil,'click accepted during inspection movement')
local lens=a.viewmodel.inspectorLens.PostProcessSettings
local function checkLight(t)
    near(a.viewmodel.inspectorLens.PostProcessBlendWeight,t*t)
    local tint=a.viewmodel.displayMaterial.tint
    near(tint.R,.4+.6*t);near(tint.G,tint.R);near(tint.B,tint.R)
end
checkLight(0)
assert(lens.bOverride_VignetteIntensity and lens.VignetteIntensity==0)
assert(lens.bOverride_DepthOfFieldFocalDistance and lens.DepthOfFieldFocalDistance==0)
local function blurFraction()
    local focal=.5*lens.DepthOfFieldSensorWidth/math.tan(math.rad(18))
    return focal*focal/(lens.DepthOfFieldFstop*(10*lens.DepthOfFieldFocalDistance-focal)*.72)
end
vm.tick(a,1.07,false);near(blurFraction(),.15625)
vm.tick(a,1.14,false);near(blurFraction(),.5);checkLight(.5)
vm.closeStudio(a,1.14);a.studio=nil
vm.tick(a,1.21,false);near(blurFraction(),.5*(1-.15625));checkLight(.5*(1-.15625))
a.studio=ui
assert(vm.attachStudio(a,ui,rect,1.21))
checkLight(.5*(1-.15625))
vm.tick(a,1.21,false);near(blurFraction(),.5*(1-.15625))
vm.tick(a,1.52,false)
near(blurFraction(),1);near(lens.DepthOfFieldFocalDistance,29.21)
checkLight(1)
assert(not a.viewmodel.actor.hidden)
x,y=ui.mapPointer(640,360);near(x,512);near(y,288)
assert(ui.mapPointer(0,0)==nil)
local inspector=a.viewmodel.inspector
ui.releaseSurface()
assert(rawget(a.viewmodel.displayMaterial,'texture')==nil)
local nextUI={widget=node('Output'),worldSurface=true,renderer={target=node('next target'),tick=function() end}};a.studio=nextUI
assert(vm.attachStudio(a,nextUI,rect,2))
assert(a.viewmodel.inspector==inspector and not a.viewmodel.inspectMove,'page change restarted inspection')
ui.releaseSurface();assert(a.viewmodel.displayMaterial.texture==nextUI.renderer.target,'old page detached the new screen')
a.raised=true;a.camera=node('photo camera');a.lens=node('photo lens')
vm.play(a,'raise',2);vm.tick(a,2.52,false)
assert(not vm.ready(a),'shutter accepted during Studio inspection')
vm.closeStudio(a,3);a.studio=nil
assert(a.pc.target==a.camera and ue.valid(inspector),'photo view not restored, or outgoing camera destroyed during blend')
assert(a.viewmodel.actor.owner==a.camera,'finder ownership was not restored')
vm.tick(a,3.14,false);near(blurFraction(),.5)
checkLight(.5);near(a.lens.PostProcessBlendWeight,.5)
vm.tick(a,3.33,false);assert(vm.ready(a) and a.viewmodel.actor.hidden)
checkLight(0);near(a.lens.PostProcessBlendWeight,1)
print('PASS: settings light, lens blend and LCD tint stay continuous through reversals.')
assert(lens.DepthOfFieldFocalDistance==0,'settings focus survived the return to the finder')
print('PASS: Camera Settings lens blur eases in and out and releases focus at the finder.')
failDetach=true
local replacement=node('replacement pawn');a.pc.pawn=replacement
local bodyActor=a.viewmodel.actor
local ok=pcall(vm.release,a)
assert(not ok and not inspector.valid and not bodyActor.valid and a.viewmodel==nil,'partial teardown leaked an actor')
assert(a.pc.target==replacement,'teardown restored an obsolete pawn')
failDetach=false
print('PASS: Studio widget binding, DPI-correct pointer, page reuse, stale-page isolation, capture guard, view restoration and failed-detach teardown.')

-- Construct the real Studio pages for a rear surface. The output page must use
-- the real game viewport for capture dimensions, not the 1600x900 LCD texture.
local oldConstruct,oldText,oldUtf8=StaticConstructObject,FText,utf8
StaticConstructObject=function(class) return node(class.kind) end
FText=function(s) return s end
if not utf8 then
    utf8={}
    function utf8.codes(s)
        local i=1
        return function()
            if i>#s then return end
            local start=i;local c=s:byte(i);local size=c<128 and 1 or c<224 and 2 or c<240 and 3 or 4
            local value=size==1 and c or c%2^(7-size)
            for j=1,size-1 do value=value*64+s:byte(i+j)%64 end
            i=i+size;return start,value
        end
    end
    function utf8.char(c)
        if c<128 then return string.char(c) end
        if c<2048 then return string.char(192+math.floor(c/64),128+c%64) end
        if c<65536 then return string.char(224+math.floor(c/4096),128+math.floor(c/64)%64,128+c%64) end
        return string.char(240+math.floor(c/262144),128+math.floor(c/4096)%64,128+math.floor(c/64)%64,128+c%64)
    end
end
local exposure=dofile(scripts..'exposure.lua')
local binds=dofile(scripts..'bindings.lua')(ue,function() end,exposure)
local config=dofile(scripts..'capture_settings.lua')()
local buildStudio=dofile(scripts..'studio_ui.lua')
local cards={'photos','lens','film','frame','exposure','subjects','about'}
local adds=viewportAdds
-- Every Keybinds group must use the same control coordinates, including
-- the short Wheel list. Test the actual hit boxes, not just the text.
for i=1,#binds.groups do
    local keys=buildStudio(ue,node('controller'),rect,'assets/',binds,cards,i,false,
        false,exposure,false,config,{width=1024,height=576,dpi=1})
    keys.keyStatus(nil,nil,nil,false)
    for j=1,#binds.groups do
        local tab=keys.pointer(32+(j-1)*193+90,100,true)
        assert(tab and tab.action=='bindPage' and tab.step==j)
    end
    assert(keys.pointer(80,512,true).action=='bindBack')
    assert(keys.pointer(880,512,true).action=='bindReset')
    for row=1,#binds.groups[i]-1 do
        local hit=keys.pointer(120,151+(row-1)*34,true)
        assert(hit and hit.action=='bindKey' and hit.step==binds.groups[i][row+1][1])
    end
    keys.keyStatus(binds.groups[i][#binds.groups[i]][1],nil,nil,false)
    assert(not keys.pointer(120,455,true),'A binding overlaps the status line')
    keys.keyStatus(nil,'Confirm to restore all Photo Mode keybinds.',true,false)
    assert(keys.pointer(880,512,true).action=='bindReset')
    keys.close()
end
print('PASS: all five Keybinds groups share fixed tabs, rows and footer controls.')
for _,page in ipairs({'main','output','exposure','keys'}) do
    local pageUI=buildStudio(ue,node('controller'),rect,'assets/',binds,cards,page=='keys' and 1 or nil,false,
        page=='exposure',exposure,page=='output',config,{width=1024,height=576,dpi=1})
    assert(pageUI.worldSurface and pageUI.widget and viewportAdds==adds)
    pageUI.focus('finder');pageUI.tab(false);assert(pageUI.focused())
    local focused=pageUI.focused()
    pageUI.visible(false);pageUI.visible(true);assert(pageUI.focused()==focused)
    if pageUI.tick then pageUI.tick(3) end
    if page=='keys' or page=='exposure' then
        for _,controller in ipairs({false,true}) do
            if page=='keys' then pageUI.keyStatus(nil,nil,nil,controller)
            else pageUI.update(nil,nil,nil,nil,nil,exposure,controller) end
            pageUI.renderer.tick(3)
        end
    end
    if page=='output' then
        pageUI.update(nil,nil,nil,nil,nil,nil,false)
        local function readable(n)
            if n.text and n.text:find('pixels',1,true) then return n.font.Size>=30 end
            for _,child in ipairs(n.children or {}) do if readable(child) then return true end end
            return false
        end
        assert(readable(pageUI.widget.WidgetTree.RootWidget),'Output dimensions use the tiny legacy viewport layout on the LCD')
    end
    if page=='main' then
        local content={photos={'PNG','Photo folder'},lens={'50 mm','Focal length','lens50',true},
            film={'Neutral','Game color'},frame={'3:2','Landscape'},subjects={'Standing','Robert'},
            about={'1.1.3','Photo Camera'}}
        for selected=1,#cards do
            pageUI.update(selected,content,false,false,'Optical',exposure,false)
            for i=1,#cards do
                pageUI.focus('card',nil,i)
                local tab=pageUI.focused()
                assert(tab.selected==(i==selected),'focused tab changed the selected category')
                assert(tab.selectedMark.visible==(i==selected and 3 or 2),'selected tab has no persistent cue')
            end
            for step=1,18 do
                pageUI.tab(false)
                local target=pageUI.focused()
                assert(not target.displayCard or target.displayCard==selected,'focus entered a hidden LCD page')
            end
        end
        local function visibleText(node)
            if node.visible==2 or node.visible==1 then return '' end
            local text=node.text or ''
            for _,child in ipairs(node.children or {}) do text=text..' '..visibleText(child) end
            return text
        end
        local root=pageUI.widget.WidgetTree.RootWidget
        local credits=dofile(scripts..'about.lua')
        for i,rows in ipairs(credits.pages) do
            local text=visibleText(root)
            assert(not text:find('32 action sounds',1,true))
            assert(text:find('1.1.3',1,true) and not text:find('Motor F3',1,true))
            assert(text:find(rows[1],1,true))
            assert(#rows<=6 and text:find(i..' / '..#credits.pages,1,true))
            for line=2,#rows do
                for _,field in ipairs(rows[line]) do assert(text:find(field,1,true),field) end
            end
            pageUI.renderer.tick(3+i)
            pageUI.pageCredits(1)
        end
        pageUI.pageCredits(-1)
        assert(visibleText(root):find('CC0 1.0',1,true))
        local nextPage=pageUI.pointer(300,420,true)
        assert(nextPage and nextPage.action=='credits' and nextPage.step==1)
        pageUI.update(6,content,false,false,'Optical',exposure,false)
        assert(not visibleText(root):find('1.1.3',1,true))
        print('PASS: About version, credit pages, navigation, pointer and restored artwork.')
        local sprite
        local function findSprite(n)
            if n.kind=='Image' and n.size and n.size.X==1920 then sprite=n end
            for _,c in ipairs(n.children or {}) do findSprite(c) end
        end
        findSprite(pageUI.widget.WidgetTree.RootWidget)
        assert(sprite and sprite.texture and sprite.size.Y>1200,'animated Studio artwork missing from the LCD')
        pageUI.tick(3.21)
        assert(sprite.offset.X~=0,'Studio sprite did not advance')
        pageUI.tick(7.81);assert(sprite.offset.X==0 and sprite.offset.Y==0,'Studio animation did not loop all 48 frames')
        local collected=sprite.texture;collected.valid=false
        pageUI.tick(7.91)
        assert(sprite.texture~=collected and sprite.texture.valid,'collected Studio artwork was not reimported')
        local previousTexture=sprite.texture
        pageUI.update(1,content,false,false,'Optical',exposure,false)
        assert(sprite.texture~=previousTexture and sprite.offset.X==0 and sprite.offset.Y==0,'card change did not replace/reset its artwork')
        pageUI.update(4,content,false,false,'Optical',exposure,false)
        pageUI.focus('portrait')
        assert(pageUI.focused() and pageUI.focused().action=='portrait')
        pageUI.update(4,content,false,true,'Optical',exposure,false)
        assert(pageUI.focused() and pageUI.focused().card==4,'disabled square rotation lost focus')
        assert(pageUI.pointer(600,230,true)==nil,'square rotation accepts pointer activation')
    end
    pageUI.renderer.tick(3);assert(pageUI.renderer.lastFrame.texts>0 and pageUI.renderer.lastFrame.glyphs>0,'LCD page contains no text glyphs')
    pageUI.observedLabels={}
    local function labels(n)
        if n.text then pageUI.observedLabels[#pageUI.observedLabels+1]=n.text end
        for _,c in ipairs(n.children or {}) do labels(c) end
    end
    if page=='main' or page=='output' then
        pageUI.notice('SAVE COMPLETE')
        labels(pageUI.widget.WidgetTree.RootWidget)
        assert(table.concat(pageUI.observedLabels,' '):find('SAVE COMPLETE',1,true))
        pageUI.observedLabels={}
        pageUI.notice('')
    end
    labels(pageUI.widget.WidgetTree.RootWidget)
    if page~='main' then
        local back=pageUI.pointer(80,512,true)
        assert(back and back.action==({keys='bindBack',exposure='exposureBack',output='outputBack'})[page])
        local text=table.concat(pageUI.observedLabels,' ')
        assert(text:find('BACK TO SETTINGS',1,true))
        for _,tip in ipairs({'Navigate / adjust','Next control','Enter Select','Tab Focus','D-PAD   Navigate'}) do
            assert(not text:find(tip,1,true),'Legacy footer on '..page)
        end
    end
    if page=='main' or page=='output' then
        local all=table.concat(pageUI.observedLabels,' ')
        assert(not all:find('VH / 35',1,true) and not all:find('Tab  Focus',1,true)
            and not all:find('SAVE COMPLETE',1,true),'Settings text failed to clear')
    end
    for _,text in ipairs(pageUI.observedLabels) do calls[#calls+1]={fn='ObservedLCDLabel',args={text}} end
    pageUI.close();assert(pageUI.mapPointer==nil and pageUI.releaseSurface==nil)
end
local expectedW,expectedH=config.dimensions(rect)
local dimensions=string.format('%d x %d pixels',expectedW,expectedH)
local found=false
for _,call in ipairs(calls) do if call.fn=='ObservedLCDLabel' and call.args[1]:find(dimensions,1,true) then found=true end end
assert(found,'LCD size replaced game-resolution capture dimensions')
local buildFinder=dofile(scripts..'finder.lua')
local carry=buildFinder(ue,node('controller'),rect,false,'assets/',binds,1,false,false,{width=1024,height=576,dpi=1})
carry.lens:SetText(FText('50 mm'));carry.summary:SetText(FText('LANDSCAPE 3:2 / Neutral'))
carry.renderer.tick(4)
assert(viewportAdds==adds and carry.worldSurface and carry.renderer.lastFrame.texts>5,'5 menu was left in the viewport')
carry.setPlacement('Standing');carry.setSaveStatus('SAVING DNG');carry.renderer.tick(5)
local b=active()
assert(vm.attachMenu(b,carry,rect,0))
assert(not b.viewmodel.inspector and not b.viewmodel.inspecting,'carry menu opened inspection view')
assert(b.viewmodel.displayMaterial.texture==carry.renderer.target)
vm.play(b,'equip',0);vm.tick(b,.46,false)
vm.release(b);carry.close();assert(not carry.widget:IsValid())
for _,portrait in ipairs({false,true}) do
    local size=vm.screenLayout(active(),portrait)
    local ui=buildFinder(ue,node('controller'),rect,false,'assets/',binds,1,false,false,size)
    local function hasLabel(n,label)
        if n.text and n.text:find(label,1,true) then return true end
        for _,c in ipairs(n.children or {}) do if hasLabel(c,label) then return true end end
    end
    local root=ui.widget.WidgetTree.RootWidget
    assert(hasLabel(root,'RAISE VIEWFINDER') and hasLabel(root,'READY'))
    assert(not hasLabel(root,'VH / 35'),'Unexpected camera branding on carry screen')
    assert(ui.portraitLCD==portrait and (ui.renderer.height>ui.renderer.width)==portrait)
    ui.close()
end
local fallback=buildStudio(ue,node('controller'),rect,'assets/',binds,cards,nil,false,false,exposure,false,config)
assert(not fallback.worldSurface and viewportAdds==adds+1);fallback.close()
-- Advance the same registered-tick closures used by the live equip path.
-- Cancellation must work before the meter or shortcuts have been built.
for stages=0,2 do
    local frame={width=1920,height=1080,x=285,y=90,w=1350,h=900,
        unit=1,dpi=1.5,columns=3,rows=2,portrait=false}
    local prep,initial={},viewportAdds
    local hud=buildFinder(ue,node('controller'),frame,true,'assets/',binds,1,false,true,nil,prep)
    assert(prep.widget==hud.widget and prep.work and not hud.setExposure)
    for i=1,stages do prep.work=prep.work() end
    if stages==2 then
        assert(not prep.work and hud.setExposure and hud.setDial and hud.setFrameNumber)
        hud.setFrameNumber(5)
        hud.setFlash(true)
        hud.setFlash(false)
        hud.visible(true)
    else
        assert(prep.work and not hud.setDial)
    end
    assert(viewportAdds==initial+1,'staged HUD duplicated viewport widget')
    hud.close()
    assert(calls[#calls].fn=='RemoveFromParent' and calls[#calls].receiver==prep.widget)
end
print('PASS: finder stages, cancellation, single viewport owner and complete handoff.')
StaticConstructObject,FText,utf8=oldConstruct,oldText,oldUtf8
print('PASS: main, output, exposure and keybind Studio pages render without viewport overlays; focus retained; native photo dimensions and fallback preserved.')
