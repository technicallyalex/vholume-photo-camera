-- Platform boundary only; camera, capture and queue logic is shared byte-for-byte.
return function(scriptPath)
    local host={}
    function host.ready() return true end
    function host.launchDng(path,encoded)
        local helper=(scriptPath.."../Tools/PhotoCameraDng.exe"):gsub("/","\\")
        assert(not helper:find('[%%!"\r\n]'),"DNG converter path is unsupported")
        local command='start "" /b "'..helper..'" '..encoded
        local function launch()
            -- Even opening the executable for the first time can take a
            -- full frame. Keep the existence check on the same worker.
            local file=io.open(helper,"rb")
            if not file then return false,"DNG converter is missing" end
            file:close()
            if not os.execute(command) then return false,"Could not launch the DNG converter" end
            return true
        end
        if not ExecuteAsync then
            assert(launch())
            return
        end
        -- Only filesystem and process work here. No Unreal object access.
        ExecuteAsync(function()
            local ok,reason=launch()
            if not ok then
                local result=io.open(path..".result.tmp","wb")
                if result then
                    result:write("ERROR\n"..reason)
                    result:close()
                    os.rename(path..".result.tmp",path..".result")
                end
            end
        end)
    end
    return host
end
