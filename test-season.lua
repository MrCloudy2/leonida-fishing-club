local function read(p) local f=assert(io.open(p));local t=f:read('a'); f:close();return t end
local files={['guide.txt']=read('Club/guide.txt'),['species.txt']=read('Club/species.txt'),
    ['club.txt']=[[v1 888 4 16 345 3 0 - 106
Atlantic Spadefish 4 lb 2 oz
idle
serial 0
cup 4 1 66 106 106
fish 8B19306E7F81E808 7 92 106
fish C70D3751ADB2F360 3 16 26
fish 55583DCC6F7F4F4D 3 20 37
fish C141C11066A12B8F 3 66 78
recent Atlantic Spadefish  4 lb 2 oz
recent Common Snook  5 lb 12 oz
recent Common Snook  3 lb 7 oz
]]}
local function noop()end
local time,frame,seq=0,nil,0
local calendar={YEAR=2026,MONTH=11,DAY_OF_MONTH=29,HOURS=11,MINUTES=30}
vh={ticks=function()return time end,session=function()return 999 end,read_file=function(n)return files[n]end,
    write_file=function(n,v) files[n]=v end,on_frame=function(fn)frame=fn end,log=noop,notify=noop,
    native=function(n)return calendar[n:match("GET_CLOCK_(.+)")] end,
    page=function()return {action=noop,clear=noop,info=noop}end}
local function tick()
    time=time+300;frame()
end
local function launch() dofile("Club/main.lua");tick() end
local function selectAction(id)
    files['action.txt']=assert(files['phone.txt']:match("!([%d%-]+ "..id..")|"),id)
    tick()
end
local function catch(k)
    seq=seq+1
    files["landings.txt"]="999\n"..seq.." "..k.." 1.5 0\n"
    tick()
end
local function pending() return tonumber(files['club.txt']:match("^v1 %d+ %d+ %d+ (%d+)")) end
launch()
local body=files["phone.txt"]
assert(body:find("@Overview")==1 and body:find("Not owned") and not body:find("Bluegill"))
assert(body:find("Common Snook") and body:find("Medium saltwater"))
for _,n in ipairs({'phone.txt','logbook.txt'}) do
    local f=assert(io.open((os.getenv('CLUB_TEST_DIR') or '.build')..'/'..n,'w'));f:write(files[n]);f:close()
end
local initial=pending()
selectAction("tier1");tick()
assert(pending()==initial-75 and files['phone.txt']:find("7 days left"))
selectAction("accept")
assert(files["phone.txt"]:find("3d 0h left"))
launch()
assert(files["phone.txt"]:find("ACTIVE"))
local k=assert(files['club.txt']:match('\nmember %d+ %d+ %d+ %d+ (%x+)'))
catch(k)
assert(pending()>=initial-75+125)
selectAction("keep");tick()
assert(files['club.txt']:find('kept '..k..' 24 1'))
catch('00A7CA802D95CF65')
assert(files['phone.txt']:find('Keep illegally'))
selectAction("keep")
assert(files['club.txt']:find("kept 00A7CA802D95CF65 24 0"))
selectAction("accept")
calendar.YEAR,calendar.MONTH,calendar.DAY_OF_MONTH=2027,0,1
tick()
assert(not files['phone.txt']:find("ACTIVE"))
assert(files['phone.txt']:find("4 days left"))
calendar.DAY_OF_MONTH=5;tick()
assert(files['phone.txt']:find("Expired"))
for i=1,4 do catch(k);selectAction('keep') end
catch(k)
assert(not files['phone.txt']:find("Keep illegally"))
selectAction('release')
assert(files['phone.txt']:find("5 OF 6"))
print('Clock rollover, passive and timed quests, licence, cooler and expiry OK')
