-- Small retained drawing tree for the camera LCD. Uses the same engine Canvas
-- render-target path as motion.lua, without a runtime Slate/WidgetComponent.
local glyphs
return function(native,pc,size)
    local directory=assert(debug.getinfo(1,'S').source:match('^@(.+[\\/])'))
    local atlas
    glyphs=glyphs or dofile(directory..'../Assets/Fonts/glyphs.lua')
    local pixels=math.max(2,math.min(4,size.pixelScale or 2))
    local r={alive=true,dirty=true,width=size.width,height=size.height,pixelScale=pixels,
        pixelWidth=size.width*pixels,pixelHeight=size.height*pixels}
    local rendering=native.object('/Script/Engine.Default__KismetRenderingLibrary')
    local white=native.load('/Engine/EngineResources/WhiteSquareTexture.WhiteSquareTexture')
    assert(native.valid(white),'LCD drawing texture unavailable')
    -- A settings page and the physical carry display are mutually exclusive.
    -- Borrow the matching panel only while its owner is alive. It is still
    -- the owner's responsibility to free it and redraw after a hand-off.
    local sprite,cell,partial
    local owner=size.panelOwner
    if owner and owner.alive and owner.pixelWidth==r.pixelWidth
            and owner.pixelHeight==r.pixelHeight and native.valid(owner.target) then
        r.target=owner.target
        r.borrowed=owner.target
        owner.invalidate()
    end
    function r.invalidate()
        partial=nil
        r.dirty=true
        r.drawnAt=nil
    end
    function r.ensureTarget()
        if not native.valid(r.target) then
            r.target=rendering:CreateRenderTarget2D(pc,r.pixelWidth,r.pixelHeight,2,{R=0,G=0,B=0,A=1},false,false)
            assert(native.valid(r.target),'Cannot create camera LCD render target')
            r.dirty=true
            r.drawnAt=nil
        end
        return r.target
    end
    r.ensureTarget()
    function r.glyphAtlas()
        local path=directory..'../Assets/Fonts/LCDGlyphs.png'
        local previous=atlas
        if native.texture then
            atlas=native.texture(pc,path,0)
        elseif not native.valid(atlas) then
            atlas=rendering:ImportFileAsTexture2D(pc,path)
        end
        assert(native.valid(atlas),'LCD glyph atlas unavailable')
        if native.texture and previous~=atlas then
            assert(atlas:Blueprint_GetSizeX()==glyphs.width and atlas:Blueprint_GetSizeY()==glyphs.height,
                'LCD glyph atlas dimensions do not match its layout')
        end
        return atlas
    end
    -- Portable UTF-8 iterator (UE4SS Lua and the offline Lua 5.1 verifier).
    local function codes(text)
        local i=1
        return function()
            if i>#text then return end
            local b=text:byte(i);local n=b<128 and 1 or b<224 and 2 or b<240 and 3 or 4
            local cp=b<128 and b or b%(2^(8-n-1))
            for j=1,n-1 do cp=cp*64+((text:byte(i+j) or 128)%64) end
            i=i+n;return cp
        end
    end
    function r.sprite(image,panel)
        sprite,cell=image,panel
    end
    local function change(n,key,value)
        if n[key]==value then return end
        partial=(not r.dirty or partial) and n==sprite and key=='offset'
        n[key]=value;r.dirty=true
    end
    local methods={}
    function methods:IsValid() return r.alive end
    function methods:SetText(value) change(self,'text',type(value)=='string' and value or value:ToString()) end
    function methods:SetFont(value) change(self,'font',value) end
    function methods:SetBrushColor(value) change(self,'color',value) end
    function methods:SetColorAndOpacity(value) change(self,'color',value.SpecifiedColor or value) end
    function methods:SetBrushFromTexture(value) change(self,'texture',value) end
    function methods:SetAutoWrapText(value) change(self,'wrap',value) end
    function methods:SetPosition(value) change(self.child,'position',value) end
    function methods:SetSize(value) change(self.child,'size',value) end
    local function node(kind)
        return setmetatable({_lcd=true,kind=kind,children={},visible=3,opacity=1}, {__index=methods})
    end
    function r.construct(class) return node(class._lcdClass) end
    local proxy={load=native.load,texture=native.texture}
    function proxy.valid(o) return type(o)=='table' and o._lcd and r.alive or native.valid(o) end
    function proxy.object(path)
        if path=='/Script/UMG.Default__WidgetBlueprintLibrary' then
            return {Create=function()
                local w=node('UserWidget');w.WidgetTree={};r.widget=w
                return w
            end}
        end
        local kind=path:match('^/Script/UMG%.(%w+)$')
        if kind then return {_lcdClass=kind} end
        return native.object(path)
    end
    function proxy.call(path,context,...)
        if type(context)~='table' or not context._lcd then return native.call(path,context,...) end
        local args={...};local fn=path:match(':([^:]+)$')
        if fn=='AddChildToCanvas' then
            local child=args[1];context.children[#context.children+1]=child
            local slot=node('Slot');slot.child=child;return slot
        elseif fn=='SetPosition' then context:SetPosition(args[1])
        elseif fn=='SetSize' then context:SetSize(args[1])
        elseif fn=='SetRenderOpacity' then change(context,'opacity',args[1])
        elseif fn=='SetRenderTranslation' then change(context,'offset',args[1])
        elseif fn=='SetVisibility' then change(context,'visible',args[1])
        elseif fn=='SetClipping' then change(context,'clip',args[1])
        elseif fn=='SetJustification' then change(context,'justify',args[1])
        elseif fn=='SetRenderTransformAngle' or fn=='SetRenderScale' then partial=false;r.dirty=true
        elseif fn=='RemoveFromParent' then r.widget=nil;partial=false;r.dirty=true
        else error('Unsupported LCD drawing operation: '..path) end
    end
    r.ue=proxy
    local function intersection(a,b)
        local x,y=math.max(a.x,b.x),math.max(a.y,b.y)
        return {x=x,y=y,w=math.max(0,math.min(a.x+a.w,b.x+b.w)-x),h=math.max(0,math.min(a.y+a.h,b.y+b.h)-y)}
    end
    local function colored(c,alpha)
        c=c or {R=1,G=1,B=1,A=1}
        return {R=c.R,G=c.G,B=c.B,A=(c.A or 1)*alpha}
    end
    local function draw(canvas,n,px,py,opacity,clip,stats)
        if n.visible==1 or n.visible==2 then return end
        opacity=opacity*(n.opacity or 1)
        if opacity<=0 then return end
        local pos,offset,extent=n.position or {},n.offset or {},n.size or {X=r.width,Y=r.height}
        local box={x=px+(pos.X or 0)+(offset.X or 0),y=py+(pos.Y or 0)+(offset.Y or 0),w=extent.X,h=extent.Y}
        local visible=intersection(box,clip)
        if n.kind=='Border' or n.kind=='Image' then
            if visible.w>0 and visible.h>0 then
                -- Only solid fills use a white brush. An image without a
                -- texture must leave its background visible.
                local texture=n.kind=='Border' and white or n.texture
                if native.valid(texture) then
                    native.call('/Script/Engine.Canvas:K2_DrawTexture',canvas,texture,
                        {X=visible.x*pixels,Y=visible.y*pixels},{X=visible.w*pixels,Y=visible.h*pixels},
                        {X=(visible.x-box.x)/box.w,Y=(visible.y-box.y)/box.h},
                        {X=visible.w/box.w,Y=visible.h/box.h},colored(n.color,opacity),2,0,{X=0,Y=0})
                    stats.quads=stats.quads+1
                end
            end
        elseif n.kind=='TextBlock' and n.text and n.text~='' and visible.w>0 and visible.h>0 then
            local font=n.font or {}
            do
                local scale=(font.Size or 16)/glyphs.em
                local function measure(value)
                    local width=0
                    for cp in codes(value) do width=width+(glyphs.glyphs[cp] or glyphs.glyphs[63])[7]*scale end
                    return {X=width,Y=(font.Size or 16)*1.18}
                end
                local lines={}
                for line in (n.text..'\n'):gmatch('(.-)\n') do
                    if n.wrap then
                        local current=''
                        for word in line:gmatch('%S+') do
                            local candidate=current=='' and word or current..' '..word
                            if current~='' and measure(candidate).X>box.w then lines[#lines+1]=current;current=word
                            else current=candidate end
                        end
                        lines[#lines+1]=current
                    else lines[#lines+1]=line end
                end
                for i,line in ipairs(lines) do
                    local y=box.y+(i-1)*(font.Size or 16)*1.18
                    if y+(font.Size or 16)<=clip.y+clip.h then
                        local x=box.x
                        if n.justify==1 then x=x+(box.w-measure(line).X)/2
                        elseif n.justify==2 then x=x+box.w-measure(line).X end
                        for cp in codes(line) do
                            local g=glyphs.glyphs[cp] or glyphs.glyphs[63]
                            local rect={x=x+g[5]*scale,y=y+(glyphs.ascent+g[6])*scale,w=g[3]*scale,h=g[4]*scale}
                            local v=intersection(rect,intersection(box,clip))
                            if cp~=32 and v.w>0 and v.h>0 then
                                native.call('/Script/Engine.Canvas:K2_DrawTexture',canvas,atlas,
                                    {X=v.x*pixels,Y=v.y*pixels},{X=v.w*pixels,Y=v.h*pixels},
                                    {X=(g[1]+(v.x-rect.x)/scale)/glyphs.width,Y=(g[2]+(v.y-rect.y)/scale)/glyphs.height},
                                    {X=v.w/scale/glyphs.width,Y=v.h/scale/glyphs.height},colored(n.color,opacity),2,0,{X=0,Y=0})
                                stats.glyphs=stats.glyphs+1
                            end
                            x=x+g[7]*scale
                        end
                        stats.texts=stats.texts+1
                    end
                end
            end
        end
        local childClip=n.clip==1 and visible or clip
        for _,child in ipairs(n.children) do draw(canvas,child,box.x,box.y,opacity,childClip,stats) end
    end
    local context={}
    function r.tick(now)
        if not r.alive or not r.dirty or (r.drawnAt and now-r.drawnAt<1/30) then return end
        local updateCell=partial and r.drawnAt and r.lastFrame
        if not updateCell then
            r.glyphAtlas()
            rendering:ClearRenderTarget2D(pc,r.target,{R=.006,G=.009,B=.007,A=1})
        end
        rendering:BeginDrawCanvasToRenderTarget(pc,r.target,context,context,context)
        local stats={texts=0,quads=0,glyphs=0}
        local ok,err=pcall(function()
            assert(native.valid(context.Canvas),'Cannot open LCD drawing canvas')
            local root=r.widget and r.widget.WidgetTree.RootWidget
            if root and r.widget.visible~=1 and r.widget.visible~=2 then
                draw(context.Canvas,updateCell and cell or root,0,0,1,{x=0,y=0,w=r.width,h=r.height},stats)
            end
        end)
        rendering:EndDrawCanvasToRenderTarget(pc,context)
        for key in pairs(context) do context[key]=nil end
        if not ok then error(err) end
        if not updateCell then r.lastFrame=stats end
        partial=false;r.dirty=false;r.drawnAt=now
    end
    function r.release()
        if not r.alive then return end
        r.alive=false;r.widget=nil
        if r.target~=r.borrowed and native.valid(r.target) then rendering:ReleaseRenderTarget2D(r.target) end
        r.borrowed=nil
        r.target=nil
    end
    return r
end
