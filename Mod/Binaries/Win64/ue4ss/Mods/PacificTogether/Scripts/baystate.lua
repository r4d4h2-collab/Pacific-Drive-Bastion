-- Host state for the second wagon. Plain numbers only. No writes to the game save.
local M={}
local G=require("baygear")
function M.fresh()
    return {battery=100,fuel=100,hp=100,km=0,away=false,map="-",x=0,y=0,z=0,yaw=0}
end
function M.encode(s)
    return string.format("BAY1 %s %d %.6f %.6f %.7f %.3f %.3f %.3f %.3f",s.map,s.away and 1 or 0,s.fuel,s.hp,s.km,s.x,s.y,s.z,s.yaw)
end
function M.decode(line)
    if not line or #line>400 then return end
    local fields={}
    for v in line:gmatch("%S+") do fields[#fields+1]=v end
    if #fields~=10 or fields[1]~="BAY1" or not fields[2]:match("^[%w_%-]+$") then return end
    for i=3,10 do
        local v=tonumber(fields[i])
        if not v or v~=v or math.abs(v)>1e8 then return end
        fields[i]=v
    end
    if (fields[3]~=0 and fields[3]~=1) or fields[4]<0 or fields[4]>100 or fields[5]<0 or fields[5]>100 or fields[6]<0 then return end
    return {battery=100,map=fields[2],away=fields[3]==1,fuel=fields[4],hp=fields[5],km=fields[6],x=fields[7],y=fields[8],z=fields[9],yaw=fields[10]}
end
local function path(slot)
    assert(type(slot)=="number" and slot>=0 and slot%1==0)
    return string.format("../../Saved/SaveGames/odsave%d.pt-bay2.dat",slot)
end
local function record(s)
    local data=M.encode(s)..string.format(" BAT %.6f COOL %.4f %.4f %.4f",s.battery or 100,s.temp or 22,s.air or 22,s.fluid or 100)..string.format(" CFG %d%d%d%d%d%d",s.ride or 1,s.stiff or 1,s.ev or 0,s.gearSet or 1,s.jammed and 1 or 0,s.tripped and 1 or 0)..G.emitters.save(s,false).."\n"..G.pack(s.gear or G.defaults()).."\n"..(s.cargo or "").."\n"
    return data.."END "..#data
end
local function parse(data)
    if not data or #data>1000000 then return end
    local head,gear,box,n=data:match("^([^\n]+)\n([^\n]+)\n([^\n]*)\nEND (%d+)$")
    if not head then
        if not data:match("^[^\n]+\n?$") then return end
        return M.decode(data)
    end
    if tonumber(n)~=#head+#gear+#box+3 then return end
    local prior,extra=head:match("^(.-)( L4 .+)$")
    head=prior or head
    local before,h,r,ev,manual,jam,trip=head:match("^(.-) CFG ([012])([012])([01])([12345])([01])([01])$")
    head=before or head
    local legacy,ct,ca,cf=head:match("^(.-) COOL ([%d.]+) ([%d.]+) ([%d.]+)$")
    head=legacy or head
    local line,battery=head:match("^(.-) BAT ([%d%.]+)$")
    local a=M.decode(line or head)
    if a and line then
        a.battery=tonumber(battery)
        if not a.battery or a.battery>100 then return end
    end
    if not a then return end
    if legacy then
        a.temp,a.air,a.fluid=tonumber(ct),tonumber(ca),tonumber(cf)
        if not a.temp or a.temp<22 or a.temp>150 or not a.air or a.air<22 or a.air>150 or not a.fluid or a.fluid>100 then return end
    end
    if before then
        a.ride,a.stiff,a.ev,a.gearSet,a.jammed,a.tripped=tonumber(h),tonumber(r),tonumber(ev),tonumber(manual),jam=="1",trip=="1"
    end
    a.gear=G.unpack(gear)
    if not a.gear or (box~="" and not box:match("^%-;")) then return end
    G.emitters.load(a,extra,false)
    a.cargo=box~="" and box or nil
    return a
end
local function read(p)
    local f=io.open(p,"r")
    if f then local s=f:read("*a");f:close();return parse(s) end
end
function M.load(slot)
    local p=path(slot)
    return read(p) or read(p..".bak") or M.fresh()
end
function M.store(slot,state)
    local p=path(slot)
    local line=record(state)
    if not parse(line) then return false end
    local tmp=p..".tmp"
    local f=io.open(tmp,"w")
    if not f then return false end
    local ok=f:write(line)
    if not f:close() or not ok or not read(tmp) then return false end
    local prev=io.open(p,"r")
    if prev then
        prev:close()
        if read(p) then
            os.remove(p..".bak")
            if not os.rename(p,p..".bak") then return false end
        else
            if not os.rename(p,p..".bad-"..os.time()) then return false end
        end
    end
    if os.rename(tmp,p) then return true end
    if prev and read(p..".bak") then os.rename(p..".bak",p) end
    return false
end
function M.point(s,x,y,z)
    local a=math.rad(s.yaw)
    return {X=s.x+x*math.cos(a)-y*math.sin(a),Y=s.y+x*math.sin(a)+y*math.cos(a),Z=s.z+z}
end
function M.park(s)
    local p=M.point({x=-3616.98,y=-1742.32,z=64.34,yaw=29.457},-240,-10,74)
    s.x,s.y,s.z,s.yaw=p.X,p.Y,p.Z,29.457
    s.away=false
end
M.step=require("bayphysics").step
return M
