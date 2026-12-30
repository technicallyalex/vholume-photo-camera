return function(ue, assetPath, log)
    local audio = {}
    local media = "/Script/MediaAssets.MediaPlayer:"
    local synth = "/Script/AudioMixer.SynthComponent:"
    local componentPath = "/Script/MediaAssets.MediaSoundComponent:"
    local relativeTransform = {
        Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
        Translation = { X = 0, Y = 0, Z = 0 },
        Scale3D = { X = 1, Y = 1, Z = 1 },
    }

    local function makeChannel(active, name)
        local channel = {}
        active.soundChannels[name] = channel
        channel.component = ue.call("/Script/Engine.Actor:AddComponentByClass", active.pc,
            ue.object("/Script/MediaAssets.MediaSoundComponent"), true, relativeTransform, true)
        assert(ue.valid(channel.component), "Camera audio component unavailable")
        channel.player = StaticConstructObject(ue.object("/Script/MediaAssets.MediaPlayer"), channel.component)
        assert(ue.valid(channel.player), "Camera audio player unavailable")
        channel.player.PlayOnOpen = true
        channel.player.NativeAudioOut = false
        channel.component.bIsUISound = true
        local soundClass = ue.load("/Game/Audio/SoundClasses/SC_UI.SC_UI")
        if ue.valid(soundClass) then channel.component.SoundClass = soundClass end
        ue.call(componentPath .. "SetMediaPlayer", channel.component, channel.player)
        -- Retain the player through the component's reflected media asset field.
        channel.component.MediaPlayer = channel.player
        ue.call("/Script/Engine.Actor:FinishAddComponent", active.pc, channel.component, true, relativeTransform)
        local volume = name == "dial" and .32 or name == "tab" and .95 or name == "button" and .90 or .62
        ue.call(synth .. "SetVolumeMultiplier", channel.component, volume)
        ue.call("/Script/Engine.ActorComponent:Activate", channel.component, true)
        return channel
    end

    -- Older kits omit these files. Skip absent cues without muting other actions.
    local optional = {}
    for _, cue in ipairs({"speed","iso","exposure","autoiso","fine","ratio","film",
        "open","navigate","tab","select","close","start","place","rotate","pose","undo","finish","saved"}) do
        local file = io.open(assetPath .. "Sounds/" .. cue .. ".mp4", "rb")
        optional[cue] = file ~= nil
        if file then file:close() end
    end

    -- WMF plays each clip at its recorded rate. Keep the original first
    -- click and vary subsequent clicks without repeating the last take.
    local varied = {select=true,navigate=true,tab=true,focus=true,fine=true,
        aperture=true,speed=true,iso=true,lens=true}
    local previous = {}
    local function playClick(player, sounds, cue)
        local original = sounds..cue..".mp4"
        local last = previous[cue]
        if last and last >= 0 then
            local take = math.random(0,3)
            if take >= last then take = take + 1 end
            if take ~= 0 then
                local path = sounds.."Variations/"..cue.."-"..take..".mp4"
                local file = io.open(path,"rb")
                if file then
                    file:close()
                    if ue.call(media.."OpenFile",player,path) then
                        previous[cue] = take
                        return true
                    end
                else
                    -- Older sound packs provide only the base recording.
                    previous[cue] = -1
                end
            end
        end
        if varied[cue] and previous[cue] ~= -1 then previous[cue] = 0 end
        return ue.call(media.."OpenFile",player,original)
    end

    function audio.play(active, cue, now, duration)
        if active.soundFailed then return end
        if optional[cue] == false then return end
        local dial = cue == "focus" or cue == "fine"
        -- A select or navigation click must not interrupt an in-flight tab cue.
        local name = dial and "dial" or cue == "shutter" and "shutter" or cue == "tab" and "tab"
            or cue == "select" and "button" or "handling"
        if name == "dial" and now < (active.nextDialSound or 0) then return end
        local ok, err = pcall(function()
            active.soundChannels = active.soundChannels or {}
            local channel = active.soundChannels[name] or makeChannel(active, name)
            -- VHOLUME's WMF player opens WAVs but does not play these PCM clips.
            -- One media clock for both clicks, independent of frame rate and save time.
            -- A timed file is named for the interval between clicks in 48 kHz samples.
            local sounds = assetPath .. "Sounds/"
            if name == "shutter" and duration and duration > 0 then
                local samples = math.floor(duration * 48000 + .5)
                if ue.call(media .. "OpenFile", channel.player, sounds .. "Timed/" .. samples .. ".mp4") then
                    return
                end
                log("Timed shutter unavailable, using regular shutter")
            end
            assert(playClick(channel.player, sounds, cue),
                "Could not open camera cue " .. cue)
            if name == "dial" then active.nextDialSound = now + .115 end
        end)
        if not ok then
            if name ~= "shutter" and name ~= "tab" and name ~= "button" then active.soundFailed = true end
            log("Camera sound: " .. tostring(err))
        end
    end

    function audio.cancelShutter(active)
        local channel = active.soundChannels and active.soundChannels.shutter
        if channel and ue.valid(channel.player) then
            local ok, err = pcall(ue.call, media .. "Close", channel.player)
            if not ok then log("Shutter cleanup: " .. tostring(err)) end
        end
    end

    function audio.release(active)
        for _, channel in pairs(active.soundChannels or {}) do
            if ue.valid(channel.player) then ue.call(media .. "Close", channel.player) end
            if ue.valid(channel.component) then
                ue.call("/Script/Engine.ActorComponent:K2_DestroyComponent", channel.component, active.pc)
            end
        end
        active.soundChannels = nil
    end

    -- Cold media initialization otherwise blocks the first visible equip.
    -- Open the actual cue with autoplay disabled, then close
    -- the temporary channel before accepting input or leaving this map.
    local preparing
    function audio.finishPreparation()
        local active=preparing
        preparing=nil
        if active then
            local ok,err=pcall(audio.release,active)
            if not ok then log("Audio warmup cleanup: "..tostring(err)) end
        end
    end

    function audio.prepare(pc)
        if not ue.valid(pc) then return end
        preparing={pc=pc,soundChannels={}}
        local ok,err=pcall(function()
            local channel=makeChannel(preparing,"handling")
            channel.player.PlayOnOpen=false
            assert(ue.call(media.."OpenFile",channel.player,assetPath.."Sounds/equip.mp4"),"Cannot prepare equip sound")
        end)
        if not ok then
            audio.finishPreparation()
            log("Deferred camera sound: "..tostring(err))
        end
        return ok
    end

    return audio
end
