local factory=dofile(scripts..'capture_settings.lua')
local config=factory();config.load(fixture)
assert(config.format==1)
assert(#config.formats==7)
local expected={{true,false,false},{false,true,false},{true,true,false},{false,false,true},{true,false,true},{false,true,true},{true,true,true}}
for i,flags in ipairs(expected) do
 local o=config.outputs[i]
 assert((o.png==true)==flags[1] and (o.exr==true)==flags[2] and (o.dng==true)==flags[3])
end
local ratios={{3,2},{4,3},{1,1},{16,9},{5,4},{21,9},{65,24}}
local viewports={{3840,2160},{1280,720},{900,1600},{200,100},{15360,8640}}
local count=0
for _,viewport in ipairs(viewports) do
 for _,ratio in ipairs(ratios) do
  for portrait=0,1 do
   local x,y=ratio[1],ratio[2]
   if portrait==1 then x,y=y,x end
   local bw,bh=viewport[1],viewport[2]
   if (x<y)~=(bw<bh) then bw,bh=bh,bw end
   local rect={width=viewport[1],height=viewport[2],columns=x,rows=y}
   local w,h=config.dimensions(rect)
   local scale=math.floor(math.min(bw/x,bh/y))
   assert(w==scale*x and h==scale*y,'Photo exceeds the game resolution or loses usable native pixels')
   assert(w*y==h*x and w>0 and h>0,'Aspect ratio drift')
   config.resolution=7;config.method=2
   local legacyW,legacyH=config.dimensions(rect)
   assert(legacyW==w and legacyH==h,'Legacy preference overrode game resolution')
   count=count+1
  end
 end
end
assert(not config.step('resolution',1) and not config.step('method',1),'Removed resolution controls remain active')
assert(config.step('format',1) and config.format==2)
local reloaded=factory();reloaded.load(fixture);assert(reloaded.format==2)
local file=assert(io.open(fixture..'/VHOLUMEPhotoCamera.capture','wb'))
file:write('format=7\nresolution=7\nmethod=2\n');file:close()
local legacy=factory();legacy.load(fixture)
assert(legacy.format==7 and not legacy.resolution and not legacy.method,'Legacy preset migration changed formats or retained resizing')
assert(legacy.step('format',1) and legacy.format==1)
local saved=assert(io.open(fixture..'/VHOLUMEPhotoCamera.capture','rb'));local body=saved:read('*a');saved:close()
assert(body=='format=1\n','Removed options were persisted again')
local rename=os.rename
os.rename=function()return nil,'injected write failure'end
assert(not legacy.step('format',1) and legacy.format==1,'Failed commit changed format')
os.rename=rename
for _=1,6 do assert(legacy.step('format',1)) end
assert(legacy.format==7)
local allFormats=factory();allFormats.load(fixture);assert(allFormats.format==7)
print('PASS: '..count..' game-resolution/aspect/orientation cases; no scaling presets; legacy settings migration; all format combinations and atomic persistence.')
