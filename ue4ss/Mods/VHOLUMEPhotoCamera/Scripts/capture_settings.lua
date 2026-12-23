return function()
    local config = {format=1}
    -- Existing indices remain stable for saved capture preferences.
    config.formats = {"PNG", "EXR", "PNG + EXR", "DNG", "PNG + DNG", "EXR + DNG", "PNG + EXR + DNG"}
    config.outputs = {{png=true},{exr=true},{png=true,exr=true},{dng=true},
        {png=true,dng=true},{exr=true,dng=true},{png=true,exr=true,dng=true}}
    local path
    function config.load(saved)
        if path then return end
        path = saved:gsub("[/\\]+$","").."/VHOLUMEPhotoCamera.capture"
        local file=io.open(path,"rb") or io.open(path..".bak","rb")
        if not file then return end
        local body=file:read(1025);file:close()
        if not body or #body>1024 then return end
        -- Ignore removed resolution/method keys from older saved preferences.
        for key,limit in pairs({format=#config.formats}) do
            local value=tonumber(("\n"..body.."\n"):match("\n"..key.."=(%d+)[\r\n]"))
            if value and value>=1 and value<=limit then config[key]=value end
        end
    end
    function config.step(key,direction)
        local lists={format=config.formats}
        if not lists[key] then return false end
        local old=config[key]
        config[key]=(old-1+direction)%#lists[key]+1
        local file=path and io.open(path..".tmp","wb")
        if not file then config[key]=old;return false end
        local ok=file:write(string.format("format=%d\n",config.format))
        local closed=file:close()
        if not ok or not closed then os.remove(path..".tmp");config[key]=old;return false end
        local previous=io.open(path,"rb")
        if previous then
            previous:close();os.remove(path..".bak")
            if not os.rename(path,path..".bak") then os.remove(path..".tmp");config[key]=old;return false end
        end
        if not os.rename(path..".tmp",path) then
            if previous then os.rename(path..".bak",path) end
            config[key]=old;return false
        end
        os.remove(path..".bak");return true
    end
    function config.dimensions(rect)
        -- Render the complete photo within the current game viewport, rotated
        -- for portrait framing. Never upscale or resize the game for a shot.
        local width,height=rect.width,rect.height
        if (rect.columns<rect.rows)~=(width<height) then width,height=height,width end
        local scale=math.max(1,math.floor(math.min(width/rect.columns,height/rect.rows)))
        return scale*rect.columns,scale*rect.rows
    end
    function config.help(key)
        if key=="format" then
            local output=config.outputs[config.format]
            if output.dng then
                return output.png and "PNG includes the film look. DNG keeps HDR data for Lightroom / Camera Raw."
                    or "DNG keeps HDR data for Lightroom / Camera Raw. No film look or grain is baked in."
            end
            return config.format==1 and "PNG includes the selected film look and ISO grain."
                or "EXR saves linear HDR with no film look or grain. Optics and exposure are retained."
        end
        return "Uses the current game resolution. Aspect ratio and portrait orientation are preserved."
    end
    return config
end
