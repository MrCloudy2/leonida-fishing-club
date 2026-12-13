-- Read copies of logger data, write test output only to the build directory.
local root='../mod-dev/build-club/'
local function read(p) local f=assert(io.open(p));local t=f:read('a'); f:close();return t end
local files={['guide.txt']=read('Club/guide.txt'),['species.txt']=read('Club/species.txt'),['landings.txt']=read(root..'initial-landings.txt'),
    ['club.txt']=read('../larp-debug/runtime/mods/scripts/Club/club.txt')}
local function noop()end
vh={ticks=function()return 100 end,session=function()return 999 end,read_file=function(n)return files[n]end,
    write_file=function(n,v) files[n]=v end,on_frame=noop,log=noop,
    page=function()return {action=noop,clear=noop,info=noop}end}
dofile('Club/main.lua')
assert(files['club.txt']:find("v1 999 0 11 345 1 1"))
assert(files["club.txt"]:find("cup 3 1 106 83 83"))
assert(files['club.txt']:find("fish 8B19306E7F81E808 3 106 106"))
assert(files['club.txt']:find("fish 55583DCC6F7F4F4D 3 20 37"))
for _,n in ipairs({'phone.txt','logbook.txt'}) do
    local f=assert(io.open(root..n,'w'));f:write(files[n]);f:close()
end
print('Imported all 11 catches and retained $345')
