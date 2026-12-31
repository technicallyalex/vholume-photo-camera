local directory = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local buildControls = dofile(directory .. "controls.lua")
local buildCanvas=dofile(directory..'lcd_canvas.lua')
local about=dofile(directory..'about.lua')

return function(ue, pc, rect, assets, binds, cards, keyPage, raised, exposurePage, exposure, outputPage, captureConfig, surface, playback)
    local ui = {}
    local construct=StaticConstructObject
    if surface then
        ui.renderer=buildCanvas(ue,pc,surface)
        ue,construct=ui.renderer.ue,ui.renderer.construct
    end
    local size=surface or rect
    local w, h, dpi = size.width, size.height, size.dpi
    local wide = w >= h
    local columns = wide and #cards or 3
    local rows = math.ceil(#cards / columns)
    local unit = math.min(w / (wide and 1180 or 620), h / (wide and 460 or 700))
    local tileW, tileH, gap = 178*unit, 262*unit, 9*unit
    local panelW = columns*tileW + (columns-1)*gap + 26*unit
    local panelH = rows*tileH + (rows-1)*gap + 136*unit
    local x, y = (w-panelW)/2, (h-panelH)/2

    local cls = ue.load("/Game/UI/Widget_ConaptUnlockText.Widget_ConaptUnlockText_C")
    local lib = ue.object("/Script/UMG.Default__WidgetBlueprintLibrary")
    local widget = lib:Create(pc,cls,pc)
    assert(ue.valid(widget),"Cannot open the Camera Settings")
    ui.widget,ui.worldSurface=widget,surface~=nil
    local tree = widget.WidgetTree
    local root = construct(ue.object("/Script/UMG.CanvasPanel"),tree)
    tree.RootWidget = root
    local font = ue.load("/Engine/EngineFonts/Roboto.Roboto")
    local widgetPath = "/Script/UMG.Widget:"
    local function color(r,g,b,a) return {R=r,G=g,B=b,A=a or 1} end
    local ink = color(.89,.88,.79)
    local quiet = color(.56,.62,.55)
    local gold = color(.94,.69,.38)
    local buttonColor, hoverColor = color(.092,.119,.097), color(.20,.22,.14)
    local primaryColor, primaryHoverColor = color(.21,.15,.066), color(.30,.23,.11)
    local selectedColor, disabledColor = color(.052,.079,.061), color(.012,.020,.016)
    local rule = color(.16,.21,.17)
    if surface then
        -- The LCD material lifts midtones in-game. Keep control fills dark
        -- enough for the cream labels and reserve gold for action or state.
        buttonColor, hoverColor = color(.025,.043,.033), color(.047,.073,.055)
        primaryColor, primaryHoverColor = color(.078,.055,.023), color(.105,.076,.033)
        rule = color(.076,.108,.082)
    end

    local activeParent,displayCard
    local function add(kind,px,py,sx,sy,parent)
        local child = construct(ue.object("/Script/UMG."..kind),tree)
        local slot = ue.call("/Script/UMG.CanvasPanel:AddChildToCanvas",parent or activeParent or root,child)
        ue.call("/Script/UMG.CanvasPanelSlot:SetPosition",slot,{X=px/dpi,Y=py/dpi})
        ue.call("/Script/UMG.CanvasPanelSlot:SetSize",slot,{X=sx/dpi,Y=sy/dpi})
        return child,slot
    end
    local function block(px,py,sx,sy,c,parent)
        local b = add("Border",px,py,sx,sy,parent)
        b:SetBrushColor(c)
        return b
    end
    local function label(px,py,sx,sy,size,value,c,center,parent)
        local t = add("TextBlock",px,py,sx,sy,parent)
        t:SetFont({FontObject=font,TypefaceFontName=FName("Regular"),Size=size*unit/dpi})
        t:SetText(FText(value))
        t:SetColorAndOpacity({SpecifiedColor=c,ColorUseRule=0})
        if size<=10 and sy>=28*unit then t:SetAutoWrapText(true) end
        if center then ue.call("/Script/UMG.TextLayoutWidget:SetJustification",t,1) end
        return t
    end
    local textures = {}
    local function texture(name)
        if not ue.valid(textures[name]) then
            local rendering = ue.object("/Script/Engine.Default__KismetRenderingLibrary")
            local path=assets..name..".png"
            textures[name] = name=='Studio/folder' and ue.texture and ue.texture(pc,path,5)
                or rendering:ImportFileAsTexture2D(pc,path)
            assert(ue.valid(textures[name]),"Missing Camera Settings art "..name)
        end
        return textures[name]
    end
    local function picture(name,px,py,sx,sy,opacity,parent)
        local image = add("Image",px,py,sx,sy,parent)
        image:SetBrushFromTexture(texture(name),false)
        if opacity ~= 1 then ue.call(widgetPath.."SetRenderOpacity",image,opacity) end
        return image
    end
    local function glyph(name,px,py,size)
        return picture("Studio/ui-"..name,px,py,size,size,1)
    end
    local function panelHeader(left,top,width,height,title,icon)
        if surface then
            label(32,20,w-64,44,32,title,ink)
            block(32,69,w-64,2,gold)
            block(32,481,w-64,2,quiet)
            return 32,w-64
        end
        block(left,top,width,height,color(.025,.038,.032,.98))
        block(left,top,width,2*unit,gold)
        local innerX,innerW=left+13*unit,width-26*unit
        glyph(icon,innerX,top+13*unit,21*unit)
        label(innerX+30*unit,top+9*unit,innerW-30*unit,26*unit,18,title,ink)
        return innerX,innerW
    end
    buildControls(ue,ui,{
        add=add,block=block,picture=picture,
        text=function(px,py,sx,sy,size,c,value,parent)
            return label(px,py,sx,sy,size,value,c,false,parent)
        end,
    },unit)

    local targets, buttons = {}, {}
    local function hitBox(px,py,sx,sy,action,card,step,background)
        local target = {
            x=px/dpi,y=py/dpi,w=sx/dpi,h=sy/dpi,
            action=action,card=card,step=step,background=background,displayCard=displayCard,
        }
        targets[#targets+1] = target
        if background then
            if surface then
                target.focusMark=add('CanvasPanel',px,py,sx,sy)
                local weight=2
                block(0,0,sx,weight,ink,target.focusMark)
                block(0,sy-weight,sx,weight,ink,target.focusMark)
                block(0,weight,weight,sy-2*weight,ink,target.focusMark)
                block(sx-weight,weight,weight,sy-2*weight,ink,target.focusMark)
            else
                target.focusMark = block(px+unit,py+3*unit,2*unit,sy-6*unit,gold)
            end
            ue.call(widgetPath.."SetVisibility",target.focusMark,2)
            buttons[#buttons+1] = target
            target.index = #buttons
        end
        return target
    end
    local function button(px,py,sx,sy,title,action,card,step,size)
        local primary = action == "finder"
        local background = block(px,py,sx,sy,primary and primaryColor or buttonColor)
        block(px,py,sx,unit,primary and gold or rule)
        local textSize=size or 10
        local offset=surface and math.max(0,(sy-textSize*unit*1.12)/2) or (size and 1 or 4)*unit
        local text = label(px,py+offset,sx,sy-offset,
            textSize,title,surface and primary and gold or ink,true)
        local target = hitBox(px,py,sx,sy,action,card,step,background)
        target.primary = primary
        return text,nil,target
    end
    local function stepper(px,py,sx,titleSize,action,card)
        local arrowW, height = 30*unit, 22*unit
        button(px,py,arrowW,height,"PREV",action,card,-1,9)
        button(px+sx-arrowW,py,arrowW,height,"NEXT",action,card,1,9)
        return label(px+arrowW,py+3*unit,sx-2*arrowW,height,titleSize,"",ink,true)
    end

    local hovered, focused, lastX, lastY, updateContext
    local function paint(target)
        if not target or not target.background then return end
        local idleColor = target.primary and primaryColor or buttonColor
        local activeColor = target.primary and primaryHoverColor or hoverColor
        if target.selected then idleColor=selectedColor end
        target.background:SetBrushColor(target.enabled==false and disabledColor or target == hovered and activeColor or idleColor)
        ue.call(widgetPath.."SetVisibility",target.focusMark,target.enabled~=false and target == focused and 3 or 2)
    end
    local function focus(target)
        local previous = focused
        focused = target
        paint(previous)
        paint(focused)
        if updateContext then updateContext() end
    end
    function ui.focus(action, step, card)
        for _, target in ipairs(buttons) do
            if target.enabled~=false and target.action == action and target.step == step and (not card or target.card == card) then
                focus(target)
                return
            end
        end
        focus(nil)
    end
    function ui.tab(backward)
        local available,index={},nil
        for _,target in ipairs(buttons) do
            if target.enabled~=false then
                available[#available+1]=target
                if target==focused then index=#available end
            end
        end
        if #available==0 then return end
        index=index or (backward and 1 or 0)
        focus(available[(index-1+(backward and -1 or 1))%#available+1])
    end
    function ui.focused() return focused end

    function ui.pointer(px,py,clicked)
        local target
        if px and py then
            for i = #targets, 1, -1 do
                local item = targets[i]
                if item.enabled~=false and px>=item.x and px<item.x+item.w and py>=item.y and py<item.y+item.h then
                    target = item
                    break
                end
            end
        end
        if clicked or (lastX and px and (lastX ~= px or lastY ~= py)) then focus(nil) end
        lastX, lastY = px, py
        if target ~= hovered then
            local previous = hovered
            hovered = target
            paint(previous)
            paint(hovered)
            if updateContext then updateContext() end
        end
        if clicked then return target end
    end
    function ui.visible(visible)
        if not visible then
            local previous = hovered
            hovered, lastX, lastY = nil, nil, nil
            paint(previous)
        end
        ue.call(widgetPath.."SetVisibility",widget,visible and 3 or 2)
    end
    function ui.close()
        if ui.releaseSurface then ui.releaseSurface() end
        ui.releaseSurface,ui.mapPointer=nil,nil
        if ui.renderer then ui.renderer.release() else ue.call(widgetPath.."RemoveFromParent",widget) end
    end
    local function attach()
        ui.visible(true)
        if surface then return ui end
        ue.call("/Script/UMG.UserWidget:AddToViewport",widget,90)
        ue.call("/Script/UMG.UserWidget:SetDesiredSizeInViewport",widget,{X=w/dpi,Y=h/dpi})
        ue.call("/Script/UMG.UserWidget:SetPositionInViewport",widget,{X=0,Y=0},false)
        return ui
    end

    local background=color(.006,.011,.009,surface and 1 or .67)
    block(0,0,w,h,background)
    local queueStatus=label(surface and 32 or w/2-200*unit,surface and h-26 or h-17*unit,
        surface and w-64 or 400*unit,surface and 26 or 16*unit,surface and 18 or 9,"",gold)
    ue.call("/Script/UMG.TextLayoutWidget:SetJustification",queueStatus,1)
    local previousStatus
    function ui.setSaveStatus(value)
        if previousStatus==value then return end
        queueStatus:SetText(FText(value))
        previousStatus=value
    end
    if playback then
        local header=label(32,14,w-64,38,26,"PLAYBACK",ink)
        local status=label(32,185,w-64,100,25,"",quiet,true)
        local image,slot=add("Image",0,0,1,1)
        image:SetColorAndOpacity(color(1.8,1.8,1.8))
        button(32,h-72,204,46,"NEWER","browse",nil,-1,23)
        button(248,h-72,204,46,"OLDER","browse",nil,1,23)
        button(w-294,h-72,262,46,"BACK TO SETTINGS","playbackBack",nil,nil,23)
        local lastIndex,lastStatus,lastPath
        local function display()
            local files,index=playback.files,playback.index
            local file=files and files[index]
            if lastIndex==index and lastStatus==playback.status and lastPath~=nil then return end
            local path=file and playback.preview()
            if lastIndex==index and lastStatus==playback.status and path==lastPath then return end
            lastIndex,lastStatus,lastPath=index,playback.status,path
            ue.call(widgetPath.."SetVisibility",image,2)
            status:SetText(FText(playback.status or ""))
            if not file then return end
            local title=file:gsub("%.%w+$",""):gsub("^VHOLUME_","")
            local cutoff=utf8.offset(title,46)
            if cutoff then title=title:sub(1,cutoff-1).."…" end
            header:SetText(FText(index.." / "..#files.."    "..title))
            if not path then
                status:SetText(FText(path==false and "PREVIEW UNAVAILABLE" or "LOADING PHOTO"))
                return
            end
            local ok,texture,width,height=pcall(function()
                local photo=ue.texture(pc,path,6+(index-1)%3)
                return photo,photo:Blueprint_GetSizeX(),photo:Blueprint_GetSizeY()
            end)
            if not ok or not width or not height or width<=0 or height<=0 then
                status:SetText(FText("PREVIEW UNAVAILABLE"))
                return
            end
            local scale=math.min((w-64)/width,(h-140)/height)
            local sx,sy=width*scale,height*scale
            image:SetBrushFromTexture(texture,false)
            ue.call("/Script/UMG.CanvasPanelSlot:SetPosition",slot,{X=(w-sx)/2,Y=56+(h-140-sy)/2})
            ue.call("/Script/UMG.CanvasPanelSlot:SetSize",slot,{X=sx,Y=sy})
            ue.call(widgetPath.."SetVisibility",image,3)
        end
        ui.update,ui.tick=display,display
        function ui.notice(value) status:SetText(FText(value)) end
        return attach()
    end
    if keyPage then
        local group = binds.groups[keyPage]
        local maxRows=0
        for _,items in ipairs(binds.groups) do maxRows=math.max(maxRows,#items-1) end
        if surface then unit=1 end
        local keyW,keyH = math.min(panelW,550*unit), (185+maxRows*29)*unit
        if surface then keyH=h end
        local panelWidth=surface and w or keyW
        local left,top = (w-panelWidth)/2,(h-keyH)/2
        local innerX,innerW = panelHeader(left,top,panelWidth,keyH,"CAMERA SETTINGS / KEYBINDS","keybinds")
        local tabGap=(surface and 8 or 5)*unit
        local tabH=(surface and 42 or 23)*unit
        local tabY=top+(surface and 82 or 41)*unit
        local tabW = (innerW-(#binds.groups-1)*tabGap)/#binds.groups
        for i, group in ipairs(binds.groups) do
            local px = innerX+(i-1)*(tabW+tabGap)
            button(px,tabY,tabW,tabH,group[1]:upper(),"bindPage",nil,i,surface and 20 or nil)
            if i == keyPage then block(px+8*unit,tabY+tabH-3*unit,tabW-16*unit,3*unit,gold) end
        end
        -- Reserve a full line for rebind and reset messages, even on the
        -- longest tab. Every tab shares the same row and footer positions.
        local footerY = surface and 493 or top+keyH-68*unit
        local statusY = surface and footerY-47 or footerY-38*unit
        local rowStart = top+(surface and 136 or 72)*unit
        local rowPitch = surface and math.min(37,math.floor((statusY-rowStart)/maxRows)) or 29*unit
        local rowH = rowPitch-4*unit
        local captions = {}
        for i=2,#group do
            local id,title = group[i][1],group[i][2]
            local py = rowStart+(i-2)*rowPitch
            local valueW=(surface and 184 or 134)*unit
            local valueX=innerX+innerW-valueW-4*unit
            local background = block(innerX,py,innerW,rowH,buttonColor)
            label(innerX+8*unit,py+4*unit,innerW-valueW-20*unit,rowH-4*unit,surface and 20 or 11,title,ink)
            block(valueX,py+2*unit,valueW,rowH-4*unit,surface and selectedColor or color(.15,.18,.15))
            local caption = label(valueX,py+4*unit,valueW,rowH-4*unit,surface and 19 or 10,binds.label(id),ink,true)
            captions[id] = caption
            hitBox(innerX,py,innerW,rowH,"bindKey",nil,id,background)
        end
        local backW,resetW,footerH=surface and 440 or 134,surface and 488 or 132,surface and 43 or 24
        local back = button(innerX,footerY,backW*unit,footerH*unit,"BACK TO SETTINGS","bindBack",nil,nil,surface and 24 or nil)
        local reset = button(innerX+innerW-resetW*unit,footerY,resetW*unit,footerH*unit,"RESET DEFAULTS","bindReset",nil,nil,surface and 24 or nil)
        local status = label(innerX,statusY,innerW,30*unit,surface and 19 or 9,"",gold)
        function ui.keyStatus(capturing, message, resetting, controller)
            for id, caption in pairs(captions) do
                caption:SetText(FText(id == capturing and "PRESS INPUT" or binds.label(id)))
            end
            back:SetText(FText(capturing and "CANCEL REBIND" or "BACK TO SETTINGS"))
            reset:SetText(FText(resetting and "CONFIRM RESET" or "RESET DEFAULTS"))
            local prompt = ""
            if capturing == "fine" then
                prompt = "Press Left Shift or Right Shift."
            elseif capturing then
                prompt = "Press the new key, mouse button, or wheel direction."
            end
            status:SetText(FText(message or prompt))
        end
        return attach()
    end

    if outputPage then
        if surface then
            unit=1
            label(32,20,960,44,32,'PHOTO OUTPUT',ink)
            block(32,69,w-64,2,gold)
            label(32,88,960,30,21,'FILE FORMAT',gold)
            local formatWidth=624
            button(32,128,76,64,'PREV','captureStep','format',-1,20)
            button(32+formatWidth-76,128,76,64,'NEXT','captureStep','format',1,20)
            local format=label(120,138,formatWidth-176,50,34,'',ink,true)
            label(32,235,960,30,21,'GAME RESOLUTION',gold)
            local dimensions=label(32,276,960,52,36,'',ink)
            local info=label(32,340,960,70,23,'',quiet);info:SetAutoWrapText(true)
            local notice=label(32,431,960,36,20,'',gold)
            block(32,481,w-64,2,quiet)
            button(32,493,440,43,'BACK TO SETTINGS','outputBack',nil,nil,24)
            button(496,493,488,43,'OPEN VIEWFINDER','finder',nil,nil,24)
            function ui.notice(message)
                notice:SetText(FText(message or ''))
                notice:SetColorAndOpacity({SpecifiedColor=message~='' and gold or quiet,ColorUseRule=0})
            end
            function ui.update(_,_,_,_,_,_,controller)
                format:SetText(FText(captureConfig.formats[captureConfig.format]))
                local width,height=captureConfig.dimensions(rect)
                dimensions:SetText(FText(string.format('%d x %d pixels   /   %d:%d',width,height,rect.columns,rect.rows)))
                info:SetText(FText(captureConfig.help('format')))
            end
            function ui.moveOutputFocus(direction)
                local controls={{'captureStep',-1,'format'},{'outputBack'},{'finder'}}
                local index=1
                for i,item in ipairs(controls) do if focused and focused.action==item[1] then index=i end end
                local next=controls[(index-1+direction)%#controls+1]
                ui.focus(next[1],next[2],next[3])
            end
            function ui.tick() end
            return attach()
        end
        local pw,ph=math.min(740*unit,w-30*unit),360*unit
        local left,top=(w-pw)/2,(h-ph)/2
        local innerX,innerW=panelHeader(left,top,pw,ph,"CAMERA SETTINGS / OUTPUT","photos")
        label(innerX,top+47*unit,innerW,16*unit,9,"FILE AND IMAGE SIZE",gold)
        local values={}
        for i,row in ipairs({{"format","FILE FORMAT"}}) do
            local py=top+(72+(i-1)*44)*unit
            local captionW=innerW*.40
            label(innerX,py+5*unit,captionW,18*unit,9,row[2],quiet)
            values[row[1]]=stepper(innerX+captionW,py,innerW-captionW,11,"captureStep",row[1])
        end
        label(innerX,top+126*unit,innerW,16*unit,9,"GAME RESOLUTION",gold)
        local sizeText=label(innerX,top+151*unit,innerW,20*unit,12,"",ink)
        local info=label(innerX,top+186*unit,innerW,28*unit,9,"",quiet)
        label(innerX,top+232*unit,innerW,20*unit,9,"Photo framing fits the current game resolution.",quiet)
        updateContext=function()
            info:SetText(FText(captureConfig.help("format")))
        end
        local footerY=top+ph-68*unit
        local notice=label(innerX,footerY-22*unit,innerW,18*unit,9,"",gold)
        button(innerX,footerY,134*unit,24*unit,"BACK TO SETTINGS","outputBack",nil,nil,nil)
        button(innerX+innerW-134*unit,footerY,134*unit,24*unit,"OPEN VIEWFINDER","finder",nil,nil,nil)
        function ui.notice(message) notice:SetText(FText(message)) end
        function ui.update(_,_,_,_,_,_,controller)
            values.format:SetText(FText(captureConfig.formats[captureConfig.format]))
            local width,height=captureConfig.dimensions(rect)
            sizeText:SetText(FText(string.format("%d x %d pixels   /   %d:%d",width,height,rect.columns,rect.rows)))
            updateContext()
        end
        function ui.moveOutputFocus(direction)
            local controls={{"captureStep",-1,"format"},{"outputBack"},{"finder"}}
            local index=1
            for i,item in ipairs(controls) do if focused and focused.action==item[1] then index=i end end
            local next=controls[(index-1+direction)%#controls+1]
            ui.focus(next[1],next[2],next[3])
        end
        function ui.tick() end
        return attach()
    end

    if exposurePage then
        if surface then unit=1 end
        local pw, ph = (wide and 960 or 580)*unit, (wide and 340 or 490)*unit
        if surface then pw,ph=w,h end
        local left, top = (w-pw)/2, (h-ph)/2
        local innerX, innerW = panelHeader(left,top,pw,ph,"CAMERA SETTINGS / EXPOSURE","exposure")
        local modesY, isoY = top+(surface and 86 or 49)*unit, top+(surface and 86 or wide and 49 or 220)*unit
        local column = wide and (innerW-16*unit)/2 or innerW
        local isoX = wide and innerX+column+16*unit or innerX
        label(innerX,modesY,column,26*unit,surface and 21 or 10,"EXPOSURE MODE",gold)
        label(isoX,isoY,column,26*unit,surface and 21 or 10,"SENSITIVITY",gold)
        local rows, markers, values = {}, {}, {}
        local descriptions = {"Game controls brightness", "You set aperture and shutter",
            "You set aperture", "You set shutter speed"}
        local startY,rowStep,rowH=surface and 36 or 21,surface and 60 or 34,surface and 50 or 29
        for i, mode in ipairs(exposure.modes) do
            local py = modesY+(startY+(i-1)*rowStep)*unit
            local _,_,target = button(innerX,py,column,rowH*unit,"","exposureMode",nil,i)
            local modeSize = surface and (#mode[1]>1 and 16 or 21) or 11
            label(innerX+12*unit,py+(surface and 12 or 6)*unit,41*unit,(surface and 28 or 18)*unit,modeSize,mode[1],gold)
            label(innerX+57*unit,py+3*unit,column-62*unit,(surface and 27 or 14)*unit,surface and 21 or 10,mode[2],ink)
            label(innerX+57*unit,py+(surface and 27 or 15)*unit,column-67*unit,(surface and 22 or 12)*unit,surface and 16 or 8,descriptions[i],quiet)
            markers[i] = block(innerX+column-(surface and 19 or 6)*unit,py+(surface and 18 or 5)*unit,
                (surface and 8 or 2)*unit,(surface and 8 or 19)*unit,gold)
            rows[#rows+1] = target
        end
        local names = {{"auto","Auto ISO"}, {"minISO","Minimum ISO"},
            {"maxISO","Maximum ISO"}, {"minShutter","Minimum shutter in A"}}
        for i, row in ipairs(names) do
            local id, title = row[1], row[2]
            local py = isoY+(startY+(i-1)*rowStep)*unit
            local valueWidth,arrowWidth=surface and 180 or 120,surface and 45 or 23
            block(isoX,py,column,rowH*unit,buttonColor)
            hitBox(isoX,py,column,rowH*unit,"exposureHelp",nil,id)
            label(isoX+9*unit,py+(surface and 13 or 7)*unit,column-(valueWidth+14)*unit,
                (surface and 28 or 17)*unit,surface and 20 or 10,title,ink)
            if i == 1 then
                local caption,_,target = button(isoX+column-valueWidth*unit,py,valueWidth*unit,rowH*unit,"",id,nil,nil,surface and 22 or nil)
                values[id], rows[#rows+1] = caption, target
            else
                local sx = isoX+column-valueWidth*unit
                local _,_,target = button(sx,py,arrowWidth*unit,rowH*unit,"LESS",id,nil,-1,surface and 15 or 8)
                button(isoX+column-arrowWidth*unit,py,arrowWidth*unit,rowH*unit,"MORE",id,nil,1,surface and 15 or 8)
                values[id] = label(sx+arrowWidth*unit,py+(surface and 13 or 7)*unit,(valueWidth-2*arrowWidth)*unit,
                    (surface and 28 or 17)*unit,surface and 20 or 10,"",ink,true)
                rows[#rows+1] = target
            end
        end
        local infoY = isoY+(surface and 278 or 161)*unit
        local info = label(isoX,infoY,column,(surface and 54 or 28)*unit,surface and 18 or 9,"",quiet)
        if surface then info:SetAutoWrapText(true) end
        local currentConfig
        updateContext = function()
            if not currentConfig then return end
            local target = hovered or focused
            local action = target and target.action
            if action == "exposureHelp" then action = target.step end
            info:SetText(FText(exposure.help(currentConfig,action,target and target.step)))
        end
        local footerY = surface and 493 or top+ph-68*unit
        local footerWidth,footerHeight=surface and 440 or 134,surface and 43 or 24
        local finderWidth=surface and 488 or footerWidth
        local _,_,backTarget=button(innerX,footerY,footerWidth*unit,footerHeight*unit,"BACK TO SETTINGS","exposureBack",nil,nil,surface and 24 or nil)
        local _,_,finderTarget=button(innerX+innerW-finderWidth*unit,footerY,finderWidth*unit,footerHeight*unit,
            "OPEN VIEWFINDER","finder",nil,nil,surface and 24 or nil,"finder")
        rows[#rows+1]=backTarget
        rows[#rows+1]=finderTarget
        local notice = label(innerX,footerY-(surface and 36 or 22)*unit,surface and column or innerW,
            (surface and 30 or 18)*unit,surface and 17 or 9,"",gold)
        function ui.notice(value) notice:SetText(FText(value)) end
        function ui.update(_,_,_,_,_,config,controller)
            currentConfig = config
            for i, mark in ipairs(markers) do ue.call(widgetPath.."SetVisibility",mark,i==config.mode and 3 or 2) end
            values.auto:SetText(FText(config.auto and "ON" or "OFF"))
            values.minISO:SetText(FText(tostring(config.isos[config.minISO])))
            values.maxISO:SetText(FText(tostring(config.isos[config.maxISO])))
            values.minShutter:SetText(FText(config.speedText(config.speeds[config.minShutter])))
            updateContext()
        end
        function ui.moveExposureFocus(direction)
            local index
            for i,target in ipairs(rows) do
                if focused and target.action==focused.action
                        and (target.action~="exposureMode" or target.step==focused.step) then index=i; break end
            end
            focus(rows[index and ((index-1+direction)%#rows+1) or (direction>0 and 1 or #rows)])
        end
        function ui.tick() end
        return attach()
    end

    if surface then
        unit=1
        label(32,20,900,44,32,'CAMERA SETTINGS',ink)
        block(32,69,w-64,2,gold)
        local tabs={}
        local tabGap=8
        local tabWidth=(w-64-(#cards-1)*tabGap)/#cards
        for i,card in ipairs(cards) do
            local px=32+(i-1)*(tabWidth+tabGap)
            local _,_,target=button(px,82,tabWidth,42,card:upper(),'card',i,nil,20)
            target.selectedMark=block(px+8,118,tabWidth-16,3,gold)
            tabs[i]=target
        end
        -- Keep the original 48-frame artwork on the physical LCD. Clip the
        -- sprite sheet to one cell, as in the older viewport Studio.
        local artW,artH=240,240*96/112
        local artClip=add('CanvasPanel',84,141,artW,artH)
        ue.call(widgetPath..'SetClipping',artClip,1)
        -- Give the animation an opaque backing so advancing a frame never
        -- requires clearing the whole target or resubmitting every glyph.
        block(0,0,artW,artH,background,artClip)
        local artwork=add('Image',0,0,artW*8,artH*6,artClip)
        if ui.renderer and ui.renderer.sprite then ui.renderer.sprite(artwork,artClip) end
        local artName,artStart,artFrame,artNow,artTexture
        local title=label(36,354,345,50,38,'',ink)
        local detail=label(38,408,342,40,20,'',quiet);detail:SetAutoWrapText(true)
        local panels,values={},{ }
        local creditPage=1
        local creditHeading,creditCount,creditLines
        local showingAbout=false
        local labelVersion=label(480,396,504,44,23,"",quiet,true)
        local function drawCredits()
            local page=about.pages[creditPage]
            creditHeading:SetText(FText(page[1]))
            creditCount:SetText(FText(creditPage.." / "..#about.pages))
            for i,line in ipairs(creditLines) do
                local row=page[i+1]
                line.role:SetText(FText(row and row[1] or ""))
                line.credit:SetText(FText(row and row[2] or ""))
            end
        end
        function ui.pageCredits(step)
            creditPage=(creditPage-1+step)%#about.pages+1
            drawCredits()
        end
        local function action(y,text,action,card,step)
            return button(416,y,568,46,text,action,card,step,25)
        end
        local function cycle(card)
            button(416,148,276,46,'PREVIOUS','step',card,-1,25)
            button(708,148,276,46,'NEXT','step',card,1,25)
        end
        for i,card in ipairs(cards) do
            displayCard=i
            panels[i]=add('CanvasPanel',0,0,w,h)
            activeParent=panels[i]
            if card=='photos' then
                action(148,'PLAYBACK','playback',i)
                action(202,'OUTPUT FORMAT','outputOpen')
                label(416,258,568,23,18,'PHOTO FOLDER',quiet)
                action(285,'OPEN FOLDER','openPhotos')
                action(339,'CHOOSE FOLDER','choosePhotos')
                action(393,'RESTORE DEFAULT FOLDER','resetPhotos')
            elseif card=='lens' then
                cycle(i)
                values.dof=action(219,'','dofBoost',nil,1)
                values.aim=action(285,'','aimScaling')
            elseif card=='film' or card=='subjects' then
                cycle(i)
                if card=='subjects' then action(219,'PLACE SUBJECT','select',i) end
            elseif card=='frame' then
                cycle(i)
                local caption,_,target=action(207,'ROTATE CAMERA','portrait')
                values.rotate,values.rotateTarget=caption,target
                values.reticle=action(266,'','reticle',nil,1)
                values.grid=action(325,'','grid')
            elseif card=='exposure' then
                action(174,'EXPOSURE SETTINGS','exposureOpen')
                values.flash=action(240,'','flash',i)
            elseif card=='about' then
                creditHeading=label(36,147,790,39,28,'',gold)
                creditCount=label(850,147,134,39,23,'',quiet,true)
                creditLines={}
                for line=1,5 do
                    local y=190+(line-1)*38
                    creditLines[line]={
                        role=label(36,y,290,34,22,'',quiet),
                        credit=label(332,y,652,34,22,'',ink),
                    }
                end
                button(36,396,194,44,'PREVIOUS','credits',i,-1,21)
                button(242,396,194,44,'NEXT','credits',i,1,21)
                drawCredits()
            end
            activeParent=nil
        end
        displayCard=nil
        for i,panel in ipairs(panels) do ue.call(widgetPath..'SetVisibility',panel,i==1 and 3 or 2) end
        for _,target in ipairs(targets) do target.enabled=not target.displayCard or target.displayCard==1 end
        local notice=label(36,450,w-72,26,18,'',quiet)
        block(32,481,w-64,2,quiet)
        button(32,493,270,43,'OPEN VIEWFINDER','finder',nil,nil,23)
        button(320,493,270,43,'KEYBINDS','keybinds',nil,nil,23)
        button(608,493,376,43,'BACK TO CAMERA','close',nil,nil,23)
        function ui.update(selected,content,portrait,square,reticle,config,controller)
            for i,target in ipairs(tabs) do
                target.selected=i==selected
                ue.call(widgetPath..'SetVisibility',target.selectedMark,target.selected and 3 or 2)
                paint(target)
            end
            for i,panel in ipairs(panels) do ue.call(widgetPath..'SetVisibility',panel,i==selected and 3 or 2) end
            for _,target in ipairs(targets) do target.enabled=not target.displayCard or target.displayCard==selected end
            if square then values.rotateTarget.enabled=false end
            if focused and focused.enabled==false then focus(tabs[selected]) end
            paint(values.rotateTarget)
            values.rotate:SetColorAndOpacity({SpecifiedColor=square and quiet or ink,ColorUseRule=0})
            local card=cards[selected];local data=content[card]
            local showingCredits=card=='about'
            showingAbout=showingCredits
            ue.call(widgetPath..'SetVisibility',artClip,showingCredits and 2 or 3)
            ue.call(widgetPath..'SetVisibility',title,showingCredits and 2 or 3)
            ue.call(widgetPath..'SetVisibility',detail,showingCredits and 2 or 3)
            labelVersion:SetText(FText(showingCredits and data[1] or ''))
            if showingCredits then return end
            local defaults={photos='folder',lens='lens50',film='neutral',frame='frame2',subjects='subject1',exposure='exposure'}
            local nextArt=card=='exposure' and 'exposure' or data[3] or defaults[card]
            if nextArt~=artName then
                artTexture=texture('Studio/'..nextArt)
                artwork:SetBrushFromTexture(artTexture,false)
                artName=nextArt;artStart=artNow;artFrame=nil
                ue.call(widgetPath..'SetRenderTranslation',artwork,{X=0,Y=0})
            end
            title:SetText(FText(card=='exposure' and config.modes[config.mode][2] or data[1]))
            detail:SetText(FText(card=='exposure' and (config.auto and 'AUTO ISO ON' or 'ISO '..config.isos[config.iso])
                or card=='film' and not captureConfig.outputs[captureConfig.format].png and 'HDR output is ungraded. Film look affects preview / PNG.' or data[2]))
            values.dof:SetText(FText('LENS BLUR    '..config.dofStrengths[config.dofBoost]..'x'))
            values.aim:SetText(FText(content.lens[4] and 'AIM SCALING ON' or 'AIM SCALING OFF'))
            values.rotate:SetText(FText(square and 'SQUARE FRAME' or portrait and 'SET LANDSCAPE' or 'SET PORTRAIT'))
            values.reticle:SetText(FText('RETICLE    '..reticle:upper()))
            values.grid:SetText(FText(config.grid and 'THIRDS GRID ON' or 'THIRDS GRID OFF'))
            values.flash:SetText(FText(config.flash and 'FLASH ON' or 'FLASH OFF'))
        end
        function ui.notice(value)
            notice:SetText(FText(value or ''))
            notice:SetColorAndOpacity({SpecifiedColor=value~='' and gold or quiet,ColorUseRule=0})
        end
        function ui.tick(now)
            artNow=now
            if not artName or showingAbout then return end
            if not ue.valid(artTexture) then
                artTexture=texture('Studio/'..artName)
                artwork:SetBrushFromTexture(artTexture,false)
            end
            artStart=artStart or now
            local frame=math.floor(math.max(0,now-artStart)*10)%48
            if frame==artFrame then return end
            artFrame=frame
            ue.call(widgetPath..'SetRenderTranslation',artwork,
                {X=-(frame%8)*artW,Y=-math.floor(frame/8)*artH})
        end
        return attach()
    end

    local innerX, innerW = panelHeader(x,y,panelW,panelH,"CAMERA SETTINGS","finder")
    label(innerX+30*unit,y+33*unit,innerW-30*unit,13*unit,8,"CAMERA SETUP",quiet)

    local footerY = y+panelH-67*unit
    local notice = label(innerX,footerY-16*unit,innerW,16*unit,10,"",gold)
    local keyboardHints = add("CanvasPanel",innerX,footerY+29*unit,innerW,36*unit)
    local controllerHints = add("CanvasPanel",innerX,footerY+29*unit,innerW,36*unit)
    local navigation = {
        {"cards",0,"Card",binds.token("menuLeft"),binds.token("menuRight")},
        {"values",0,"Change",binds.token("menuNext"),binds.token("menuPrev")},
    }
    if binds.name("menuSelect") ~= "Enter" then
        navigation[#navigation+1] = {"use",0,"Card action",binds.token("menuSelect")}
    end
    ui.addControlRow(0,0,innerW,navigation,keyboardHints,true,.86)
    ui.addControlRow(0,18*unit,innerW,{
        {"tab",0,"Focus",binds.tabHint()}, {"enter",0,"Select","Enter"},
        {"studio",0,"Back",binds.token("studio")},
        {"finder",0,"Viewfinder",binds.token("finder")},
    },keyboardHints,true,.86)
    ui.addControlRow(0,0,innerW,{
        {"padCards",0,"Card","←","→"}, {"padValues",0,"Change","↑","↓"},
        {"padControls",0,"Control","LB","RB"},
        {"padSelect",0,"Select","A"}, {"padBack",0,"Back","B"}, {"padFinder",0,"Finder","LT"},
    },controllerHints,true,.86)

    local tiles = {}
    local cellW, cellH = 100*unit, (96/112)*100*unit
    for i, card in ipairs(cards) do
        local row = math.floor((i-1)/columns)
        local rowCount = math.min(columns,#cards-row*columns)
        local px = x+13*unit+((i-1)%columns+(columns-rowCount)/2)*(tileW+gap)
        local py = y+49*unit+row*(tileH+gap)
        local tile = {}
        tiles[card] = tile
        tile.back = block(px,py,tileW,tileH,color(.049,.067,.056))
        tile.rule = block(px,py,2*unit,tileH,color(.21,.27,.21))
        block(px+2*unit,py+1*unit,tileW-3*unit,20*unit,color(.030,.047,.039))
        local icon = card == "subjects" and "subject" or card == "about" and "finder" or card
        glyph(icon,px+9*unit,py+5*unit,12*unit)
        label(px+27*unit,py+5*unit,tileW-34*unit,17*unit,9,("%02d  %s"):format(i,card:upper()),quiet)
        if card~="about" then
            local clip = add("CanvasPanel",px+(tileW-cellW)/2,py+19*unit,cellW,cellH)
            ue.call(widgetPath.."SetClipping",clip,1)
            tile.image = add("Image",0,0,8*cellW,6*cellH,clip)
        end
        hitBox(px,py,tileW,tileH,"card",i)
        local innerX, innerW = px+9*unit,tileW-18*unit
        if card == "photos" then
            tile.value = label(innerX,py+110*unit,innerW,20*unit,14,"",ink,true)
            tile.detail = label(innerX,py+134*unit,innerW,17*unit,8.5,"",quiet,true)
            button(innerX,py+156*unit,innerW,21*unit,"OUTPUT SETTINGS","outputOpen",i)
            button(innerX,py+181*unit,innerW,21*unit,"OPEN FOLDER","openPhotos",i,nil,nil)
            button(innerX,py+206*unit,innerW,21*unit,"CHOOSE FOLDER","choosePhotos",i,nil,nil)
            button(innerX,py+231*unit,innerW,21*unit,"RESET FOLDER","resetPhotos",i)
        elseif card == "exposure" then
            tile.value = label(innerX,py+110*unit,innerW,20*unit,13,"",ink,true)
            tile.detail = label(innerX,py+134*unit,innerW,17*unit,8.5,"",quiet,true)
            button(innerX,py+156*unit,innerW,21*unit,"EDIT EXPOSURE","exposureOpen",i)
            tile.flash=button(innerX,py+181*unit,innerW,21*unit,"","flash",i)
        elseif card=="about" then
            tile.value=label(innerX,py+45*unit,innerW,22*unit,13,"",gold,true)
            tile.detail=label(innerX,py+70*unit,innerW,24*unit,10,"",quiet,true)
            label(innerX,py+103*unit,innerW,110*unit,9,
                "Audio credits in Assets/Sounds/Credits.txt",ink,true)
        else
            tile.value = stepper(innerX,py+108*unit,innerW,card == "film" and 9.5 or card == "subjects" and 12 or 14,"step",i)
            tile.detail = label(innerX,py+135*unit,innerW,18*unit,8.5,"",quiet,true)
            if card == "lens" then
                ui.addControlRow(px+tileW/2,py+160*unit,innerW,{
                    {"lens",0,"Change lens",binds.token("lensPrev"),binds.token("lensNext")},
                },nil,false,.85)
                tile.scaling = button(innerX,py+189*unit,innerW,22*unit,"","aimScaling",i)
                label(innerX,py+216*unit,innerW,12*unit,8,"DOF MULTIPLIER",quiet)
                tile.dofMultiplier = stepper(innerX,py+231*unit,innerW,11,"dofBoost",i)
            elseif card == "film" then
                tile.filmInfo=label(innerX,py+159*unit,innerW,15*unit,8.5,"",quiet,true)
            elseif card == "frame" then
                tile.rotate = button(innerX,py+156*unit,innerW,21*unit,"ROTATE FRAME","portrait",i,nil,nil,"rotate")
                glyph("reticle",innerX+3*unit,py+181*unit,11*unit)
                label(innerX+20*unit,py+181*unit,innerW-20*unit,13*unit,8,"RETICLE",quiet)
                tile.reticle = stepper(innerX,py+194*unit,innerW,9.5,"reticle",i)
                tile.grid = button(innerX,py+223*unit,innerW,21*unit,"","grid",i,nil,nil)
            elseif card == "subjects" then
                button(innerX,py+156*unit,innerW,21*unit,"PLACE SUBJECT","select",i,nil,nil)
                ui.addControlRow(px+tileW/2,py+185*unit,innerW,{
                    {"placeStart",0,"Shortcut",binds.token("placeStart")},
                },nil,false,.85)
            end
        end
    end

    local footerGap = 8*unit
    local backW, keyW, finderW = 126*unit, 86*unit, 134*unit
    button(innerX,footerY,backW,24*unit,"BACK TO CAMERA","close",nil,nil,nil)
    button(innerX+backW+footerGap,footerY,keyW,24*unit,"KEYBINDS","keybinds",nil,nil,nil,"keybinds")
    button(innerX+innerW-finderW,footerY,finderW,24*unit,
        "OPEN VIEWFINDER","finder",nil,nil,nil,"finder")

    local function drawFrame(tile, cell)
        ue.call(widgetPath.."SetRenderTranslation",tile.image,
            {X=-(cell%8)*cellW/dpi,Y=-math.floor(cell/8)*cellH/dpi})
    end
    local previous
    function ui.update(selected,content,portrait,square,reticle,config,controller)
        ue.call(widgetPath.."SetVisibility",keyboardHints,controller and 2 or 3)
        ue.call(widgetPath.."SetVisibility",controllerHints,controller and 3 or 2)
        for i, card in ipairs(cards) do
            local tile, data = tiles[card], content[card]
            tile.back:SetBrushColor(i == selected and color(.12,.145,.103) or color(.049,.067,.056))
            tile.rule:SetBrushColor(i == selected and gold or color(.21,.27,.21))
            if card == "exposure" then
                local mode = config.modes[config.mode]
                tile.value:SetText(FText(mode[2]))
                tile.detail:SetText(FText(config.auto and config.mode~=1 and "Auto ISO on"
                    or "ISO "..config.isos[config.iso]))
            else
                tile.value:SetText(FText(data[1]))
                tile.detail:SetText(FText(data[2]))
            end
            local art = card == "exposure" and "exposure" or data[3]
            if tile.image and tile.art ~= art then
                tile.image:SetBrushFromTexture(texture("Studio/"..art),false)
                tile.art = art
                tile.start = previous
                drawFrame(tile,0)
            end
        end
        local rotate = tiles.frame.rotate
        rotate:SetText(FText(square and "SQUARE FRAME" or (portrait and "SET LANDSCAPE" or "SET PORTRAIT")))
        rotate:SetColorAndOpacity({SpecifiedColor=square and quiet or ink,ColorUseRule=0})
        tiles.frame.reticle:SetText(FText(reticle))
        tiles.frame.grid:SetText(FText(config.grid and "THIRDS GRID ON" or "THIRDS GRID OFF"))
        tiles.exposure.flash:SetText(FText(config.flash and "FLASH ON" or "FLASH OFF"))
        tiles.lens.scaling:SetText(FText(content.lens[4] and "AIM SCALING ON" or "AIM SCALING OFF"))
        tiles.lens.dofMultiplier:SetText(FText(config.dofStrengths[config.dofBoost].."x"))
        tiles.film.filmInfo:SetText(FText(captureConfig and not captureConfig.outputs[captureConfig.format].png
            and "Preview only / HDR ungraded" or "PNG grain follows ISO"))
    end
    function ui.tick(now)
        local frame = math.floor(now*10)
        if previous == frame then return end
        previous = frame
        for _,tile in pairs(tiles) do
            if tile.image then
                tile.start = tile.start or frame
                drawFrame(tile,(frame-tile.start)%48)
            end
        end
    end
    function ui.notice(value) notice:SetText(FText(value)) end
    return attach()
end
