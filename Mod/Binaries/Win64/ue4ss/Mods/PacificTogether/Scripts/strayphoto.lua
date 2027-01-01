-- The native player controller takes the scan photograph. Mirror its result
-- only after a real scan; replication and passive viewing never press the shutter.
local C,N=require("common"),require("net")
local Book,W=require("straybook"),require("straywire")
local M={}
local feature="veil-photo1"
local S
local nextWarn=0
local function warn(msg)
    if os.clock()>=nextWarn then C.log("PT|photo %s",tostring(msg));nextWarn=os.clock()+8 end
end
local function bit(k)return 1<<(k-1) end
function M.reset()
    S={have=0,known=0,pending={},attempts={},requests={},auth={},want=0,
       poll=0,announce=0,snapshot=0,reads={},cache={},uplink={},fail={}}
end
M.reset()
local function present(k)
    local _,_,entry=Book.entry(k)
    return entry and #entry.CompressedImageData>0
end
local function mark(k)
    S.have=S.have | bit(k)
    S.pending[k]=nil
    S.announce=0
end
local function connected(pc)
    return pc and N.lifecycle(pc)=="active" and N.peerSupports(pc,feature)
end
local function host()
    return C.netMode()=="client" and N.lifecycle()=="active" and N.hostSupports(feature)
end
function M.grant(t,pc,k,id)
    if not connected(pc) or S.have&bit(k)~=0 then return end
    local key=C.identity(pc)
    if not key then return end
    local current=S.auth[key]
    if not current or current.id~=id or current.k~=k then
        current={id=id,k=k};S.auth[key]=current
    end
    current.untilTime=t+32
end
local function native(t,r)
    local k=r.k
    if S.pending[k] or S.have&bit(k)~=0 then return end
    S.pending[k]={id=r.id,untilTime=t+6,at=t+.1}
    -- "Already in log book" can open a legacy text-only card without a photo.
    -- This callback requires an explicit scanner action on this exact actor.
    if r.review and not r.photo and S.attempts[k]~=r.id then
        local b,o,entry=Book.entry(k)
        if entry and #entry.CompressedImageData==0 then
            S.attempts[k]=r.id
            b:ScreenshotLogBookPicture(o,{X=500,Y=500})
        end
    end
end
local function refresh(t,mask)
    if S.known~=mask or t>=S.poll then
        S.poll=t+35;S.known=mask
        for k=1,10 do
            if mask&bit(k)~=0 and S.have&bit(k)==0 and not S.pending[k] and present(k) then mark(k) end
        end
    end
    for k,j in pairs(S.pending) do
        if t>=j.at then
            j.at=t+.25
            if present(k) then
                mark(k)
                if host() then S.uplink[k]=j.id end
                C.log("PT|photo saved %d",k)
            elseif t>=j.untilTime then
                S.pending[k]=nil
                warn("native photograph not available after scan")
            end
        end
    end
end
-- Guests request only unlocked pages for which their current book lacks a photo.
local function request(pc,msg)
    if C.netMode()~="listen" or not connected(pc) or type(msg)~="string" or #msg>64 then return end
    local token,m=msg:match("^([^|]+)|(%d+)$")
    if not token or token~=S.token or token~=N.worldToken() then return end
    local key=C.identity(pc);m=tonumber(m)
    if not key or not m or m>1023 then return end
    local r=S.requests[key] or {owner=C.lease(pc),next=0}
    if os.clock()<r.next then return end
    r.next=os.clock()+1
    r.bits=m
    S.requests[key]=r
end
local function receive(pc,msg)
    local t=os.clock()
    if not S.token or N.worldToken()~=S.token then return end
    local m=W.parse(S.token,msg)
    if not m or S.known&bit(m.k)==0 or S.have&bit(m.k)~=0 then return end
    local bucket
    if C.netMode()=="listen" then
        if not connected(pc) then return end
        local auth=S.auth[C.identity(pc)]
        if not auth or auth.id~=m.id or auth.k~=m.k or auth.untilTime<t then return end
        bucket=auth
    elseif host() and m.id==0 and S.want&bit(m.k)~=0 then
        bucket=S
    else return end
    local bytes=W.append(bucket,m,t)
    if not bytes or S.pending[m.k] then return end
    local _,_,entry=Book.entry(m.k)
    if not entry then return end
    if #entry.CompressedImageData>0 then mark(m.k);return end
    if W.store(entry,bytes) then
        S.cache[m.k]=bytes
        mark(m.k)
        C.log("PT|photo received %d",m.k)
    else warn("entry rejected photograph") end
end
N.on("g.veil.want",function(pc,m)local ok,e=pcall(request,pc,m);if not ok then warn(e) end end)
N.on("g.veil.pic",function(pc,m)local ok,e=pcall(receive,pc,m);if not ok then warn(e) end end)

local function prepare(k,t)
    if S.cache[k] then return S.cache[k] end
    if (S.fail[k] or 0)>t then return end
    if t<S.snapshot then return end
    S.snapshot=t+.04
    local _,_,entry=Book.entry(k)
    if not entry then return end
    local job=S.reads[k] or {}
    S.reads[k]=job
    local done=W.gather(job,entry)
    if done==false then
        S.reads[k]=nil;S.fail[k]=t+45
        warn("unsupported JPEG layout, kept local image")
    elseif done then
        S.reads[k]=nil;S.cache[k]=done
        return done
    end
end
local function send(t,pc,r,k,id)
    local bytes=prepare(k,t)
    if not bytes then return false end
    if r.k~=k or r.id~=id then r.k=k;r.id=id;r.n=1 end
    local packet,last=W.packet(S.token,k,id,bytes,r.n)
    if not packet then return false end
    local ok
    if pc then ok=N.toGuest(pc,"g.veil.pic",packet)
    else ok=N.toHost("g.veil.pic",packet) end
    if ok==false then return false end
    if last then r.k=nil;return true end
    r.n=r.n+1
    return false
end
local function network(t,confirmed)
    if not S.token then return end
    if host() then
        local missing=S.known & ~S.have
        if missing~=S.want or missing~=0 and t>=S.announce then
            if t>=(S.requestAt or 0) then
                S.want=missing;S.announce=t+16;S.requestAt=t+1.5
                N.toHost("g.veil.want",S.token.."|"..missing)
            end
        end
        for k,id in pairs(S.uplink) do
            if confirmed&bit(k)==0 then return end
            S.up=S.up or {}
            if send(t,nil,S.up,k,id) then S.uplink[k]=nil end
            return
        end
    elseif C.netMode()=="listen" then
        for key,r in pairs(S.requests) do
            local pc=C.resolve(r.owner)
            if not pc or not connected(pc) then S.requests[key]=nil
            else
                for k=1,10 do
                    local b=bit(k)
                    if r.bits&S.have&b~=0 and (S.fail[k] or 0)<=t then
                        if send(t,pc,r,k,0) then r.bits=r.bits & ~b end
                        break
                    end
                end
            end
        end
    end
end
local function tick(t,frame,mask,receipt)
    S.token=N.worldToken()
    if receipt then native(t,receipt) end
    refresh(t,mask)
    network(t,frame.journal)
end
function M.tick(...)
    local ok,err=pcall(tick,...)
    if not ok then warn(err) end
end
return M
