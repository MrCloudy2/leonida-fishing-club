-- Persistent, catch-and-release club. Progress belongs to this mod installation.
local trip=rawget(vh,"club_trip")
local fish = {}
for key,name in assert(vh.read_file("species.txt")):gmatch("(%x+) ([^\r\n]+)") do
    fish[key] = name
end
local jobs = {
    {"First Cast", "Land 3 fish", 3, 75},
    {"Mixed Bag", "Land 2 different species", 2, 120},
    {"Heavy Lifter", "Land a fish of at least 5 lb", 1, 150}
}
local run = tostring(vh.session())
local old = vh.read_file("club.txt")
-- Shared ledger (E02e). Once shop-anchor.txt exists every club.txt write goes through
-- ledger.lua, and only for a verified save owner. Without one the Club stops writing and asks
-- for review, so a fallback can never overwrite the managed ledger. ViceHook 0.9.0 offers no
-- owner, stow or mission evidence; tests inject vh.club_evidence. Without it nothing changes.
local ANCHOR="shop-anchor.txt"
local evidence=rawget(vh,"club_evidence")
local shop,ledger,cat,store,view,review
local function proof(name,...)
    local fn=type(evidence)=="table" and rawget(evidence,name)
    if type(fn)~="function" then return nil end
    local ok,v=pcall(fn,...)
    if ok then return v end
end
local function identity()
    local id=proof("identity")
    if type(id)=="table" and id.verified==true and type(id.owner)=="string" then
        return {owner=id.owner,session=run,verified=true}
    end
end
local function modules()
    if ledger then return true end
    local function get(name,...)
        local text=vh.read_file(name)
        local fn=text and load(text,"="..name,"t")
        if not fn then return nil end
        local ok,m=pcall(fn,...)
        return ok and type(m)=="table" and m or nil
    end
    shop=get("shop.lua")
    ledger=shop and get("ledger.lua",shop)
    cat=ledger and shop.parse_catalogue(vh.read_file("species.txt") or "",vh.read_file("guide.txt") or "")
    if not cat then ledger=nil return false end
    if trip then
        trip.configure(cat)
        trip.lines=function() return view and view.club or {} end
    end
    store=ledger.vh(vh)
    return true
end
local function open(id)
    local v,why=ledger.load(store,cat,id)
    if v and not v.locked then return v end
    return nil,v and v.locked or why
end
-- A shop block means a managed file even when its anchor is gone: never fall back over it.
local HOLD="club-hold.txt"
local function managedFiles()
    local text=vh.read_file("club.txt")
    return vh.read_file(ANCHOR)~=nil or (text and (text:find("\nshop rev ",1,true) or text:find("^shop ")))~=nil
end
-- The save owner changed in this session. Its landings are never credited to anyone.
local function halt(why)
    if not review then
        review=why
        pcall(vh.write_file,HOLD,"hold "..run.."\n")
        vh.log("Club ledger review",why)
        vh.notify("Club needs review: "..why)
    end
end
if vh.read_file(HOLD)=="hold "..run.."\n" and managedFiles() then
    review="Club save owner changed this session"
elseif vh.read_file(ANCHOR) then
    local id=identity()
    if not id then halt("Club save owner unknown")
    elseif not modules() then review="Club ledger files missing"
    else
        local loaded,why=open(id)
        view=loaded
        if view then old=view.text
        elseif why=="wrong owner" then halt(why)
        else review=why end
    end
elseif managedFiles() then
    review="Club ledger anchor missing"
end
local last,seq,total,pending,stage,progress,first,best,lastCatch =
    "0",0,0,0,1,0,"-",0,"None yet"
if old then
    local r,s,n,p,j,c,k,b,l = old:match("^v1 (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%S+) (%d+)\n([^\n]+)")
    assert(r and jobs[tonumber(j)] and tonumber(c)<jobs[tonumber(j)][3], "Invalid club.txt. Restore backup before continuing.")
    last,seq,total,pending,stage,progress,first,best,lastCatch =
        r,tonumber(s),tonumber(n),tonumber(p),tonumber(j),tonumber(c),k,tonumber(b),l
end
local function weight(oz)
    if oz<16 then return oz.." oz" end
    return (oz//16).." lb "..(oz%16).." oz"
end
local records,history={},{}
local claim,serial="idle",0
local guide={}
for k,t,p,spot,lure in (vh.read_file("guide.txt") or ""):gmatch("(%x+)|(%d+)|(%d+)|([^|\n]+)|([^\r\n]+)") do
    guide[k]={tier=tonumber(t),price=tonumber(p),spot=spot,lure=lure}
end
-- Licences are paid from the unclaimed Club ledger. No cash debit native.
local licences={{"Shore",100,75},{"Coastal",250,200},{"Offshore",500,450}}
local level,expiry,deadline,rotation,target=0,0,0,0,"-"
local cooler,offer={},nil
local capacity=6
local upgrades={[6]={9,100},[9]={12,200}}
local minute,revision=nil,0
local function clock()
    if not vh.native then return end
    local function get(name) return vh.native("CLOCK::GET_CLOCK_"..name) end
    local y,m,d,h,n=get("YEAR"),get("MONTH"),get("DAY_OF_MONTH"),get("HOURS"),get("MINUTES")
    if not (y and m and d and h and n) or y<1 or m<0 or m>11 or d<1 or d>31 or h<0 or h>23 or n<0 or n>59 then return end
    -- Gregorian days since a March epoch. The game month is zero-based.
    m=m+1
    if m<3 then y=y-1; m=m+12 end
    return (365*y+y//4-y//100+y//400+(153*(m-3)+2)//5+d)*1440+h*60+n
end
local function legalTier()
    return minute and expiry>minute and level or 0
end
local function keepBlock()
    if not offer or vh.ticks()>=offer.untilTick then return "No recent catch" end
    if not minute then return "Checking licence" end
    local tier=guide[offer.key].tier
    if legalTier()<tier then return "Buy "..licences[tier][1].." licence to keep this fish" end
    if #cooler>=capacity then return "Cooler full" end
    if view then
        if view.state.session~=run then return "Settle the wallet claim first" end
        if proof("mission")~=false then return "Not during a mission" end
        if type(proof("stow",offer.landing))~="table" then return "Stow not verified" end
    end
end
local function licenceText()
    if level>0 and not minute then return "Checking expiry" end
    if legalTier()>0 then
        local days=(expiry-minute+1439)//1440
        return licences[level][1].." owned  /  "..days..(days==1 and " day left" or " days left")
    end
    if total*10<licences[1][2] then return "Not eligible  /  100 XP needed" end
    return level>0 and "Expired  /  renew" or "Not owned"
end
local function restore()
    if not old then return end
    local t,e,d,r,k=old:match("\nmember (%d+) (%d+) (%d+) (%d+) (%S+)")
    if t then
        level,expiry,deadline,rotation,target=tonumber(t),tonumber(e),tonumber(d),tonumber(r),k
        assert(level<=#licences and (target=="-" or fish[target]),"Invalid membership")
    end
    local slots=tonumber(old:match("\ncapacity (%d+)"))
    if slots==9 or slots==12 then capacity=slots end
    for key,oz,permit in old:gmatch("\nkept (%x+) (%d+) (%d+)") do
        cooler[#cooler+1]={key=key,oz=tonumber(oz),legal=permit=="1"}
    end
    for key,order in old:gmatch("\norder (%x+) (%d+)") do
        if records[key] then records[key].order=tonumber(order) end
    end
    -- Upgrade older installations using the two archived sessions where available.
    local seed=vh.read_file("previous.txt") or ""
    if seed:match("^(%d+)\n")~=last then
        local n=0
        for key in seed:gmatch("\n%d+ (%x+) %S+ %d+") do
            if records[key] then
                n=n+1
                records[key].seed=n
            end
        end
    end
    for i,line in ipairs(history) do
        for key,r in pairs(records) do
            local prefix=(fish[key] or "").."  "
            if not r.order and line:sub(1,#prefix)==prefix then r.order=total-i+1 end
        end
    end
end

-- Five-fish cup. Only the heaviest fish per round scores.
local round,entered,leader,previous,record=1,0,0,0,0
local function remember(key,oz)
    entered=entered+1
    leader=math.max(leader,oz)
    if entered==5 then
        round,entered,previous,record,leader=round+1,0,leader,math.max(record,leader),0
    end
    local rec=records[key] or {count=0,biggest=0}
    rec.count=rec.count+1
    rec.latest=oz
    rec.biggest=math.max(rec.biggest,oz)
    records[key]=rec
    table.insert(history,1,fish[key].."  "..weight(oz))
    history[11]=nil
end
if old then
    local saved,num=old:match("^[^\n]+\n[^\n]+\n([^\n]+)\nserial (%d+)\n")
    if saved then
        claim,serial=saved,tonumber(num)
        local a,b,c,d,e=old:match("\ncup (%d+) (%d+) (%d+) (%d+) (%d+)")
        if a then round,entered,leader,previous,record=tonumber(a),tonumber(b),tonumber(c),tonumber(d),tonumber(e) end
        for k,n,l,b in old:gmatch("\nfish (%x+) (%d+) (%d+) (%d+)") do
            records[k]={count=tonumber(n),latest=tonumber(l),biggest=tonumber(b)}
        end
        for line in old:gmatch("\nrecent ([^\n]+)") do history[#history+1]=line end
    else
        -- Carry older results over when the new process has replaced the rolling journal.
        local function import(journal,limit)
            for id,k,v in journal:gmatch("\n(%d+) (%x+) (%S+) %d+") do
                if tonumber(id)<=limit and fish[k] and tonumber(v) then remember(k,math.floor(tonumber(v)*16)) end
            end
        end
        local seed=vh.read_file("previous.txt") or ""
        local prior=seed:match("^(%d+)\n")
        if prior and prior~=last then import(seed,32) end
        local journal=vh.read_file("landings.txt") or ""
        if journal:match("^(%d+)\n")==last then import(journal,seq) end
    end
end
restore()
for _,r in pairs(records) do r.order=r.order or r.seed or 0 end
if last~=run then seq=0 end
local adopt,hold,enrol,transact,display
-- LOOP1 trip: every sale pays story cash through the same one-claim wallet bridge.
local request,payoutDue
local function clubLines()
    local lines={string.format("v1 %s %d %d %d %d %d %s %d",run,seq,total,pending,stage,progress,first,best),
        lastCatch,claim,"serial "..serial,
        string.format("cup %d %d %d %d %d",round,entered,leader,previous,record)}
    lines[#lines+1]=string.format("member %d %d %d %d %s",level,expiry,deadline,rotation,target)
    lines[#lines+1]="capacity "..capacity
    for _,entry in ipairs(cooler) do
        lines[#lines+1]=string.format("kept %s %d %d",entry.key,entry.oz,entry.legal and 1 or 0)
    end
    local order={}
    for k in pairs(records) do order[#order+1]=k end
    table.sort(order)
    for _,k in ipairs(order) do
        local r=records[k]
        lines[#lines+1]="order "..k.." "..(r.order or 0)
        lines[#lines+1]=string.format("fish %s %d %d %d",k,r.count,r.latest,r.biggest)
    end
    for _,v in ipairs(history) do lines[#lines+1]="recent "..v end
    -- Trip lead and LOOP2 career lines stay last, carried over from the committed revision.
    if trip then trip.copyLead(view,lines) end
    return lines
end
local function save()
    if review then return end
    local lines=clubLines()
    if not view then
        -- Another writer or a delayed import may have linked the file since start.
        if managedFiles() then review="Club ledger appeared; legacy save stopped" return end
        return vh.write_file("club.txt",table.concat(lines,"\n").."\n")
    end
    if table.concat(lines,"\n")==table.concat(view.club,"\n") then return end
    local v,why=ledger.save(store,cat,view,lines)
    if not v then return hold(why,lines) end
    adopt(v)
end
-- Shop-owned fields always come from the committed revision.
adopt=function(v)
    view=v
    local s=v.state
    total,pending,claim,level,expiry,capacity=s.total,s.pending,s.claim,s.level,s.expiry,s.capacity
    serial=tonumber(v.club[4]:match("^serial (%d+)$"))
    cooler={}
    local i=0
    for _,line in ipairs(v.club) do
        local key,oz,flag=line:match("^kept (%x+) (%d+) ([01])$")
        if key then
            i=i+1
            local e=s.cooler[i]
            cooler[i]={key=key,oz=tonumber(oz),legal=flag=="1",id=e.id,sellable=e.legal}
        end
    end
    -- A claim from the previous session has settled: close that session now.
    if s.session~=run and claim=="idle" then
        local id=identity()
        local n,why=id and id.owner==v.owner and open(id)
        if n then return adopt(n) end
        review=why or "Club save owner unknown"
    end
end
-- A failed or unconfirmed write. Continue only if the files show exactly what was meant.
hold=function(why,lines)
    local id=identity()
    local v=id and id.owner==view.owner and open(id)
    if v and lines and table.concat(v.club,"\n")==table.concat(lines,"\n") then return adopt(v) end
    review=tostring(why)
    vh.log("Club ledger review",review)
    vh.notify("Club needs review: "..review)
end
-- Explicit, verified, one-time import of the current club.txt.
-- The link offer names the owner it was shown to; a changed owner makes it stale.
enrol=function(expected)
    local id=identity()
    if view or review or claim~="idle" or not modules() then return end
    if not id or id.owner~=expected then return vh.notify("Club ledger not linked: owner changed") end
    save()
    if review then return end
    local v,why=ledger.import(store,cat,id)
    if v then
        adopt(v)
        return vh.notify("Club ledger linked to this save")
    end
    if tostring(why):match("^uncertain") then review=why end
    vh.notify("Club ledger not linked: "..tostring(why))
end
-- Pass, upgrade, keep and discard through the ledger. Refusals change nothing.
transact=function(req)
    local id=identity()
    if not id or id.owner~=view.owner then return halt("Club save owner changed") end
    if req.kind~="discard" and proof("mission")~=false then return vh.notify("Not during a mission") end
    local v,why
    if req.kind=="discard" then
        v,why=ledger.discard(store,cat,view,req.id)
    elseif req.kind=="keep" then
        local c=req.offer
        local catch={session=run,landing=c.landing,key=c.key,oz=c.oz}
        local ctx={owner=view.owner,session=run,minute=minute,area=proof("area",c.landing)}
        v,why=ledger.keep(store,cat,view,catch,ctx,proof("stow",c.landing))
        if v then offer=nil end
    else
        local ctx={owner=view.owner,session=run,tick=vh.ticks(),minute=minute,channel="app"}
        local q
        q,why=ledger.quote(view,cat,ctx,req)
        if q then v,why=ledger.confirm(store,cat,view,q,ctx) end
    end
    if v then return adopt(v) end
    if view.locked or tostring(why):match("^uncertain") then return hold(why) end
    vh.notify("Not saved: "..tostring(why))
end
-- Supplier counter (E02f). Opt-in: only a host that installs vh.club_counter in this Lua state
-- enables it, and only on a managed ledger. Without it nothing changes. The host supplies the
-- configured counter location, the measured player position, controller edge events and its
-- own eligibility, and may show the view. The E02c controller proposes; this Club's view is the
-- only writer, and it re-checks everything and re-confirms the original quote at commit.
local binding=rawget(vh,"club_counter")
local supplier
local trial=rawget(vh,"club_fixture")==true
local counterMod,desk,deskAt,deskText,dot
-- N05: the walk-up supplier picks its counter from the location registry. desk is then the
-- registry's Desk (one counter for the live site and generation); reg is the registry.
local reg
local function module(name)
    local text=vh.read_file(name)
    local fn=text and load(text,"="..name,"t")
    local ok,m=false,nil
    if fn then ok,m=pcall(fn) end
    if not ok or m==nil then error(name.." unavailable") end
    return m
end
-- The catalogue, Key Lento's host position, then the private measured overrides (locations.txt,
-- "locations v1"). A file with any error is ignored whole: no site is half measured.
local function locations(at)
    local R,M=module("registry.lua"),module("markers.lua")
    local function baseline()
        local registry=R.new(module("sites.lua"))
        if not registry:adopt_host("key_lento",at) then error("Key Lento position refused") end
        return registry
    end
    local r=baseline()
    local text=vh.read_file("locations.txt")
    if text then
        local list,errors=R.parse_overrides(text)
        if #errors>0 then vh.log("locations.txt ignored",errors[1])
        else
            local applied=r:apply(list)
            if #r.errors>0 then
                vh.log("locations.txt ignored",r.errors[1])
                r=baseline()
            else vh.log("Locations",applied,"site override(s)") end
        end
    end
    for _,e in ipairs(r.errors) do vh.log("Location error",e) end
    local adapter=M.vh(vh)
    -- N05 live: the fishing style draws on the minimap only; the objective dot shows on both maps.
    local marks=adapter and M.new(adapter,{style="objective",session=vh.session and vh.session()})

    local glue=module("sitehooks.lua")(vh,r,marks)
    return {reg=r,glue=glue,marks=marks,destinations=trip and trip.markers,points=function() return M.wanted(r) end,cap=shop.supplier.radius}
end
local function host(name,...)
    local fn=type(binding)=="table" and rawget(binding,name)
    if type(fn)~="function" then return nil end
    local ok,a,b=pcall(fn,...)
    if ok then return a,b end
end
local function finite(v) return type(v)=="number" and v>-1e7 and v<1e7 end
-- Host values are read once with rawget into a plain table. Anything else counts as absent.
local function point(p,verified)
    if type(p)~="table" then return nil end
    local x,y,z=rawget(p,"x"),rawget(p,"y"),rawget(p,"z")
    if finite(x) and finite(y) and finite(z) and (not verified or rawget(p,"verified")==true) then
        return {x=x+0.0,y=y+0.0,z=z+0.0,verified=verified or nil}
    end
end
-- The player's position, measured now. Only an explicitly verified reading counts.
local function measured() return point(host("position"),true) end
local KEYS={up=true,down=true,accept=true,back=true,use=true,pick=true,talk=true}
local function inputs()
    local raw,out=host("inputs"),{}
    if type(raw)~="table" then return out end
    pcall(function()
        for i=1,math.min(rawlen(raw),8) do
            local e=rawget(raw,i)
            if type(e)=="table" then
                local key,down,id=rawget(e,"key"),rawget(e,"down"),rawget(e,"id")
                if KEYS[key] and (down==nil or type(down)=="boolean")
                    and (id==nil or type(id)=="string" and #id<=80) then
                    out[#out+1]={key=key,down=down,id=id}
                end
            end
        end
    end)
    return out
end
local function eligibility()
    local ok,why=host("eligible")
    return ok==true,type(why)=="string" and why or nil
end
local function counterTick()
    local t=vh.ticks()
    return type(t)=="number" and math.tointeger(t) or nil
end
-- The game clock read again at commit. Only a reading that continues the Club's last good one
-- counts: a failing, unknown, non-integer, backwards or jumping clock gives nil.
local CLOCK_JUMP=60   -- game minutes; the Club's own reading is at most 250 ms old
local function commitMinute()
    local ok,now=pcall(clock)
    if not ok or math.type(now)~="integer" or math.type(minute)~="integer" then return nil end
    if now<minute or now-minute>CLOCK_JUMP then return nil end
    return now
end
-- The receipt this commit should leave, as stored text.
local function receiptText(r)
    if type(r)~="table" or type(r.items)~="table" then return nil end
    return table.concat({tostring(r.id),tostring(r.quote),tostring(r.kind),tostring(r.credit),
        tostring(r.debit),table.concat(r.items,",")}," ")
end
local function holds(state,r)
    local want=receiptText(r)
    for _,x in ipairs(state and state.receipts or {}) do
        if receiptText(x)==want then return true end
    end
    return false
end
-- One commit effect from the controller. Returns the stored ledger for an exact durable result,
-- "refused" when nothing was written, or nil while the outcome is unknown (never retried).
local function counterCommit(e)
    if review or not view or view.locked or view.readonly or type(e)~="table" or e.kind~="commit" then
        return "refused"
    end
    local id=identity()
    if not id or id.owner~=view.owner then halt("Club save owner changed") return "refused" end
    -- The controller's proposal is never stored. Only its exact base and original quote count.
    if shop.encode(view.state)~=e.base or claim~="idle" or view.state.claim~="idle" then return "refused" end
    if proof("mission")~=false then return "refused" end
    local ok=eligibility()
    if not ok then return "refused" end
    local tick,at=counterTick(),measured()
    if not tick or not at then return "refused" end
    -- A pass term starts at the game minute measured now, never at a cached one.
    local now=commitMinute()
    if not now and type(e.quote)=="table" and e.quote.kind=="pass" then return "refused" end
    local proximity
    if reg then
        -- N05: the commit's recorded site and generation, once, then the live site check.
        local stamp,why=desk:authorize(e)
        if stamp then proximity,why=reg:proximity(stamp,at,shop.supplier.id,run,tick) end
        if not proximity then vh.log("Counter refused",tostring(why)) return "refused" end
    else
        local dx,dy,dz=at.x-deskAt.x,at.y-deskAt.y,at.z-deskAt.z
        proximity={supplier=shop.supplier.id,session=run,tick=tick,metres=math.sqrt(dx*dx+dy*dy+dz*dz),verified=true}
    end
    local ctx={owner=view.owner,session=run,tick=tick,minute=now,channel="shop",proximity=proximity}
    local v,why=ledger.confirm(store,cat,view,e.quote,ctx)
    if v then
        adopt(v)
        -- LOOP2: an order bonus or a funded purchase changes the stored balance from the
        -- counter's proposal. The sale is durable either way, so the payout follows.
        if trip and trip.cash then payoutDue=true end
        vh.log("Counter",tostring(e.receipt and e.receipt.id),"revision",v.revision)
        if holds(v.state,e.receipt) and shop.encode(v.state)==shop.encode(e.state) then return v.state end
        return nil   -- durable, but not the exact proposal: the controller judges the ledger
    end
    if not (view.locked or tostring(why):match("^uncertain") or why=="stale snapshot") then
        vh.log("Counter refused",tostring(why))
        return "refused"
    end
    -- The write may have landed. Read back once: continue only on the exact receipt.
    local n=id.owner==view.owner and open(id)
    local c=reg and desk:pending() or (not reg and desk)
    if n and holds(n.state,e.receipt) and c and c.pending and c:judge(n.state,c.pending)=="committed" then
        adopt(n)
        return shop.encode(n.state)==shop.encode(e.state) and n.state or nil
    end
    hold(why)
    -- Nothing of ours was written before a stale check. Anything else stays unknown.
    if why=="stale snapshot" then return "refused" end
end
-- Every frame while bound. Closed and inert without a managed, idle, unreviewed ledger.
local function counterFrame()
    if not desk then
        if not view or review or not modules() then return end
        if not binding then
            local at=point(rawget(vh,"club_supplier"))
            if not at then return end
            local place=locations(at)
            reg=place.reg
            local init=assert(load(assert(vh.read_file("supplier.lua")),"=supplier.lua","t"))()
            supplier=init(place,trial)
            binding=supplier
        end
        deskAt=point(host("location"))
        if not deskAt then return end
        if not counterMod then
            local text=vh.read_file("counter.lua")
            local fn=text and load(text,"=counter.lua","t")
            local ok,m=false,nil
            if fn then ok,m=pcall(fn) end
            if not ok or type(m)~="table" then error("Counter unavailable") end
            counterMod=m
        end
        -- N04: the walk-up supplier shows the tabbed storefront. A custom host keeps the flat list.
        if reg then
            desk=module("desk.lua").new{registry=reg,counter=counterMod,shop=shop,catalogue=cat,tabs=true}
        else desk=counterMod.new{shop=shop,catalogue=cat,counter=deskAt} end
        -- QUEST02: Dot's first delivery rides on the supplier only. Without quest files, none.
        if not trip and supplier and vh.read_file("dot.lua") and vh.read_file("quest.lua") then
            local init=assert(load(vh.read_file("dot.lua"),"=dot.lua","t"))()
            dot=init{shop=shop,cat=cat,trial=trial,session=run,view=function() return not review and view or nil end,
                owner=function() local id=identity() return id and id.owner end,
                mission=function() return proof("mission") end,minute=function() return minute end,
                changed=function() display() end}
        end
    end
    -- The owner is checked on every frame the counter runs, not only on the Club's 250 ms poll.
    -- Any unknown or foreign reading holds the session, exactly as the poll would.
    local id=identity()
    if view and not review and (not id or id.owner~=view.owner) then
        halt("Club save owner changed")
        display()
    end
    -- Without a usable ledger the counter stays closed, but still sees the last adopted state so
    -- an unsettled commit is judged against the ledger instead of being forgotten.
    local usable=view and not review and not view.locked and not view.readonly
    if supplier then supplier.frame(usable) end
    if trip then
        trip.buyer(reg.active)
        if usable then
            local choice=trip.choice(offer,reg.active)
            if choice then
                choice()
                display()
            end
        end
    end
    local ok,why=eligibility()
    local env={tick=counterTick(),minute=minute,owner=id and id.owner,session=run,
        state=view and view.state,position=measured(),mission=proof("mission"),
        eligible=usable and ok,why=usable and why or "Club needs review"}
    local events=inputs()
    local talk
    local screen=reg and desk:screen() or desk.screen
    -- Dot lives at Key Lento only.
    local dock=not reg or reg.active=="key_lento"
    if dot then talk,events=dot.route(events,screen=="closed" and dock) end
    local shown,effects
    if reg then
        shown,effects=desk:frame(env,events)
        shown=shown or {screen="closed",title="Club tackle counter",info={},rows={},notice=desk.notice}
    else shown,effects=desk:step(env,events) end   -- closed unless usable; keys still tracked
    for _,e in ipairs(effects) do
        local stored=counterCommit(e)
        if stored=="refused" then desk:acknowledge(e.token,nil)
        elseif stored then desk:acknowledge(e.token,stored); payoutDue=trip~=nil and trip.cash==true end
        display()
        local c=reg and desk.desk or desk
        if c and (c.screen=="pending" or c.screen=="result") then
            shown=c:render(env,nil)
            if reg then shown.title=desk.bound and desk.bound.name or shown.title end
        end
    end
    if dot then
        local at=measured()
        local near
        if reg then near=dock and at~=nil and reg:current()~=nil
        else near=at and deskAt and ((at.x-deskAt.x)^2+(at.y-deskAt.y)^2+(at.z-deskAt.z)^2)<=shop.supplier.radius^2 end
        local ped=vh.native("PLAYER::PLAYER_PED_ID")
        local phone=ped and vh.native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK",ped,false)
        if type(phone)~="boolean" then phone=nil end
        dot.frame(talk,near and (reg and desk:screen() or desk.screen)=="closed",phone)
        shown=dot.paint(shown)
    end
    if supplier then return supplier.paint(shown) end
    local text=counterMod.text(shown)
    if text~=deskText then
        deskText=text
        host("show",shown,text)
    end
end
local keys={}
for key in pairs(fish) do keys[#keys+1]=key end
table.sort(keys,function(a,b)return fish[a]<fish[b] end)
local actions={}
local function nextTarget()
    local unlocked={}
    for _,k in ipairs(keys) do
        if records[k] and guide[k] then unlocked[#unlocked+1]=k end
    end
    if #unlocked>0 then return unlocked[rotation%#unlocked+1] end
end
local function publish()
    local job=jobs[stage]
    local body={"@Overview"}
    local function add(line) body[#body+1]=line end
    local function score(v) return v>0 and weight(v) or "No entry" end
    revision=revision+1
    local ticket=run.."-"..vh.ticks().."-"..revision
    actions={}
    -- hidden: register the action only and return its id, for rows that carry their own
    -- selectable targets (the phone's full-screen map spots).
    local function button(id,text,fn,instant,hidden)
        actions[ticket.." "..id]=fn
        if hidden then return ticket.." "..id end
        add((instant and "!+" or "!")..ticket.." "..id.."|"..text)
    end
    if trip and view and not review then
        local function change(op)
            local v,why=ledger.practice(store,cat,view,op)
            if v then
                adopt(v)
                vh.log("Trip",op.kind,op.op or (op.legal==nil and "" or op.legal and "legal" or "off-book"),
                    op.track or op.item or op.id or (op.catch and op.catch.key) or "",tostring(why),"revision",v.revision,"pending",pending)
                if op.kind=="career" then
                    vh.notify(op.op=="accept" and "Order accepted" or tostring(why):match("^refuse") and "Order refused: the next offer waits"
                        or op.op=="skip" and "New offer ready"
                        or op.op=="abandon" and "Order abandoned" or op.op=="cancel" and "Saving stopped"
                        or tostring(why):match("^bought") and "Bought"
                        or tostring(why):match("^reserve") and "Purchase reserved" or "Done")
                    payoutDue=true
                elseif op.kind=="discard" then vh.notify("Fish thrown out")
                end
                return true
            elseif view.locked or why=="stale snapshot" or tostring(why):match("^uncertain") then hold(why)
            else vh.notify(tostring(why)) end
        end
        trip.phone(view,offer,minute,add,button,change,function() offer=nil end,request)
        vh.write_file("phone.txt",table.concat(body,"\n").."\n")
        vh.write_file("logbook.txt",trip.logbook and trip.logbook(records,level)
            or #history>0 and table.concat(history,"\n") or "No club catches yet")
        return
    end
    if review then add("# CLUB NEEDS REVIEW\n"..review.."\nNothing is saved until the files are checked") end
    local who=not view and not review and claim=="idle" and identity()
    if who and modules() then
        button("ledger","Link Club ledger to this save",function() enrol(who.owner) end)
    end
    add((trial and "# FIXTURE   /   " or "# ANGLER   /   ")..(total*10).." XP")
    add(total.." landed   /   $"..pending.." pending")
    local nextTier=licences[legalTier()+1]
    add("# FISHING LICENCE"..(nextTier and ("    /    "..nextTier[1].."  "..nextTier[2].." XP") or ""))
    add(licenceText())
    add("# LAST THREE")
    for j=1,3 do add(history[j] or (j==1 and "Land a fish to start your log" or "–")) end
    add("# NEXT LICENCE")
    add(nextTier and (nextTier[1].."   /   $"..nextTier[3].."   /   7 days") or "Highest tier owned")
    for i,t in ipairs(licences) do
        if minute and total*10>=t[2] and i>legalTier() and claim=="idle" and pending>=t[3] then
            button("tier"..i,"Buy "..t[1].." 7d  $"..t[3],function()
                if view then return transact({kind="pass",tier=i}) end
                if not minute or level>0 and legalTier()>=i or claim~="idle" or pending<t[3] then return end
                pending=pending-t[3]
                level,expiry=i,minute+7*1440
            end)
        end
    end
    add("@Species")
    local found=0
    for _,k in ipairs(keys) do
        local r,g=records[k],guide[k]
        if r then
            found=found+1
            add(">"..fish[k].."|"..(r.order or 0).."|"..r.biggest.."|"..r.count)
            add("# MOST RECENT     /     "..r.count.." LANDED\n"..weight(r.latest).."\n# PERSONAL BEST\n"..weight(r.biggest))
            if g then
                add("# TRY HERE   /   "..licences[g.tier][1].." licence\n"..g.spot.."\n# SUGGESTED LURE\n"..g.lure)
            end
        end
    end
    for i=found+1,#keys do add(">~") end
    add("@Cooler")
    add("# LAST CATCH")
    add(offer and (fish[offer.key].."   "..weight(offer.oz)) or "No catch waiting")
    local current,reason=offer,keepBlock()
    if current then
        if reason then
            add("!|Keep   /   "..reason)
        else
            button("keep","Keep this fish",function()
                if offer~=current or keepBlock() then return end
                if view then return transact({kind="keep",offer=current}) end
                cooler[#cooler+1]={key=current.key,oz=current.oz,legal=true}
                offer=nil
            end)
        end
    end
    local upgrade=upgrades[capacity]
    if trial then add("# FIXTURE ONLY") end
    add("# STORED   /   "..#cooler.." OF "..capacity)
    for i,v in ipairs(cooler) do
        add(i..".  "..(v.legal and "" or "[Illicit] ")..fish[v.key].."   "..weight(v.oz))
    end
    if #cooler==0 then add("Empty") end
    if upgrade then
        local slots,cost=table.unpack(upgrade)
        local label="Upgrade to "..slots.." slots   $"..cost
        if claim=="idle" and pending>=cost then
            button("expand",label,function()
                if view then return transact({kind="upgrade"}) end
                if upgrades[capacity]~=upgrade or claim~="idle" or pending<cost then return end
                pending,capacity=pending-cost,slots
            end)
        else add("!|"..label.."   /   "..(claim=="idle" and "Need credit" or "Claim pending")) end
    end
    if #cooler>0 then
        button("release","Discard first fish",function()
            if view then return transact({kind="discard",id=cooler[1].id}) end
            table.remove(cooler,1)
        end)
    end
    add("@Competition\n# FIVE-FISH CUP    /    ROUND "..round.."\n"..entered.." / 5 fish landed")
    add("# HEAVIEST THIS ROUND\n"..score(leader).."\n# LAST ROUND\n"..score(previous))
    add("# BEST FINISHED ROUND\n"..score(record).."\n# SPECIES FOUND\n"..found.." / "..#keys)
    add("@Quests\n# PASSIVE   /   $"..job[4].."\n"..job[1].."   "..progress.." / "..job[3].."\n"..job[2])
    local pick=target~="-" and target or nextTarget()
    if pick then
        add("# "..(target=="-" and "OFFER" or "ACTIVE").."   /   $125")
        add("Land one "..fish[pick])
        add(guide[pick].spot)
        if not minute then add("Waiting for game clock")
        elseif target=="-" then
            add("3 in-game days from acceptance")
            button("accept","Accept challenge",function()
                if target=="-" and minute then target,deadline=pick,minute+4320 end
            end)
        else
            local hours=math.max(0,(deadline-minute+59)//60)
            add((hours//24).."d "..(hours%24).."h left")
        end
    else add("# TIMED CHALLENGE\nDiscover a species first") end
    add("# NEXT PASSIVE\n"..jobs[stage%#jobs+1][1])
    if dot then for _,line in ipairs(dot.lines(button)) do add(line) end end
    vh.write_file("phone.txt",table.concat(body,"\n").."\n")
    vh.write_file("logbook.txt",#history>0 and table.concat(history,"\n") or "No club catches yet")
end
local page=vh.page("Leonida Fishing Club")
request=function()
    if (trial and not trip) or review or claim~="idle" or pending<1 then return end
    if view and (identity() or {}).owner~=view.owner then
        halt("Club save owner changed")
        return display()
    end
    if view and proof("mission")~=false then return vh.notify("Not during a mission") end
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    local inv=vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",ped)
    if not inv or inv==0 then return vh.notify("Wallet unavailable") end
    local cash=vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID",inv,0x7C407083,true)
    local amount=pending
    if trip then
        -- LOOP2: proceeds saved for a reserved purchase stay unsettled. The rest is paid up to
        -- the $20,000 pocket cap; anything over stays pending for the next payout.
        amount=pending-trip.held(pending)
        if amount<1 then return end
        if not cash or cash<0 then return vh.notify("Wallet unavailable") end
        amount=math.min(amount,20000-cash)
        if amount<1 then return vh.notify("Wallet full at $20,000. Unpaid cash stays safe") end
    elseif not cash or cash<0 or cash+pending>20000 then return vh.notify("Make room in your wallet first") end
    serial=serial+1
    claim=string.format("claim %s %d %d %d %d",run,serial,amount,cash,vh.ticks())
    save()
    display()
end
local function reconcile()
    if claim=="idle" then return end
    local r,id,a,b=claim:match("^claim (%d+) (%d+) (%d+) (%d+) %d+$")
    if not r then return end
    local raw=vh.read_file("receipt.txt") or ""
    local status=raw:match("^"..r.." "..id.." "..a.." "..b.." (%a+)\n$")
    if status=="paid" and tonumber(a)<=pending then
        pending=pending-tonumber(a)
        vh.notify("Club paid $"..a.." into your wallet")
    elseif status=="blocked" then vh.notify("Payment blocked. Rewards kept.")
    elseif status=="review" or r~=run then
        claim="review "..claim
        save()
        display()
        return
    else return end
    claim="idle"
    save()
    display()
end
display=function()
    publish()
    local job=jobs[stage]
    page:clear()
    if trip then
        page:info("Trial / $"..pending.." unpaid / "..#cooler.." of 6 fish")
        page:info(review or "Open Fishing Club on the phone")
        trip.debug(page)   -- opt-in Fishing Debug page, linked here (never on the phone)
        return
    end
    page:info(job[1].."  |  $"..job[4])
    page:info(job[2].."  "..progress.."/"..job[3])
    page:info("Landed: "..total.."   XP: "..(total*10))
    if review then page:info("Club needs review: "..review) end
    if view then page:info("Club ledger revision "..view.revision) end
    page:info("Pending rewards: $"..pending)
    page:info("Last: "..lastCatch)
    if best>0 then page:info("Club best: "..weight(best)) end
    page:info("Licence: "..licenceText())
    for _,v in ipairs(cooler) do
        local price=guide[v.key].price
        page:info(fish[v.key].." "..weight(v.oz)..(v.legal and " legal $"..price or " illicit $"..(price*60//100)))
    end
    if dot then for _,line in ipairs(dot.lines()) do if line:sub(1,1)~="#" then page:info(line:gsub("\n","  ")) end end end
    if review then return end
    local who=not view and claim=="idle" and identity()
    if who and modules() then page:action("Link Club ledger to this save",function() enrol(who.owner) end) end
    if claim~="idle" then page:info("Payment awaiting verification")
    elseif trial then page:info("Fixture only / wallet disabled")
    elseif pending>0 then page:action("Claim $"..pending.." for current character",request) end
end
local function landed(id,key,lb)
    seq=id
    offer=nil
    -- Managed credit needs verified non-mission evidence for this landing. A skipped landing
    -- still advances the journal position, so it is never credited on a later frame.
    -- A journal can span a character switch between two polls. Today's owner
    -- alone cannot authenticate a catch from that backlog.
    local origin=view and proof("landing_owner",id)
    if view and (type(origin)~="table" or origin.verified~=true or origin.owner~=view.owner
        or origin.session~=run or origin.landing~=id or proof("mission",id)~=false) then
        vh.log("Landing not credited",id)
        save()
        return display()
    end
    if not fish[key] or not lb or lb<=0 or lb==math.huge then
        vh.log("Unclassified landing",id,key,lb)
        save()
        display()
        return
    end
    local oz=math.floor(lb*16)
    lastCatch=fish[key].." "..weight(oz)
    remember(key,oz)
    total=total+1
    records[key].order=total
    offer=guide[key] and {key=key,oz=oz,landing=id,untilTick=vh.ticks()+90000} or nil
    best=math.max(best,oz)
    if trip then
        save()
        display()
        vh.log("Practice landing",run,id,key,oz)
        return
    end
    local job=jobs[stage]
    if stage==1 or (stage==2 and first~=key) or (stage==3 and lb>=5) then
        progress=progress+1
        first=key
    end
    local message=lastCatch.." | "..job[1].." "..progress.."/"..job[3]
    if progress==job[3] then
        pending=pending+job[4]
        stage=stage%#jobs+1
        first,progress="-",0
        message=lastCatch.." | $"..job[4].." pending"
    end
    if minute and key==target and minute<deadline then
        pending=pending+125
        target,deadline,rotation="-",0,rotation+1
        message=message.." | Challenge +$125"
    end
    if dot then dot.landing(id) end
    save()
    display()
    vh.log("Landing",run,id,key,lb,"pending",pending)
    if offer then message=message.." | "..(keepBlock() or "Club > Cooler to keep") end
    vh.notify(message)
    if total==1 then vh.notify("First catch! Open Fishing Club on your phone.") end
end
local nextRead=0
local nextPerf=60000
local fightOff=false
vh.on_frame(function()
    if trip then trip.tick() end
    if trip and trip.frame and not fightOff then
        local ok,err=pcall(trip.frame)
        if not ok then fightOff=true; vh.log("Trip fight readout stopped",tostring(err)) end
    end
    if binding or rawget(vh,"club_supplier") then
        local ok,err=pcall(counterFrame)
        if not ok then
            -- A broken host binding switches the counter off. The ledger itself decides what a
            -- half-finished step left behind: any mismatch stops the next save for review.
            if supplier then pcall(supplier.stop) end
            supplier,binding,vh.club_supplier=nil,nil,nil
            vh.log("Counter stopped",tostring(err))
        end
    end
    local now=vh.ticks()
    if now<nextRead then return end
    nextRead=now+250
    -- This mod's own Lua time a frame (ViceHook 0.27+), once a minute for the filtered log.
    if now>=nextPerf and rawget(vh,"perf") then
        nextPerf=now+60000
        local avg,most=vh.perf()
        vh.log("Club perf",("%.2f"):format(avg or -1),("%.2f"):format(most or -1))
    end
    -- Every managed step (expiry, claims, actions, landings) is for the linked owner only.
    if view and not review then
        local id=identity()
        if not id or id.owner~=view.owner then halt("Club save owner changed") display() end
    end
    local ok,stamp=pcall(clock)
    local refresh=false
    if ok and stamp then
        refresh=not minute or minute//60~=stamp//60 or (minute<expiry and stamp>=expiry)
        minute=stamp
        if target~="-" and stamp>=deadline then
            target,deadline,rotation="-",0,rotation+1
            save()
            refresh=true
            vh.notify("Challenge expired. New offer available.")
        end
    end
    if minute and (not ok or not stamp) then minute=nil;refresh=true end
    if offer and now>=offer.untilTick then offer=nil;refresh=true end
    if review then
        if refresh then display() end
        return
    end
    if trip and trip.poll() then refresh=true end
    -- Active play time for order cooldowns, saved about once a minute.
    if trip and view and claim=="idle" and trip.clockDue() then save() end
    reconcile()
    if payoutDue and claim=="idle" and view then
        payoutDue=false
        request()
    end
    local input=vh.read_file("action.txt")
    if input and actions[input] then
        local fn=actions[input]
        actions={}
        fn()
        save()
        display()
    elseif refresh then display() end
    local text=vh.read_file("landings.txt")
    if not text or text:match("^(%d+)\n")~=run then return end
    if trip then trip.inspect(text,seq) end
    for s,k,v in text:gmatch("\n(%d+) (%x+) (%S+) %d+") do
        local id=tonumber(s)
        if review then return end
        if id>seq then
            if id>seq+1 then vh.log("Missing landings",seq+1,id-1) end
            landed(id,k,tonumber(v))
        end
    end
end)
if view then adopt(view) end
if trip then trip.debug() end
if old and not old:find("\nserial ") then save() end
display()
vh.log("Club ready",run,"next contract",jobs[stage][1])
