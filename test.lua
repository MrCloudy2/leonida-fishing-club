local files,notifications,now,run={}, {},0,111
local f=assert(io.open('Club/species.txt'))
files['species.txt']=f:read('a'); f:close()
local frame
vh={session=function()return run end,read_file=function(n)return files[n]end,
    write_file=function(n,v) files[n]=v end,on_frame=function(fn)frame=fn end,
    log=function() end, ticks=function()return now end,
    notify=function(t)if not t:find("^First catch!") then table.insert(notifications,t) end end,
    page=function()return {action=function(_,label,fn) claimReward=fn end,clear=function()end,info=function()end}end}
local function loadClub() dofile('Club/main.lua') end
local function tick()
    now=now+300
    frame()
end
local function append(s)
    files['landings.txt']=(files['landings.txt'] or '111\n')..s..'\n'
end
loadClub()
tick()
append('1 C70D3751ADB2F360 0.904648 265458721')
append('2 55583DCC6F7F4F4D 1.31582 265458721')
tick()
assert(notifications[1]:find('14 oz') and notifications[2]:find('1 lb 5 oz'))
loadClub();tick();assert(#notifications==2)
append('3 150551C453EA7AF1 6.50217 2061388351')
tick();assert(files['club.txt']:find('v1 111 3 3 75 2 0'))
append('4 C141C11066A12B8F 6.62348652 2061388351')
append('5 C141C11066A12B8F 6.62348652 2061388351')
tick();assert(files['club.txt']:find('v1 111 5 5 75 2 1'))
assert(notifications[4]:find("6 lb 9 oz"))
append('6 DEADBEEF 1 1')
append('7 55583DCC6F7F4F4D 1.31582 265458721')
tick();assert(files['club.txt']:find('v1 111 7 6 195 3 0'))
append('8 150551C453EA7AF1 4.99 1')
-- Whole ounces shown by the catch screen truncate fractions.
tick();assert(files['club.txt']:find('v1 111 8 7 195 3 0'))
assert(notifications[7]:find('4 lb 15 oz'))
append('9 150551C453EA7AF1 5 1')
tick();assert(files['club.txt']:find('v1 111 9 8 345 1 0'))
run=222;loadClub();tick();assert(#notifications==8)
files['landings.txt']='222\n1 C70D3751ADB2F360 1.38868 265458721\n'
tick();assert(files['club.txt']:find('v1 222 1 9 345 1 1'))
print('Club replay OK')
assert(files['phone.txt']:find('@Competition') and files['phone.txt']:find('@Quests'))
local _,count=files['phone.txt']:gsub('\n>','')
assert(count==35)
vh.native=function(name)
    if name:find('COUNT') then return 120 end
    return 1
end
claimReward()
assert(files['club.txt']:find("claim 222 1 345 120 "))
claimReward()
files['receipt.txt']="111 1 345 120 paid\n"
tick()
assert(files['club.txt']:find("claim 222 1 345 120 "))
files['receipt.txt']="222 1 345 120 paid\n"
tick()
assert(files['club.txt']:find("v1 222 1 9 0 1 1"))
loadClub();tick()
assert(files['club.txt']:find("v1 222 1 9 0 1 1"))
print("Receipt and app tests OK")
files["previous.txt"]="110\n1 55583DCC6F7F4F4D 1.31582 1\n"
files["landings.txt"]="221\n1 C70D3751ADB2F360 1.5 1\n"
files["club.txt"]="v1 221 1 2 75 2 0 - 24\nAtlantic Spanish Mackerel 1 lb 8 oz\n"
loadClub()
assert(files["club.txt"]:find("fish 55583DCC6F7F4F4D 1 21 21"))
assert(files["club.txt"]:find("fish C70D3751ADB2F360 1 24 24"))
claimReward()
files["receipt.txt"]="222 1 75 120 blocked\n"
tick()
assert(files["club.txt"]:find("v1 222 0 2 75 2 0"))
claimReward()
files["receipt.txt"]="222 2 75 120 review\n"
tick()
assert(files["club.txt"]:find("review claim 222 2 75 120"))
loadClub()
claimReward()
assert(files["club.txt"]:find("review claim 222 2 75 120"))
print("Legacy import and ambiguous payment tests OK")
