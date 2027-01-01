-- Pure host policy. Coordinates in centimetres. All home sites face +X, towards the shoulder beyond the garage sign.
local Parts,G=require("b01parts"),require("baygear")
local M={}
function M.roll(a,random)
    local g=a.gear or G.defaults()
    local function wear(list,n)
        local mask=0
        for i=1,n do
            local k=random(i,#list)
            list[k],list[i]=list[i],list[k]
            local slot=list[i]
            g[slot]=Parts.set(g[slot],0)
            mask=mask|(1<<(slot-5))
        end
        return mask
    end
    local wheels,mods={},{}
    for i=20,23 do if g[i] and g[i]~="-" then wheels[#wheels+1]=i end end
    for _,i in ipairs({5,16,17,18,19,25,26,27,28,29,30,34,36}) do
        if g[i] and g[i]~="-" then mods[#mods+1]=i end
    end
    local flat=wear(wheels,math.min(#wheels,random(1,3)))
    local faults=wear(mods,math.min(#mods,random(2,3)))
    a.gear=g;a.fixed=a.fixed or {};a.fixed[40]=0
    a.power=nil
    if a.b01 then a.b01.field=false;a.b01.power=0 end
    return flat,faults
end
function M.find(a,slot)
    if a.p07~=nil then return false end
    local new=a.map=="-" and not a.gear and not a.cargo
    a.p07=new and -1 or 0
    if new then
        local seed=math.random(1,2147483645)
        M.roll(a,function(l,h) seed=seed*48271%2147483647;return l+seed%(h-l+1) end)
        return true
    end
    return false
end
-- Park behind the sign, outside both the main road and the driveway.
-- Use a shared whitelist for hosting and guests. The shoulder ends before the bend.
local pads={{250,5090},{120,5180},{310,5030},{60,5080}}
local shoulder=1780
local function siteAt(i,z,f)
    local p=pads[i]
    if not p or math.abs(z)>240 or math.abs(f)>170 or z<f or z-f>(shoulder-p[1]-668)*.135 then return end
    return {index=i,x=p[1],y=p[2],z=z,endz=f,length=shoulder-p[1],yaw=0}
end
function M.distance(site,p)
    return math.sqrt((p.X-site.x-581)^2+(p.Y-site.y+610)^2+(p.Z-site.z-100)^2)
end
function M.allowed(site,p,stage,k)
    return site and stage==k and k>=0 and k<3 and M.distance(site,p)<227
end
function M.park(site,a)
    a.x,a.y,a.z,a.yaw=site.x,site.y,site.z+72,site.yaw
end
function M.near(a,p)
    local t=math.rad(a.yaw)
    local u,v=p.X-a.x,p.Y-a.y
    return math.abs(p.Z-a.z)<255 and math.abs(u*math.cos(t)+v*math.sin(t))<585
       and math.abs(v*math.cos(t)-u*math.sin(t))<332
end
function M.locate(trace)
    local function V(x,y,z)return {X=x,Y=y,Z=z}end
    local function ground(x,y)
        local p=trace(V(x,y,222),V(x,y,-330))
        if p then return p.Z end
    end
    for i,pad in ipairs(pads) do
        local x,y=pad[1],pad[2]
        local finish=ground(shoulder,y)
        local deck,low,free=-999,999,finish~=nil
        if free then
            -- Include the uphill edge of the foundation as well as the six wheels.
            for _,off in ipairs({-1050,-285,0,285,500}) do
                for _,forward in ipairs({-683,-315,0,315,606}) do
                    local z=ground(x+forward,y+off)
                    if not z then free=false;break end
                    deck=math.max(z,deck);low=math.min(z,low)
                end
                if not free then break end
            end
        end
        if free then
            deck=math.floor(math.max(deck+12,finish+3)+.5)
            finish=math.floor(finish+.5)
            local site=siteAt(i,deck,finish)
            if site and deck-low<167 then
                -- Keep cab, folded coil, mirrors and the exit to the shoulder clear.
                for _,off in ipairs({-188,-90,0,90,188}) do
                    local v=y+off
                    for _,h in ipairs({37,177,349,413}) do
                        if trace(V(x-450,v,deck+h),V(x+668,v,deck+h))
                          or trace(V(x+668,v,deck+h),V(shoulder,v,finish+h)) then
                            free=false;break
                        end
                    end
                    if not free then break end
                end
                if free then return site end
            end
        end
    end
end
function M.packet(site,stage,epoch,rev)
    return table.concat({epoch,"Y3",site.index,site.z,site.endz,stage==-1 and 4 or stage,
        rev or 0,site.charge and 1 or 0,site.filling and 1 or 0,site.scan or 0},"|")
end
function M.parse(str,token)
    if type(str)~="string" or #str>125 then return end
    local e,i,z,f,s,r,b,g,q=str:match("^([^|]+)|Y3|(%d)|(%-?%d+)|(%-?%d+)|([0-4])|(%d+)|([01])|([01])|([0-4])$")
    if not e or e~=token then return end
    local site=siteAt(tonumber(i),tonumber(z),tonumber(f))
    if not site then return end
    if #r>10 then return end
    site.rev=tonumber(r);site.charge=b=="1";site.filling=g=="1";site.scan=tonumber(q)
    s=tonumber(s)
    return site,s==4 and -1 or s
end
local function fileid(id)
    assert(type(id)=="number" and id>=0 and id%1==0)
    return string.format("../../Saved/SaveGames/odsave%d.pt-post07.dat",id)
end
function M.load(a,slot,newgame)
    if a.p07~=nil then return end
    if not newgame then
        local path=fileid(slot)
        for _,id in ipairs({path,path..".bak"}) do
            local file=io.open(id,"rb")
            if file then
                local line=file:read(64) or "";file:close()
                local base,q,d=line:match("^(POST07 %-?%d) Q([0-7]) (%d%d?)$")
                if base and tonumber(d)<45 then
                    line=base;a.q07=tonumber(q);a.dose07=tonumber(d)
                end
                local p=line:match("^POST07 ([0-3])$") or line:match("^POST07 (%-1)$")
                if p then a.p07=tonumber(p);return end
                a.p07=0 -- never roll user equipment on an unreadable marker
            end
        end
        if not a.p07 then
            local old=path:gsub("post07","bay2")
            for _,id in ipairs({old,old..".bak"}) do
                local f=io.open(id,"rb")
                if f then f:close();a.p07=0;break end
            end
        end
    end
end
function M.store(a,id)
    if a.p07==nil or not id then return true end
    local record="POST07 "..a.p07
    local q,d=a.q07 or 0,math.floor(a.dose07 or 0)
    if q~=0 or d~=0 then record=record.." Q"..q.." "..d end
    if a.postWritten==id.."/"..record then return true end
    local path=fileid(id);local temp=path..".tmp"
    local f=io.open(temp,"wb")
    if not f then return false end
    local ok=f:write(record);if not f:close() or not ok then return false end
    os.remove(path..".bak")
    local backed=os.rename(path,path..".bak")
    if not os.rename(temp,path) then
        if backed then os.rename(path..".bak",path) end
        return false
    end
    a.postWritten=id.."/"..record
    return true
end
return M
