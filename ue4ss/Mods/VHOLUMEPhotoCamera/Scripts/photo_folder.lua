return function(scriptPath)
    local photos = {}
    local default, selected, setting, request, prepared
    local sequence = 0
    local function read(path, limit)
        local file = io.open(path,"rb")
        if not file then return end
        local value = file:read(limit+1)
        file:close()
        if value and #value <= limit then return value end
    end
    local function normalize(path)
        if not path or path:find('[%z\r\n"<>|?*]') then return end
        path = path:gsub("\\","/")
        if not (path:match("^[A-Za-z]:/") or path:match("^//[^/]+/[^/]+")) then return end
        if path:sub(3):find(":") then return end
        return path:gsub("/+$","").."/"
    end
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local function base64(value)
        local encoded = {}
        for offset=1,#value,3 do
            local a,b,c = value:byte(offset,offset+2)
            local bits = a*65536+(b or 0)*256+(c or 0)
            encoded[#encoded+1] = alphabet:sub(math.floor(bits/262144)%64+1,math.floor(bits/262144)%64+1)
                ..alphabet:sub(math.floor(bits/4096)%64+1,math.floor(bits/4096)%64+1)
                ..(b and alphabet:sub(math.floor(bits/64)%64+1,math.floor(bits/64)%64+1) or "=")
                ..(c and alphabet:sub(bits%64+1,bits%64+1) or "=")
        end
        return table.concat(encoded)
    end
    -- os.execute creates a console before PowerShell can hide its own window.
    -- The native launcher consumes a complete request without a command shell.
    local launcher
    local function launch(action, result, folder)
        launcher = launcher or package.loadlib(scriptPath.."PhotoFolder.dll","luaopen_PhotoFolder")
        if not launcher then return false end
        local path = scriptPath.."PhotoFolder.request"
        local temp = path.."."..os.time().."-"..math.random(100000,999999)..".tmp"
        local file = io.open(temp,"wb")
        if not file then return false end
        local written = file:write(action,"\n",base64(folder or selected),
            result and ("\n"..base64(result)) or "")
        local closed = file:close()
        if not written or not closed or not os.rename(temp,path) then
            os.remove(temp)
            return false
        end
        local ok = pcall(launcher)
        local remaining = io.open(path,"rb")
        if remaining then
            remaining:close()
            os.remove(path)
            return false
        end
        return ok
    end
    local function persist(path)
        local temp, backup = setting..".tmp",setting..".bak"
        local file = io.open(temp,"wb")
        if not file then return false end
        local written,closed = file:write(path),file:close()
        if not written or not closed then os.remove(temp); return false end
        local previous = io.open(setting,"rb")
        if previous then
            previous:close()
            os.remove(backup)
            if not os.rename(setting,backup) then os.remove(temp); return false end
        end
        if not os.rename(temp,setting) then
            if previous then os.rename(backup,setting) end
            os.remove(temp)
            return false
        end
        os.remove(backup)
        selected = path
        prepared = nil
        return true
    end
    function photos.load(saved)
        if setting then return end
        saved = saved:gsub("[/\\]+$","")
        default = assert(normalize(saved.."/Screenshots/Windows"))
        setting = saved.."/VHOLUMEPhotoCamera.output-folder"
        selected = normalize(read(setting,32768) or read(setting..".bak",32768)) or default
    end
    function photos.directory() return assert(selected,"Photo folder has not loaded") end
    function photos.caption()
        local path = photos.directory():gsub("/+$","")
        local leaf = path:match("([^/]+)$") or path
        local limit = utf8.offset(leaf,21)
        return limit and leaf:sub(1,limit-1).."…" or leaf
    end
    function photos.playback()
        local page={folder=photos.directory(),index=1,status="LOADING PHOTOS"}
        local cursor,selectedIndex
        function page.close()
            if cursor then os.remove(cursor) end
            page.closed=true
        end
        function page.preview()
            local file=page.files and page.files[page.index]
            if not file then return end
            local key=page.keys[page.index]
            if not key then return page.folder..file end
            local path=setting:match("^(.*)/").."/VHOLUMEPhotoCamera.previews/"..key..".jpg"
            local ready=io.open(path,"rb")
            if selectedIndex~=page.index then
                local worker=io.open(cursor,"rb")
                if worker then
                    worker:close()
                    local handle=io.open(cursor,"wb")
                    if handle then handle:write(tostring(page.index));handle:close() end
                elseif not ready then
                    return false
                end
                selectedIndex=page.index
            end
            if ready then ready:close();return path end
            local failed=io.open(cursor..".bad"..(page.index-1),"rb")
            if failed then failed:close();return false end
            local worker=io.open(cursor,"rb")
            if worker then worker:close() else return false end
        end
        if request then page.status="WAIT FOR THE FOLDER ACTION";return page end
        sequence=sequence+1
        local result=setting..".list-"..os.time().."-"..sequence
        cursor=result..".cursor"
        local handle=io.open(cursor,"wb")
        if handle then handle:write("1");handle:close() end
        local folder=selected
        request={path=result,kind="list",started=os.time(),page=page}
        local function startWorker()
            if not launch("List",result,folder) then
                local file=io.open(result,"wb")
                if file then file:write("ERROR");file:close() end
            end
        end
        if not ExecuteAsync or not pcall(ExecuteAsync,startWorker) then startWorker() end
        return page
    end
    function photos.choose()
        if request then return "WAIT FOR THE FOLDER ACTION" end
        sequence = sequence+1
        local result = setting..".choose-"..os.time().."-"..sequence
        os.remove(result)
        if not launch("Choose",result) then return "COULD NOT OPEN FOLDER CHOOSER" end
        request = {path=result,kind="choose",started=os.time()}
        return "CHOOSE A PHOTO FOLDER"
    end
    function photos.poll()
        if not request then return end
        local pending=request
        local result = read(pending.path,pending.kind=="list" and 8388608 or 32780)
        if pending.kind=="list" then
            if not result and os.time()-pending.started<15 then return end
            request=nil
            os.remove(pending.path)
            local page=pending.page
            if page.closed then return end
            if not result or not result:match("^OK[\r\n]") then
                page.status="COULD NOT READ PHOTO FOLDER"
                page.close()
                return
            end
            page.files,page.keys={},{}
            for line in result:gmatch("[^\r\n]+") do
                local key,name=line:match("^([A-F0-9]+)\t(.+)$")
                name=name or line
                if name~="OK" and not name:find("[/\\:%z]") then
                    page.files[#page.files+1]=name
                    if key and #key==64 then page.keys[#page.files]=key end
                end
            end
            page.status=#page.files==0 and "NO PHOTOS IN THIS FOLDER" or nil
            return
        end
        if not result then
            if pending.kind=="open" and os.time()-pending.started>=12 then
                request=nil
                return "COULD NOT OPEN PHOTO FOLDER"
            end
            return
        end
        os.remove(pending.path)
        request = nil
        if pending.kind=="open" then
            return result=="OPENED" and "PHOTO FOLDER OPENED" or "COULD NOT OPEN PHOTO FOLDER"
        end
        if result == "CANCELLED" then return "PHOTO FOLDER UNCHANGED" end
        local path = normalize(result:match("^OK\n(.+)$"))
        if not path then return "COULD NOT USE PHOTO FOLDER" end
        local probe = path..".photo-camera-write-"..os.time().."-"..sequence..".tmp"
        local file = io.open(probe,"wb")
        if not file then return "GAME CANNOT WRITE TO THAT PHOTO FOLDER" end
        local written, closed = file:write(""), file:close()
        os.remove(probe)
        if not written or not closed then return "PHOTO FOLDER IS NOT WRITABLE" end
        return persist(path) and "PHOTO FOLDER UPDATED" or "COULD NOT SAVE PHOTO FOLDER"
    end
    function photos.reset()
        if request then return "WAIT FOR THE FOLDER ACTION" end
        return persist(default) and "DEFAULT PHOTO FOLDER RESTORED" or "COULD NOT SAVE PHOTO FOLDER"
    end
    local function probeFolder()
        if prepared == selected then return true end
        -- Existing folders don't need a synchronous PowerShell startup.
        -- Probe once per destination. The helper can create a missing folder.
        local probe=selected..".vh-write-"..os.time().."-"..math.random(100000,999999)..".tmp"
        local prior=io.open(probe,"rb")
        if prior then prior:close() else
            local file=io.open(probe,"ab")
            if file then
                local empty=file:seek("end")==0
                local written=empty and file:write("0")
                local closed=file:close()
                if empty and os.remove(probe) and written and closed then
                    prepared=selected
                    return true
                end
            end
        end
    end
    local attempted
    function photos.preflight()
        -- The first Windows screenshot directory may not exist. Start
        -- creating it during the lift. Only a path snapshot crosses to
        -- the worker. The shutter still verifies the current destination.
        if not ExecuteAsync or not selected or attempted==selected then return end
        local folder=selected
        attempted=selected
        if not probeFolder() then pcall(ExecuteAsync,function() launch("Prepare",nil,folder) end) end
    end
    function photos.prepare()
        if probeFolder() then return true end
        if not launch("Prepare") then return false end
        prepared = selected
        return true
    end
    function photos.open()
        if request then return "WAIT FOR THE FOLDER ACTION" end
        sequence=sequence+1
        local result=setting..".open-"..os.time().."-"..sequence
        os.remove(result)
        if not launch("Open",result) then return "COULD NOT OPEN PHOTO FOLDER" end
        request={path=result,kind="open",started=os.time()}
        return "OPENING PHOTO FOLDER"
    end
    return photos
end
