local parts = (...) or {}
local directory = assert(debug.getinfo(1, "S").source:match("^@(.+[\\/])"))
local buildControls = parts.controls or dofile(directory .. "controls.lua")
local buildAnimation = parts.animation or dofile(directory .. "animation.lua")
local buildHUD = parts.hud or dofile(directory .. "finder_hud.lua")
local buildLCD=parts.lcd or dofile(directory.."camera_lcd.lua")
local buildCanvas=parts.canvas or dofile(directory.."lcd_canvas.lua")

return function(ue, pc, rect, raised, assetPath, binds, reticle, controller, grid, surface, preparation)
    assert(raised or surface, "Lowered photo controls require the camera LCD")
    local ui = { raised = raised,worldSurface=surface~=nil }
    local construct=StaticConstructObject
    if surface then
        ui.renderer=buildCanvas(ue,pc,surface)
        ue,construct=ui.renderer.ue,ui.renderer.construct
    end
    local size=surface or rect
    local dpi, w, h = size.dpi, size.width, size.height
    local unit = surface and 1 or rect.unit
    local function rgb(r, g, b, a)
        return { R = r, G = g, B = b, A = a or 1 }
    end
    local ink = rgb(0.78, 0.81, 0.72)
    local dim = rgb(0.39, 0.43, 0.36)
    local matte = rgb(0.005, 0.007, 0.006)
    local edge = rgb(0.035, 0.047, 0.040)
    local widgetClass = ue.load("/Game/UI/Widget_ConaptUnlockText.Widget_ConaptUnlockText_C")
    local library = ue.object("/Script/UMG.Default__WidgetBlueprintLibrary")
    local widget = library:Create(pc, widgetClass, pc)
    assert(ue.valid(widget), "Cannot create the photo overlay")
    local tree = widget.WidgetTree
    local canvas = construct(ue.object("/Script/UMG.CanvasPanel"), tree)
    assert(ue.valid(canvas), "Cannot create the viewfinder canvas")
    tree.RootWidget = canvas
    local font = ue.load("/Engine/EngineFonts/Roboto.Roboto")

    if preparation then
        -- Keep a strong UMG owner across engine GC. The widget stays
        -- collapsed until the live view takes ownership of the ready HUD.
        preparation.widget=widget
        ue.call("/Script/UMG.Widget:SetVisibility",widget,2)
        ue.call("/Script/UMG.UserWidget:AddToViewport",widget,80)
    end
    local function add(kind, x, y, width, height, parent)
        local child = construct(ue.object("/Script/UMG." .. kind), tree)
        assert(ue.valid(child), "Cannot construct " .. kind)
        local slot = ue.call("/Script/UMG.CanvasPanel:AddChildToCanvas", parent or canvas, child)
        slot:SetPosition({ X = x / dpi, Y = y / dpi })
        slot:SetSize({ X = width / dpi, Y = height / dpi })
        return child
    end

    local function block(x, y, width, height, color, parent)
        local border = add("Border", x, y, width, height, parent)
        border:SetBrushColor(color)
        return border
    end

    local function text(x, y, width, height, size, color, value, parent)
        local label = add("TextBlock", x, y, width, height, parent)
        local settings = { TypefaceFontName = FName("Regular"), Size = size * unit / dpi }
        if ue.valid(font) then settings.FontObject = font end
        label:SetFont(settings)
        label:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
        label:SetText(FText(value or ""))
        return label
    end

    local textures = {}
    local function picture(name, x, y, width, height, opacity, parent)
        local texture = textures[name]
        if not ue.valid(texture) then
            local library = ue.object("/Script/Engine.Default__KismetRenderingLibrary")
            texture = raised and ue.finderTexture and ue.finderTexture(pc,name)
                or library:ImportFileAsTexture2D(pc, assetPath .. name .. ".png")
            assert(ue.valid(texture), "Cannot load camera art " .. name)
            textures[name] = texture
        end
        local image = add("Image", x, y, width, height, parent)
        image:SetBrushFromTexture(texture, false)
        ue.call("/Script/UMG.Widget:SetRenderOpacity", image, opacity)
        return image
    end

    local draw = { add = add, block = block, text = text, picture = picture }
    buildControls(ue, ui, draw, unit)
    local cameraArt
    local toastY
    local formatIcon = rect.portrait and "Controls/portrait" or "Controls/landscape"
    local key = binds.token
    local lens = controller and { "lens", 77, "LENS", "←", "→" }
        or { "lens", 77, "LENS", key("lensPrev"), key("lensNext") }
    local frame = { "frame", 78, "ROTATE", controller and "RB + Y" or key("frame") }
    local walk = { "walk", 88, "SLOW WALK", controller and "L3" or key("walk") }
    local studio = { "studio", 147, "CAMERA SETTINGS", controller and "Y" or key("studio") }
    local placeSubject = { "placeStart", 103, "PLACE SUBJECT", key("placeStart") }

    if raised then
        -- Replace the physical bezel with the same-sized matte while the
        -- glass dissolves. Keep the HUD on its own layer until eye contact.
        local surround=canvas
        local x, y, fw, fh = rect.x, rect.y, rect.w, rect.h
        block(0, 0, w, y, matte)
        block(0, y + fh, w, h - y - fh, matte)
        block(0, y, x, fh, matte)
        block(x + fw, y, w - x - fw, fh, matte)
        canvas=add("CanvasPanel",0,0,w,h,surround)
        local atEye,framed
        function ui.setAtEye(ready,glass)
            local frame=ready or glass or false
            if framed~=frame then
                ue.call("/Script/UMG.Widget:SetVisibility",surround,frame and 3 or 2)
                framed=frame
            end
            if ready~=atEye then
                ue.call("/Script/UMG.Widget:SetVisibility",canvas,ready and 3 or 2)
                atEye=ready
            end
        end
        ui.setAtEye(false)
        ui.flash=block(x,y,fw,fh,rgb(.94,.97,1))
        ue.call("/Script/UMG.Widget:SetRenderOpacity",ui.flash,0)
        local lip = math.max(2, 2 * unit)
        block(x - lip, y - lip, fw + lip * 2, lip, edge)
        block(x - lip, y + fh, fw + lip * 2, lip, edge)
        block(x - lip, y, lip, fh, edge)
        block(x + fw, y, lip, fh, edge)
        local seam = rgb(.065,.080,.067)
        block(x - lip, y - lip, fw + lip * 2, unit, seam)
        block(x - lip, y + fh + lip - unit, fw + lip * 2, unit, seam)

        local thirds = add("CanvasPanel",x,y,fw,fh)
        local guide = rgb(.78,.83,.76,.28)
        local shadow = rgb(.002,.004,.003,.35)
        local stroke = math.max(1,.6*unit)
        for i=1,2 do
            block(fw*i/3+stroke,0,stroke,fh,shadow,thirds)
            block(fw*i/3,0,stroke,fh,guide,thirds)
            block(0,fh*i/3+stroke,fw,stroke,shadow,thirds)
            block(0,fh*i/3,fw,stroke,guide,thirds)
        end
        ue.call("/Script/UMG.Widget:SetVisibility",thirds,grid and 3 or 2)
        if preparation then
            -- Reserve the HUD layer now so later stages keep the reticle
            -- and shutter curtain on top. No extra visible frame is drawn.
            local layer=add("CanvasPanel",0,0,w,h)
            local function populate(work)
                local parent=canvas
                canvas=layer
                local nextStage=work()
                canvas=parent
                if nextStage then return function() return populate(nextStage) end end
            end
            preparation.work=function()
                return populate(function()
                    return buildHUD(ue,ui,rect,binds,controller,draw,true)
                end)
            end
        else
            buildHUD(ue, ui, rect, binds, controller, draw)
        end

        if reticle ~= 4 then
            local cx, cy = x + fw / 2, y + fh / 2
            local diameter = math.min(fw, fh) * (reticle == 3 and .24 or reticle == 2 and .12 or .21)
            local targetH = diameter * (reticle == 2 and .75 or 1)
            local art = reticle == 1 and "Controls/reticle-optical"
                or reticle == 2 and "Controls/focus-ring" or "Studio/reticle-circle"
            ui.focusIdleOpacity = reticle == 2 and .38 or .68
            ui.focusRing = picture(art, cx - diameter / 2, cy - targetH / 2, diameter, targetH, ui.focusIdleOpacity)
        end
        ui.curtain = add("CanvasPanel", x, y, fw, fh)
        ue.call("/Script/UMG.Widget:SetClipping", ui.curtain, 1)
        ui.topCurtain = block(0, 0, fw, fh / 2, matte, ui.curtain)
        ui.bottomCurtain = block(0, fh / 2, fw, fh / 2, matte, ui.curtain)
        ui.curtainTravel = fh / (2 * dpi)
        ue.call("/Script/UMG.Widget:SetVisibility", ui.curtain, 2)
        toastY = y + fh - 30 * unit
    elseif surface then
        toastY=buildLCD(ue,ui,draw,binds,controller,surface.portrait)
    else
        local width = math.min(616 * unit, w - 30 * unit)
        local cardHeight = 91
        local x, y = (w - width) / 2, h - (cardHeight + 23) * unit
        block(x, y, width, cardHeight * unit, rgb(0.014, 0.019, 0.016, 0.96))
        block(x, y, width, 1 * unit, rgb(0.31, 0.35, 0.29))
        block(x, y + 1 * unit, 3 * unit, (cardHeight - 1) * unit, rgb(0.64, 0.39, 0.20))
        local cellW, cellH = 74 * unit, (96 / 112) * 74 * unit
        cameraArt = add("CanvasPanel", x + 8 * unit, y + (cardHeight * unit - cellH) / 2, cellW, cellH)
        ue.call("/Script/UMG.Widget:SetClipping", cameraArt, 1)
        local atlas = picture("Studio/camera", 0, 0, 8 * cellW, 6 * cellH, 1, cameraArt)
        local started, previous
        function ui.tickCameraArt(now)
            started = started or now
            local frame = math.floor((now - started) * 10) % 48
            if frame == previous then return end
            previous = frame
            ue.call("/Script/UMG.Widget:SetRenderTranslation", atlas,
                { X = -(frame % 8) * cellW / dpi, Y = -math.floor(frame / 8) * cellH / dpi })
        end
        block(x + 82 * unit, y + 8 * unit, unit, (cardHeight-16) * unit, rgb(.16,.22,.17))
        text(x + 92 * unit, y + 8 * unit, 133 * unit, 17 * unit, 12, ink, "35 MM CAMERA")
        ui.lens = text(x + 225 * unit, y + 5 * unit, width - 239 * unit, 21 * unit, 15, ink)
        picture(formatIcon, x + 92 * unit, y + 29 * unit, 18 * unit, 14 * unit, 1)
        ui.summary = text(x + 115 * unit, y + 28 * unit, width - 126 * unit, 16 * unit, 9.5, dim)
        local controlsX = x + 92 * unit
        local controlsWidth = width - 104 * unit
        local finder = { "finder", 138, "RAISE VIEWFINDER", controller and "LT" or key("finder") }
        local shooting = add("CanvasPanel",controlsX,y+47*unit,controlsWidth,19*unit)
        ui.addControlRow(0, 0, controlsWidth, { finder, lens, frame }, shooting, true)
        ui.addControlRow(controlsX, y + 69 * unit, controlsWidth, { walk, studio, placeSubject }, nil, true)

        local placement = add("CanvasPanel", x, y - 72*unit, width, 45*unit)
        block(0, 0, width, 45*unit, rgb(0.014, 0.019, 0.016, 0.96), placement)
        block(0, 0, width, unit, rgb(0.31, 0.35, 0.29), placement)
        block(0, unit, 3*unit, 44*unit, rgb(0.64, 0.39, 0.20), placement)
        local poseLabel = text(12*unit, 4*unit, width-24*unit, 16*unit, 11, ink, "", placement)
        ui.addControlRow(12*unit, 22*unit, width - 24*unit, {
            { "place", 68, "PLACE", controller and "RT" or key("shoot") },
            { "finish", 73, "FINISH", controller and "LT" or key("finder") },
            controller and { "turn",85,"TURN","←","→" } or { "turn",85,"TURN",key("placeLeft"),key("placeRight") },
            { "pose", 64, "POSE", controller and "↑" or key("placePose") },
            { "undo", 71, "UNDO", controller and "X" or key("placeUndo") },
        }, placement, true)
        local placing, lastPose
        function ui.setPlacement(pose)
            local visible = type(pose) == "string"
            if visible ~= placing then
                ue.call("/Script/UMG.Widget:SetVisibility", placement, visible and 3 or 2)
                ue.call("/Script/UMG.Widget:SetVisibility", shooting, visible and 2 or 3)
                ui.setControlVisible("placeStart", not visible)
                placing = visible
            end
            if visible and pose ~= lastPose then
                lastPose = pose
                poseLabel:SetText(FText("PLACE SUBJECTS   /   " .. pose))
            end
        end
        ui.setPlacement(false)
        toastY = y - 26 * unit
    end

    local noticeWidth=surface and w-64 or 220*unit
    ui.notice = add("CanvasPanel", (w-noticeWidth)/2, toastY, noticeWidth, surface and 36 or 21 * unit)
    block(0, 0, noticeWidth, surface and 36 or 21 * unit, rgb(0.025, 0.036, 0.029, 0.90), ui.notice)
    ui.status = text(0, 2 * unit, noticeWidth, surface and 32 or 17 * unit, surface and 22 or 11, ink, "", ui.notice)
    ue.call("/Script/UMG.TextLayoutWidget:SetJustification", ui.status, 1)
    ue.call("/Script/UMG.Widget:SetRenderOpacity", ui.notice, 0)
    local queueY=surface and h-30 or raised and math.max(5*unit,rect.y-58*unit) or toastY-21*unit
    local saveStatus=text(surface and 32 or w-280*unit,queueY,surface and w-64 or 260*unit,
        surface and 28 or 17*unit,surface and 18 or 9,rgb(.88,.73,.47),"")
    ue.call("/Script/UMG.TextLayoutWidget:SetJustification",saveStatus,2)
    local previousStatus
    function ui.setSaveStatus(value)
        if previousStatus==value then return end
        saveStatus:SetText(FText(value))
        previousStatus=value
    end
    buildAnimation(ue, ui, canvas, unit, dpi, cameraArt)

    ue.call("/Script/UMG.Widget:SetVisibility", widget, preparation and 2 or 3)
    function ui.visible(visible)
        ue.call("/Script/UMG.Widget:SetVisibility", widget, visible and 3 or 2)
    end
    function ui.close()
        if ue.valid(widget) then ui.visible(false) end
        if ui.releaseSurface then ui.releaseSurface() end
        if ui.renderer then ui.renderer.release()
        elseif ue.valid(widget) then ue.call('/Script/UMG.Widget:RemoveFromParent',widget) end
        ui.releaseSurface=nil
    end

    if not surface then
        if not preparation then ue.call("/Script/UMG.UserWidget:AddToViewport", widget, 80) end
        preparation=nil
        ue.call("/Script/UMG.UserWidget:SetDesiredSizeInViewport", widget, { X = w / dpi, Y = h / dpi })
        ue.call("/Script/UMG.UserWidget:SetPositionInViewport", widget, { X = 0, Y = 0 }, false)
    end
    ui.widget = widget
    return ui
end
