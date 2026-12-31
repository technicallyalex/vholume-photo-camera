return function(ue,ui,draw,binds,controller,portrait)
    local ink={R=.78,G=.82,B=.72,A=1}
    local quiet={R=.37,G=.46,B=.38,A=1}
    local amber={R=.67,G=.46,B=.24,A=1}
    local function text(x,y,w,h,size,value,color,parent)
        return draw.text(x,y,w,h,size,color or ink,value,parent)
    end
    local w,h=portrait and 576 or 1024,portrait and 1024 or 576
    local inner=w-64
    ui.portraitLCD=portrait
    draw.block(0,0,w,h,{R=.012,G=.022,B=.016,A=1})
    draw.block(32,34,inner,4,quiet)
    text(w-142,48,110,36,22,'READY',amber)
    ui.lens=text(34,46,inner-136,46,34,'')
    local meter=text(34,99,inner,74,portrait and 40 or 60,'')
    local details=text(36,174,inner-4,44,29,'',amber)
    function ui.setReadout(mode,values,speed)
        meter:SetText(FText(string.format('f/%g     %s',values.aperture,speed)))
        details:SetText(FText(string.format('%s     %sISO %d%s',mode,
            values.isoAuto and 'AUTO ' or '',values.iso,values.flash and '     FLASH' or '')))
    end
    ui.summary=text(36,222,inner-4,76,24,'',quiet)
    ui.summary:SetAutoWrapText(true)
    draw.block(32,287,inner,4,quiet)
    local carry=draw.add('CanvasPanel',32,300,inner,h-400)
    local function key(id,pad) return controller and pad or binds.label(id) end
    local function shortcut(i,value)
        local right=not portrait and i%2==1
        local y=portrait and 22+i*93 or (i<2 and 0 or i<4 and 68 or 119)
        text(right and 552 or 8,y,portrait and inner-12 or right and 400 or 526,
            50,i<2 and 27 or portrait and 25 or 22,value,i<2 and ink or quiet,carry)
    end
    shortcut(0,key('finder','LT')..'   RAISE VIEWFINDER')
    shortcut(1,key('studio','Y')..'   CAMERA SETTINGS')
    shortcut(2,key('lensPrev','LEFT')..' / '..key('lensNext','RIGHT')..'   LENS')
    shortcut(3,key('frame','RB + Y')..'   ROTATE')
    shortcut(4,key('walk','L3')..'   SLOW WALK')
    shortcut(5,key('placeStart','G')..'   SUBJECT')
    local placement=draw.add('CanvasPanel',32,300,inner,h-400)
    local pose=text(8,0,inner-16,45,28,'',ink,placement)
    text(8,65,inner-16,40,24,key('shoot','RT')..'   PLACE     '..key('finder','LT')..'   FINISH',ink,placement)
    text(8,118,inner-16,90,22,'Z / X   TURN     C   POSE     BACKSPACE   UNDO',quiet,placement):SetAutoWrapText(true)
    function ui.setPlacement(value)
        ue.call('/Script/UMG.Widget:SetVisibility',placement,value and 3 or 2)
        ue.call('/Script/UMG.Widget:SetVisibility',carry,value and 2 or 3)
        if value then pose:SetText(FText('SUBJECT  /  '..value)) end
    end
    ui.setPlacement(false)
    draw.block(32,h-86,inner,4,quiet)
    return h-76
end
