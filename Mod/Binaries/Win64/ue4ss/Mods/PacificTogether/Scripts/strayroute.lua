-- Native route planner. Keep the world's encounter pools and scan rules intact.
-- Only verified logbook objects may be appended to the Hazards output, before
-- the game's list/grid merge, visibility checks and pagination.
local C,N,Book=require("common"),require("net"),require("straybook")
local M={}
local path="/Game/Systems/Routes/States/BP_LegStateBase.BP_LegStateBase_C:Get Logbook Entries"
local rows,known,slot,assets,sent,encoded,received
local dirty,retry,lastEvent,nextLeg
local attached,attachAt,busy,warnAt,shown=false,0,false,-1,false
local function warn(s)
    local t=os.clock()
    if t<warnAt then return end
    warnAt=t+12
    C.log("PT|routes %s",tostring(s))
end
local function live(o)
    return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill)
end
local function validKey(k)
    return #k<=144 and k~="V2/WorldShape:0" and k:match("^[%w_][%w_/]*:%d+$")
end
local function key(leg)
    if not live(leg) or not live(leg.ShapeLeg) then return end
    -- RouteShapeLeg_7 is not globally unique. Include the owning world shape.
    local package,asset,index=leg.ShapeLeg:GetFullName():match(
        "^%S+ /Game/Systems/Routes/([%w_/]+)%.([%w_]+)[:.]RouteShapeLeg_(%d+)$")
    if not package or package:match("([^/]+)$")~=asset then return end
    local k=package..":"..index
    if validKey(k) then return k end
end
local function currentKey()
    local pm=C.first("BP_ProgressionManager_C")
    if live(pm) and live(pm.WorldState) then return key(pm.WorldState.CurrentLeg) end
end
local function pack(mask)
    local parts={}
    for k,bits in pairs(rows) do
        local n=bits & mask
        if n~=0 then parts[#parts+1]=k.."="..n..";" end
    end
    table.sort(parts)
    return "R1|"..#parts.."|"..table.concat(parts)
end
local function decode(data)
    if type(data)~="string" or #data>24576 then return end
    local count,body=data:match("^R1|(%d+)|(.*)$")
    count=tonumber(count)
    if not count or count>512 then return end
    local out,pos={},1
    for i=1,count do
        local k,value,after=body:match("^([%w_/:]+)=(%d+);()",pos)
        local bits=tonumber(value)
        if not k or not validKey(k) or out[k] or not bits or bits<1 or bits>1023 then return end
        out[k]=bits;pos=after
    end
    if pos==#body+1 then return out end
end
local function fileName(n)return string.format("../../Saved/SaveGames/odsave%d.pt-route.dat",n)end
local function read(name)
    local f=io.open(name,"rb")
    if not f then return end
    local data=f:read(24577)
    f:close()
    return decode(data)
end
local function write()
    local name=fileName(slot)
    local data=pack(1023)
    assert(decode(data),"invalid route snapshot")
    local f=assert(io.open(name..".tmp","wb"))
    local ok,err=f:write(data)
    local closed=f:close()
    assert(ok and closed,err or "route snapshot write failed")
    local old=io.open(name,"rb")
    if old then
        old:close()
        local backup=read(name) and ".bak" or ".invalid"
        os.remove(name..backup)
        assert(os.rename(name,name..backup))
    end
    if not os.rename(name..".tmp",name) then
        os.rename(name..".bak",name)
        error("route snapshot rename failed")
    end
end
local function save()
    if not slot then return end
    local ok,err=pcall(write)
    dirty=not ok
    if dirty then retry=os.clock()+6;warn(err) end
end
function M.reset()
    if dirty then save() end
    rows,known,slot,assets,sent,encoded,received={},0,nil,{},{},nil,0
    dirty,retry,lastEvent,nextLeg=false,0,nil,0
end
M.reset()
function M.open(n,fresh)
    M.reset()
    slot=n
    if fresh then save();return end
    local name=fileName(n)
    rows=read(name) or read(name..".bak") or {}
end
function M.savedAs(n)
    if not slot or (slot==n and not dirty) then return end
    slot=n
    save()
end
-- Called only in the host expedition. A previous discovery may be recognised
-- on a different junction. Unidentified spawns never create a route record.
function M.note(k)
    if not slot or not k or k<1 or k>10 then return end
    local ok,name=pcall(currentKey)
    if not ok then warn(name);return end
    if not name then warn("current route junction unavailable");return end
    local bit=1<<(k-1)
    if (rows[name] or 0)&bit==0 then
        rows[name]=(rows[name] or 0)|bit
        encoded=nil
        save()
    end
    return true
end
local function add(ctx,hidden,hazards)
    local include=hidden:get()
    if include~=false and include~=0 then return end
    local leg=ctx:get()
    local name=key(leg)
    local bits=name and rows[name]
    if not bits or bits&known==0 then return end
    if not (leg.Visited or leg.Discovered or (tonumber(leg.RevealState) or 0)>0) then return end
    local original=hazards:get()
    local size=#original
    local list,present={},{}
    for i=1,size do
        local o=original[i]
        if not live(o) then return end
        list[i]=o;present[o:GetFullName()]=true
    end
    for k=1,10 do
        if bits&known&(1<<(k-1))~=0 then
            local item=C.resolve(assets[k])
            if live(item) and not present[item:GetFullName()] then list[#list+1]=item end
        end
    end
    if #list==size then return end
    local previous={}
    for i=1,size do previous[i]=list[i] end
    local ok,err=pcall(function()
        hazards:set(list)
        local check=hazards:get()
        assert(#check==#list,"unexpected hazard array length")
        for i=1,#list do
            assert(live(check[i]) and check[i]:GetFullName()==list[i]:GetFullName(),"unexpected hazard order")
        end
    end)
    if not ok then
        pcall(function()hazards:set(previous)end)
        warn(err)
        return
    end
    if not shown then
        C.log("PT|routes native hazards appended on "..name)
        shown=true
    end
end
local function afterLeg(ctx,hidden,all,modifiers,hazards)
    if busy or known==0 or not next(rows) then return end
    busy=true
    local ok,err=pcall(add,ctx,hidden,hazards)
    busy=false
    if not ok then warn(err) end
end
function M.menu(t)
    if attached or t<attachAt then return end
    attachAt=t+3
    local ok,err=pcall(RegisterHook,path,afterLeg)
    attached=ok
    if not ok and known~=0 and next(rows) then warn(err) end
end
function M.hide()
    assets,known={},0
end
local probe=0
local function update(t,mask,event,receipt)
    if dirty and t>=retry then save() end
    if slot then
        if receipt then M.note(receipt.k) end
        if not event then lastEvent=nil
        elseif event~=lastEvent and mask&(1<<(event.kind-1))~=0 and t>=nextLeg then
            if M.note(event.kind) then lastEvent=event else nextLeg=t+1 end
        end
    end
    if known==mask and t<probe then return end
    -- Resolve outside the Blueprint call, never load a package while it runs.
    probe=t+4
    local found={}
    for k=1,10 do
        if mask&(1<<(k-1))~=0 then
            local ref=assets[k]
            if not C.resolve(ref) then
                local _,item=Book.entry(k)
                ref=item and C.lease(item)
            end
            found[k]=ref
        end
    end
    assets,known=found,mask
end
function M.update(t,mask,event,receipt)
    local ok,err=pcall(update,t,mask,event,receipt)
    if not ok then warn(err) end
end
-- Peers receive a compact snapshot only on join, change or occasional refresh.
-- Only the existing host-side scan validation can grant a new discovery.
function M.push(pc,token,seq,t,journal)
    if not slot or not N.peerSupports(pc,"veil-route1") then return end
    local id=C.identity(pc)
    if not id then return end
    if not encoded or encoded.mask~=journal then
        encoded={mask=journal,body=pack(journal)}
    end
    local prev=sent[id]
    if prev and prev.data==encoded and t<prev.expires then return end
    if N.toGuest(pc,"g.veil.route",token.."|"..seq.."|"..encoded.body) then
        sent[id]={data=encoded,expires=t+(prev and 15 or 3)}
    end
end
function M.accept(token,msg)
    if slot or type(msg)~="string" or #msg>24704 then return end
    local epoch,n,body=msg:match("^([^|]+)|(%d+)|(.*)$")
    n=tonumber(n)
    if token~=epoch or not n or n<=received or n>2147483647 then return end
    local data=decode(body)
    if data then rows,received=data,n end
end
return M
