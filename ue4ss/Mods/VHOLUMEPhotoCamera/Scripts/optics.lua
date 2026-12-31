return function(ue, system, pose, refresh, binds, exposure)
    local optics = { enabled = true, manual = false, distance = 400 }
    local maxDistance = 100000 -- One kilometer is treated as infinity.
    local minDistance = 35
    local noColor = { R = 0, G = 0, B = 0, A = 0 }

    -- The installed UE 5.4 build's cinematic DOF profile. Affect only DOF
    -- while the viewfinder is raised and blur is enabled.
    local quality = {
        {"r.DepthOfFieldQuality", 4},
        {"r.DOF.Gather.ResolutionDivisor", 1},
        {"r.DOF.Gather.AccumulatorQuality", 1},
        {"r.DOF.Gather.PostfilterMethod", 1},
        {"r.DOF.Gather.EnableBokehSettings", 1},
        {"r.DOF.Gather.RingCount", 5},
        -- Additive foreground sprites can spill bright near surfaces across
        -- occlusion edges. Keep foreground bokeh in the gather/recombine path.
        {"r.DOF.Scatter.ForegroundCompositing", 0},
        {"r.DOF.Scatter.BackgroundCompositing", 2},
        {"r.DOF.Scatter.EnableBokehSettings", 1},
        {"r.DOF.Scatter.MaxSpriteRatio", 0.25},
        {"r.DOF.Recombine.Quality", 2},
        {"r.DOF.Recombine.EnableBokehSettings", 1},
        {"r.DOF.TemporalAAQuality", 1},
        {"r.DOF.Kernel.MaxForegroundRadius", 0.0125},
        {"r.DOF.Kernel.MaxBackgroundRadius", 0.025},
    }

    local function value(name, target)
        if math.type(target) == "integer" then return system():GetConsoleVariableIntValue(name) end
        return system():GetConsoleVariableFloatValue(name)
    end

    local function set(pc, name, number)
        system():ExecuteConsoleCommand(pc, string.format("%s %.9g", name, number), pc)
    end

    local focusDistance = 240
    local sensorWidth = 36
    local carryFields = {
        "DepthOfFieldFocalDistance",
        "DepthOfFieldFstop",
        "DepthOfFieldMinFstop",
        "DepthOfFieldSensorWidth",
        "DepthOfFieldDepthBlurRadius",
    }

    local function restoreRenderer(pc, settings)
        if ue.valid(pc) then
            for name, setting in pairs(settings) do
                if math.abs(value(name, setting[2]) - setting[2]) < .000001 then
                    set(pc, name, setting[1])
                end
            end
        end
    end

    local function copyRendererSetting(pc, settings, name, target)
        local previous = value(name, target)
        if math.abs(previous-target) >= .000001 then
            settings[name] = {previous, target}
            set(pc, name, target)
        end
    end

    local function unchanged(current, applied)
        if type(current) == "number" and type(applied) == "number" then
            return math.abs(current-applied) <= .000001 * math.max(1,math.abs(applied))
        end
        return current == applied
    end

    function optics.releaseCarry(active, replacementController)
        local blur = active.carryBlur
        if not blur then return end
        active.carryBlur = nil
        local ok, err = pcall(function()
            if not ue.valid(blur.camera) then return end
            local pp = blur.camera.PostProcessSettings
            for field, previous in pairs(blur.before) do
                local applied = blur.applied[field]
                if applied ~= nil and unchanged(pp[field],applied) then pp[field] = previous end
            end
            if blur.raisedBlend and unchanged(blur.camera.PostProcessBlendWeight,1) then
                blur.camera.PostProcessBlendWeight = blur.blend
            end
        end)
        restoreRenderer(ue.valid(blur.pc) and blur.pc or replacementController,blur.renderer)
        if not ok then error(err) end
    end

    local function carrySettings(camera, pc, blur)
        assert(ue.valid(camera) and ue.valid(pc), "Carry focus camera is unavailable")
        local pp = camera.PostProcessSettings
        for _, field in ipairs(carryFields) do
            blur.before[field] = pp[field]
            local flag = "bOverride_" .. field
            blur.before[flag] = pp[flag]
        end
        blur.blend = camera.PostProcessBlendWeight
        if blur.blend <= 0 then
            camera.PostProcessBlendWeight = 1
            blur.raisedBlend = true
        end
        -- Keep the foreground gather maximum small. The far cap also controls
        -- the blur of architecture during transit; neither applies to photos.
        copyRendererSetting(pc,blur.renderer,"r.DepthOfFieldQuality",
            math.max(2,value("r.DepthOfFieldQuality",2)))
        copyRendererSetting(pc,blur.renderer,"r.DOF.Recombine.Quality",
            math.max(1,value("r.DOF.Recombine.Quality",1)))
        copyRendererSetting(pc,blur.renderer,"r.DOF.Scatter.ForegroundCompositing",0)
        copyRendererSetting(pc,blur.renderer,"r.DOF.Kernel.MaxForegroundRadius",.0025)
        copyRendererSetting(pc,blur.renderer,"r.DOF.Kernel.MaxBackgroundRadius",.0005)
    end

    local function writeCarryField(pp, blur, field, target)
        pp[field] = target
        blur.applied[field] = target
    end

    local function applyCarry(active, strength)
        local camera = active.firstPerson
        local blur = active.carryBlur
        if not blur then
            blur = {camera=camera, pc=active.pc, before={}, applied={}, renderer={}}
            active.carryBlur = blur
            carrySettings(camera,active.pc,blur)
        end
        local fov = math.min(150,math.max(25,camera.FieldOfView))
        local focalLength = sensorWidth / (2 * math.tan(math.rad(fov * .5)))
        -- Size the circle of confusion around the camera's 30 cm carry pose.
        -- A 0.19% radius corresponds to 3.6 pixels at a 1920-pixel view.
        local focalMM, carryMM = focusDistance * 10, 300
        local radius = .0019 * strength
        local fstop = focalLength^2 * (focalMM-carryMM)
            / (2*sensorWidth*radius*carryMM*(focalMM-focalLength))
        local pp = camera.PostProcessSettings
        local values = {focusDistance, fstop, 1, sensorWidth, 0}
        for index, field in ipairs(carryFields) do
            writeCarryField(pp,blur,field,values[index])
            writeCarryField(pp,blur,"bOverride_" .. field,true)
        end
        blur.strength = strength
    end

    function optics.tickCarry(active, capturing)
        local body = active.viewmodel
        local blur = active.carryBlur
        if blur and (blur.camera ~= active.firstPerson or not ue.valid(blur.camera)) then
            optics.releaseCarry(active)
        end
        if active.carryBlurFailed or active.raised or active.menuOpen or active.studio or active.stowAt
                or capturing or not body or not body.visible or body.move or body.inspectMove
                or body.inspecting or (body.inspectAmount or 0) > 0 or not body.bob then
            optics.releaseCarry(active)
            return
        end
        local speedFraction = math.min(1,(body.bob.travelSpeed or 0)/1550)
        local strength = speedFraction * (2 - speedFraction)
        if strength < .025 then
            optics.releaseCarry(active)
            return
        end
        if active.carryBlur and math.abs(strength-active.carryBlur.strength) < .01 then return end
        local ok, err = pcall(applyCarry,active,strength)
        if not ok then
            optics.releaseCarry(active)
            active.carryBlurFailed = true
            return err
        end
    end

    local function setQuality(active)
        active.dofSettings = active.dofSettings or {}
        for _, setting in ipairs(quality) do
            local name, target = setting[1], setting[2]
            -- Boost changes the optical aperture, not the renderer's maximum
            -- footprint. Expanding kernels to 15% of the screen amplifies
            -- foreground halos and coarse recombination at depth boundaries.
            local current = value(name,target)
            local previous = active.dofSettings[name]
            if previous then
                if math.abs(current-previous[2]) < .000001 and math.abs(current-target) > .000001 then
                    set(active.pc,name,target)
                    previous[2] = target
                end
            elseif math.abs(current-target) > .000001 then
                active.dofSettings[name] = {current,target}
                set(active.pc,name,target)
            end
        end
    end

    function optics.release(active, pc)
        optics.releaseCarry(active,pc)
        if active.dofSettings then restoreRenderer(pc,active.dofSettings) end
        active.dofSettings = nil
    end

    local function clampDistance(active, distance)
        local closest = math.max(minDistance, active.focalLength * .12)
        return math.max(closest, math.min(maxDistance, distance))
    end

    local function traceSubject(active)
        local start, rotation = pose(active)
        local yaw, pitch = math.rad(rotation.Yaw), math.rad(rotation.Pitch)
        local horizontal = math.cos(pitch) * maxDistance
        local finish = {
            X = start.X + math.cos(yaw) * horizontal,
            Y = start.Y + math.sin(yaw) * horizontal,
            Z = start.Z + math.sin(pitch) * maxDistance,
        }
        local hit = {}
        if system():LineTraceSingle(active.pawn, start, finish, 0, true, {active.camera},
                0, hit, true, noColor, noColor, 0) then
            return hit.Distance
        end
    end

    local function sampleSubject(active)
        active.subjectDistance = traceSubject(active)
        return active.subjectDistance
    end

    function optics.autofocus(active)
        if not active.raised then return end
        local subject = sampleSubject(active)
        if subject then
            active.focusGoal = nil
            optics.distance = clampDistance(active, subject)
            optics.enabled, optics.manual, optics.locked = true, true, true
            optics.apply(active)
        end
        refresh(active)
        return subject ~= nil
    end

    function optics.focusIndicator(active)
        local subject = active.subjectDistance
        if not subject then return 0 end
        local focalLength = active.focalLength
        local subjectMm = math.max(focalLength + 1, subject * 10)
        local focusMm = optics.distance * 10
        -- Use a fixed reference aperture so the indicator stays sensitive when stopped down.
        local errorMm = focalLength ^ 2 * (1 / subjectMm - 1 / focusMm)
            / (2.8 * (1 - focalLength / focusMm))
        -- Limit the distance tolerance as well as the blur, especially on wide lenses.
        local relativeError = math.abs(math.log(subjectMm / focusMm))
        if math.abs(errorMm) <= 0.0015 and relativeError <= 0.002 then return 2 end
        return errorMm < 0 and 3 or 1
    end

    function optics.apply(active)
        if not active.raised then return end
        optics.distance = clampDistance(active, optics.distance)
        if active.focusGoal then active.focusGoal = clampDistance(active, active.focusGoal) end
        local pp = active.lens.PostProcessSettings
        -- Zero focus distance disables cinematic DOF on the photo camera.
        pp.bOverride_DepthOfFieldFocalDistance = true
        -- Keep the close glove readable until the eyepiece reaches the eye.
        pp.DepthOfFieldFocalDistance = optics.enabled and not active.liftingFinder and optics.distance or 0
        if optics.enabled then
            local strength = exposure.dofStrengths[exposure.dofBoost]
            setQuality(active)
            pp.bOverride_DepthOfFieldFstop = true
            pp.DepthOfFieldFstop = active.exposure.aperture/strength
            pp.bOverride_DepthOfFieldMinFstop = true
            pp.DepthOfFieldMinFstop = 1/strength
            pp.bOverride_DepthOfFieldBladeCount = true
            pp.DepthOfFieldBladeCount = 9
            pp.bOverride_DepthOfFieldSensorWidth = true
            pp.DepthOfFieldSensorWidth = active.rect.filmWidth * active.rect.fullWidth / active.rect.w
        else
            optics.release(active, active.pc)
        end
        active.lens.PostProcessBlendWeight = 1
    end

    local function turnFocus(active, ticks, fine, now)
        local start = active.focusGoal or optics.distance
        local step = 0.04
        if fine then
            local focalLength = active.focalLength
            step = math.min(0.0012, 0.0008 * 2.8 * (start * 10 - focalLength) / focalLength ^ 2)
        end
        active.focusGoal = clampDistance(active, start * math.exp(ticks * step))
        active.focusUpdateAt = now
        optics.locked = false
        refresh(active)
    end

    local function animateFocus(active, now)
        local goal = active.focusGoal
        if not goal then return end
        local remaining = math.log(goal / optics.distance)
        local elapsed = math.max(0, now - active.focusUpdateAt)
        active.focusUpdateAt = now
        if math.abs(remaining) < 0.000001 then
            optics.distance, active.focusGoal = goal,nil
        else
            optics.distance = optics.distance * math.exp(remaining * (1 - math.exp(-elapsed / 0.035)))
        end
        if optics.enabled and not active.liftingFinder then
            active.lens.PostProcessSettings.DepthOfFieldFocalDistance = optics.distance
        end
        refresh(active)
    end

    function optics.moveFocus(active, ticks, fine, now)
        if not active.raised or not optics.manual or ticks == 0 then return end
        turnFocus(active, ticks, fine, now)
        return fine and "fine" or "focus"
    end

    function optics.tick(active, now)
        if not active.raised then return end
        if now >= (active.subjectCheck or 0) then
            active.subjectCheck = now + 0.07
            local subject = sampleSubject(active)
            if not optics.manual then
                local distance = clampDistance(active, subject or maxDistance)
                if math.abs(optics.distance - distance) >= 0.1 then
                    optics.distance = distance
                    if optics.enabled then optics.apply(active) end
                end
            end
            refresh(active)
        end
        if optics.manual then
            animateFocus(active, now)
            local far = binds.pressed(active.pc,"focusFar")
            local near = binds.pressed(active.pc,"focusNear")
            if far ~= near then
                local amount = math.max(1, math.abs(binds.wheel))
                return optics.moveFocus(active, far and amount or -amount, binds.isFine(active.pc), now)
            end
        end
    end

    function optics.toggle(active)
        if not active.raised then return end
        optics.enabled = not optics.enabled
        if optics.enabled and not optics.manual then
            optics.distance = clampDistance(active, sampleSubject(active) or maxDistance)
        end
        optics.apply(active)
        refresh(active)
    end

    function optics.toggleManual(active)
        if not active.raised then return end
        active.focusGoal = nil
        if not optics.enabled or optics.manual then
            optics.distance = clampDistance(active, sampleSubject(active) or maxDistance)
        end
        optics.manual = not optics.manual
        optics.locked = false
        optics.enabled = true
        optics.apply(active)
        refresh(active)
    end

    local function meters(distance)
        if distance >= maxDistance then return "INF" end
        if distance < 1000 then return string.format("%.3f m", distance / 100) end
        return string.format("%.2f m", distance / 100)
    end

    function optics.readout(active)
        local mode = optics.locked and "AF-L " or (optics.manual and "MF " or "AF ")
        local subject = active.subjectDistance
        return mode .. meters(optics.distance), subject and meters(subject) or "NO TARGET"
    end

    return optics
end

