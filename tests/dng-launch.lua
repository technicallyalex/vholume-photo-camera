local factory=dofile(scripts..'platform.lua')
local host=factory('C:/Photo Camera/Scripts/')
local async,open,execute,rename=ExecuteAsync,io.open,os.execute,os.rename
local worker,missing,failed,reported,renamed
local reads,launches=0,0
ExecuteAsync=function(fn) worker=fn end
io.open=function(path,mode)
    if mode=='rb' then
        assert(path:match('PhotoCameraDng.exe$'))
        reads=reads+1
        if missing then return nil end
    else
        assert(path=='job.result.tmp' and mode=='wb')
    end
    return {close=function() end,write=function(_,text) reported=text end}
end
os.execute=function(command)
    launches=launches+1
    assert(command:find('PhotoCameraDng.exe" 012345',1,true))
    return not failed
end
os.rename=function(a,b)
    assert(a=='job.result.tmp' and b=='job.result')
    renamed=true
end
host.launchDng('job','012345')
assert(worker and reads==0 and launches==0)
worker()
assert(reads==1 and launches==1 and not reported)
missing=true
host.launchDng('job','012345')
worker()
assert(renamed and reported=='ERROR\nDNG converter is missing' and launches==1)
missing,failed,renamed=false,true,false
host.launchDng('job','012345')
worker()
assert(renamed and reported=='ERROR\nCould not launch the DNG converter')
ExecuteAsync=nil
assert(not pcall(host.launchDng,'job','012345'))
failed=false
host.launchDng('job','012345')
assert(launches==4)
ExecuteAsync,io.open,os.execute,os.rename=async,open,execute,rename
print('PASS: converter access on worker, missing helper, launch failure and synchronous fallback.')
