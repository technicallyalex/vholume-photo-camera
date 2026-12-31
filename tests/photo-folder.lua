local execute,time,loadlib=os.execute,os.time,package.loadlib
local launched={}
local clock=1000
os.time=function() return clock end
os.execute=function() error("Folder action spawned a shell") end
package.loadlib=function(path,name)
    assert(path==fixture.."/PhotoFolder.dll" and name=="luaopen_PhotoFolder")
    return function()
        local request=fixture.."/PhotoFolder.request"
        local file=assert(io.open(request,"rb"))
        launched[#launched+1]=file:read("*a")
        file:close()
        assert(os.remove(request))
    end
end
local function write(path,body) local f=assert(io.open(path,'wb'));f:write(body);f:close() end
local factory=dofile(scripts..'photo_folder.lua')
local photos=factory(fixture.."/");photos.load(fixture)
assert(photos.open()=='OPENING PHOTO FOLDER')
assert(photos.poll()==nil,'Open reported success before the helper acknowledged Explorer')
assert(photos.open()=='WAIT FOR THE FOLDER ACTION')
assert(launched[1]:match('^Open\n[%w+/=]+\n[%w+/=]+$'))
write(fixture..'/VHOLUMEPhotoCamera.output-folder.open-1000-1','OPENED')
assert(photos.poll()=='PHOTO FOLDER OPENED')
assert(photos.open()=='OPENING PHOTO FOLDER')
write(fixture..'/VHOLUMEPhotoCamera.output-folder.open-1000-2','ERROR')
assert(photos.poll()=='COULD NOT OPEN PHOTO FOLDER')
assert(photos.open()=='OPENING PHOTO FOLDER')
clock=1013
assert(photos.poll()=='COULD NOT OPEN PHOTO FOLDER','Unresponsive helper did not time out')
assert(photos.choose()=='CHOOSE A PHOTO FOLDER')
write(fixture..'/VHOLUMEPhotoCamera.output-folder.choose-1013-4','CANCELLED')
assert(photos.poll()=='PHOTO FOLDER UNCHANGED')
local async,open=ExecuteAsync,io.open
local queued
ExecuteAsync=function(fn) assert(not queued);queued=fn end
local gallery=photos.playback()
assert(queued,'Playback should start the worker asynchronously')
queued()
queued=nil
assert(gallery.status=='LOADING PHOTOS' and launched[#launched]:match('^List\n'))
local result=fixture..'/VHOLUMEPhotoCamera.output-folder.list-'..clock..'-'..#launched
write(result,'OK\r\nNewest.png\r\nOlder.jpg\r\n../invalid.png\r\n')
photos.poll()
assert(gallery.index==1 and gallery.files and #gallery.files==2 and gallery.files[1]=='Newest.png')
assert(gallery.preview()==gallery.folder..'Newest.png')
gallery.close()
local empty=photos.playback()
queued()
queued=nil
write(fixture..'/VHOLUMEPhotoCamera.output-folder.list-'..clock..'-'..#launched,'OK\r\n')
photos.poll()
assert(empty.status=='NO PREVIEWABLE PHOTOS')
empty.close()
io.open=function(path,mode)
    if path:find("PhotoFolder.request",1,true) then return open(path,mode) end
end
local before=#launched
photos.preflight()
photos.preflight()
assert(queued and #launched==before,"Folder creation blocked the lift")
queued()
assert(#launched==before+1 and launched[#launched]:match('^Prepare\n[%w+/=]+$'))
assert(not photos.prepare() or #launched>before+1,"Async attempt incorrectly marked the path writable")
ExecuteAsync,io.open=async,open
os.execute,os.time,package.loadlib=execute,time,loadlib
print('PASS: folder actions wait for acknowledgment; error/timeout feedback; duplicate launch blocking; chooser cancellation.')
