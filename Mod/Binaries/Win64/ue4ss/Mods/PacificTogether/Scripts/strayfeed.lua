local Q=require("straycore")
local M={}
local function valid(n,limit)return n and n==n and math.abs(n)<=limit end
local function ints(n,lo,hi)return n and n%1==0 and lo<=n and n<=hi end
local function fields(text,n)
    local a={}
    if #text>460 then return end
    for m in (text..","):gmatch("([^,]*),")do
        local v=tonumber(m)
        if not valid(v,30000000) then return end
        a[#a+1]=v
    end
    if #a==n then return a end
end
local function pos(q)
    return string.format("%.1f,%.1f,%.1f,%.2f",q.x,q.y,q.z,q.yaw)
end
function M.camera(epoch,n,q)
    return string.format("%s|%d|%s,%.2f,%d",epoch,n,pos(q),q.pitch,
        (q.light and 1 or 0)+(q.use and 2 or 0)+(q.interact and 4 or 0))
end
function M.readCam(epoch,n,text)
    if type(text)~="string" or #text>160 then return end
    local token,num,body=text:match("^([^|]+)|(%d+)|([^|]+)$")
    num=tonumber(num)
    if epoch~=token or not ints(num,n+1,2147483647) then return end
    local a=fields(body,6)
    if not a or math.abs(a[4])>720 or math.abs(a[5])>360 or not ints(a[6],0,7) then return end
    local p=Q.point(a[1],a[2],a[3],a[4])
    p.pitch=a[5];p.light=a[6]&1~=0;p.use=a[6]&2~=0;p.interact=a[6]&4~=0
    return p,num
end
function M.frame(s,env,p)
    local e=s.event
    local flags=0
    local line=""
    for _,c in ipairs(env.cars) do
        if c.jam then flags=flags | c.id end
        if c.shield and Q.dist(c,p)<2050 then flags=flags | 4 end
        if (c.lighten or 0)>0 and Q.dist(c,p)<800 then flags=flags | 8 end
    end
    if s.msgEnd and s.time<s.msgEnd and (not s.forId or s.forId==p.id) then line=s.msg end
    local result={journal=s.journal,blocks=s.blocks,flags=flags,line=line}
    if e then
        local k=e.kind
        if e.prompt==p.id then
            local pct=math.min(100,math.floor((e.hold[p.id] or 0)/(k==1 and .65 or .85)*100))
            result.line=string.format("[E]  %s    %d%%",k==1 and "Извлечь блок памяти" or "Снять пиявку",pct)
        elseif line=="" then
            if k==7 and Q.dist(p,e.pos)<1500 then result.line="КОРРОЗИЯ    /    Покиньте облако"
            elseif k==8 and Q.dist(p,e.pos)<2850 and not e.triggered then result.line="АРДА    /    Повтор участка"
            end
        end
        result.event={kind=k,id=e.id,flags=e.flags,road=e.road,phase=s.time-e.born,pos=e.pos,anchor=e.anchor}
    end
    return result
end
function M.pack(epoch,num,t)
    local e=t.event
    local payload=string.format("%s|%d|%d,%d,%d|",epoch,num,t.journal,t.blocks,t.flags)
    if e then
        payload=payload..string.format("%d,%d,%d,%d,%.2f,%s,%s",e.kind,e.id,e.flags,e.road,e.phase,pos(e.pos),pos(e.anchor))
    end
    return payload.."|"..t.line
end
function M.read(epoch,last,text)
    if type(text)~="string" or #text>830 then return end
    local token,num,stat,body,line=text:match("^([^|]+)|(%d+)|([^|]+)|([^|]*)|([^|]*)$")
    num=tonumber(num)
    if not token or epoch~=token or not ints(num,last+1,2147483647) or #line>340 or line:find("[%z\1-\31\127]") then return end
    local h=fields(stat,3)
    if not h or not ints(h[1],0,1023) or not ints(h[2],0,999) or not ints(h[3],0,31) then return end
    local t={journal=h[1],blocks=h[2],flags=h[3] & 15,line=line}
    if body~="" then
        local a=fields(body,13)
        if not a or not ints(a[1],1,10) or not ints(a[2],1,999999) or not ints(a[3],0,255) or not ints(a[4],-1,1)
            or a[5]<0 or a[5]>86400 or (a[4]~=0 and a[1]~=1 and a[1]~=6) then return end
        t.event={kind=a[1],id=a[2],flags=a[3],road=a[4],phase=a[5],
            pos=Q.point(a[6],a[7],a[8],a[9]),anchor=Q.point(a[10],a[11],a[12],a[13])}
    end
    return t,num
end
function M.hud(t)
    local hint=t.line
    if t.flags&4~=0 then hint=hint..(hint~="" and "\n" or "").."СТАБИЛИЗАТОР    18 м    /    Расход АКБ" end
    if t.flags&8~=0 then hint=hint..(hint~="" and "\n" or "").."ЛИМ   /   Пониженная гравитация" end
    if hint~="" then return hint end
end
return M
