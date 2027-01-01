local slots={
 [5]={"Engine","E",204,0,35,"Двигатель","Engine_Basic"},
 [6]={"Panel","H",237,0,42,"Капот","Body_Panel_Steel_Basic"},
 [7]={"Panel","FL",170,-99,14,"Переднее левое крыло"},
 [8]={"Panel","FR",170,99,14,"Переднее правое крыло"},
 [9]={"Panel","RL",-179,-96,14,"Заднее левое крыло"},
 [10]={"Panel","RR",-179,96,14,"Заднее правое крыло"},
 [11]={"Door","T",-254,0,55,"Задняя шторка","Body_Door_Steel_Basic"},
 [12]={"Door","FL",74,-96,24,"Передняя левая дверь"},
 [13]={"Door","FR",74,96,24,"Передняя правая дверь"},
 [14]={"Door","RL",-40,-96,24,"Створки бака"},
 [15]={"Door","RR",-40,96,24,"Крышка АКБ"},
 [16]={"Bumper","F",308,0,-14,"Передний бампер","Body_Bumper_Basic"},
 [17]={"Bumper","R",-276,0,-15,"Задний бампер"},
 [18]={"Headlight","L",292,-74,6,"Левая фара","Headlight_Basic"},
 [19]={"Headlight","R",292,74,6,"Правая фара"},
 [20]={"Wheel","W",197,-93,-34,"Переднее левое колесо","Wheel_Basic"},
 [21]={"Wheel","W",197,93,-34,"Переднее правое колесо"},
 [22]={"Wheel","W",-100,-93,-34,"Левая задняя тележка"},
 [23]={"Wheel","W",-100,93,-34,"Правая задняя тележка"},
 [24]={"Turbo","X",226,-4,30,"Турбина"},
 [25]={"Drive","X",210,25,26,"Привод"},
 [26]={"Radiator","X",269,-17,28,"Радиатор"},
 [27]={"Intercooler","X",269,17,28,"Интеркулер"},
[28]={"Gear","X",174,48,22,"Коробка"},
[29]={"Diff","X",204,54,22,"Самоблок"},
[30]={"Susp","X",235,54,22,"Подвеска"},
[31]={"Reserved"}, -- Keep later save and network indices stable.
[32]={"Disc","X",205,77,19,"Диски"},
[33]={"Pads","X",235,77,19,"Колодки"},
[34]={"Fuse","X",174,-54,22,"Предохранитель"},
[35]={"Oil","X",205,-54,22,"Масло"},
[36]={"Blower","X",235,-54,22,"Компрессор"},
[37]={"Kit","X",174,-77,19,"Установка"},
[38]={"Water","X",205,-77,19,"Вода"},
[39]={"Coal","X",235,-77,19,"Топка"}
}
local cat=require("baycatalog")
local B={slots=slots}
local Parts=require("b01parts")
local Bank=require("b01bank")
local stock={}
for i=5,39 do
    local x=slots[i]
    if x[7] then
        for path in pairs(cat) do
            if path:match("/IA_Attach_(%w[%w_]+)$")==x[7] then stock[x[1]]=path end
        end
        assert(stock[x[1]],x[7])
    end
end
function B.path(spec)return spec and spec:match("^[^:]+") end
function B.info(spec)return cat[B.path(spec)] end
function B.valid(i,spec)
    if not slots[i] or type(spec)~="string" then return false end
    if spec=="-" then return true end
    local c=B.info(spec)
    return c and c.kind==slots[i][1] and require("loot").baySpec(spec,B.path(spec))
end
function B.defaults()
    local a={}
    for i=5,39 do a[i]=stock[slots[i][1]] or "-" end
    return a
end
function B.pack(g)return table.concat(g,"\t",5,39) end
function B.unpack(line)
    local g={};local i=5
    for spec in (line.."\t"):gmatch("([^\t]*)\t") do
        if i==31 and spec:match("/IA_Attach_Engine_Track") then spec="-" end
        if not B.valid(i,spec) then return end
        g[i]=spec;i=i+1
    end
    if i==26 or i==28 or i==40 then for j=i,39 do g[j]="-" end;return g end
end
function B.mesh(i,spec)
    local row=B.info(spec)
    if not row then return end
    if i>=24 then
        local key=B.path(spec):match("Engine_(%w+)$")
        local name="SM_CarPart_Engine_"..(key=="Boost" and "Turbe" or key).."_01_Wagon"
        return "/Game/Gameplay/Inventory/Items/Car/Engine/Engine_Speed_01/"..name.."."..name
    end
    return row.mesh[slots[i][2]]
end
local function intact(spec)
    return spec and spec~="-" and (tonumber(spec:match(":h([%d%.eE+%-]+)")) or 1)>0
end
function B.tune(s)
    local g=s.gear
    if not g then return end
    local power=intact(g[5]) and B.info(g[5]).power or 0
    s.engine=B.path(g[5]):match("Engine_(%w+)$") or "None"
    local function wheel(i)return intact(g[i]) and B.info(g[i]).power*.5 or 0 end
    s.front,s.rear=wheel(20)+wheel(21),wheel(22)+wheel(23)
    local drive=intact(g[25]) and B.path(g[25]) or ""
    if drive:find("AxVar") then s.split=nil
    elseif drive:find("AxAwd") then s.split=.5
    elseif drive:find("AxFwd") then s.split=1
    else s.split=0 end
    s.turbo=intact(g[24])
    if not s.turbo then s.boost=0 end
    if s.front+s.rear<.74 or s.split==1 and s.front==0 or s.split==0 and s.rear==0 then power=0 end
    s.power=power
    s.burn=(s.split==.5 or not s.split) and 1.08 or 1
    s.steer=s.split==1 and .95 or 1
    s.armor=1
    for i=6,17 do if not intact(g[i]) then s.armor=s.armor+.07
        elseif g[i]:find("Titanium") or g[i]:find("Resist_Physical") then s.armor=s.armor-.03 end end
end
-- One physical kit, four persistent health pools. FL, FR, RL, RR.
local E={names={"Передний левый","Передний правый","Задний левый","Задний правый"}}
do
local min,max,abs=math.min,math.max,math.abs
local function bound(x)return min(100,max(0,x))end
function E.kit(spec)return type(spec)=="string" and spec:match("/IA_Attach_Engine_SLim4$")~=nil or type(spec)=="string" and spec:find("/IA_Attach_Engine_SLim4:",1,true)~=nil end
function E.ensure(s)
    if not s.pods then
        local h=bound(tonumber(s.h3) or 100)
        s.pods={h,h,h,h}
    end
    return s.pods
end
function E.mean(a)return (a[1]+a[2]+a[3]+a[4])*.25 end
function E.set(s,i,value)
    local a=E.ensure(s)
    a[i]=bound(value)
    if a[i]<.00001 then a[i]=0 end
    s.h3=E.mean(a)
end
function E.hit(s,i,amount)
    if s.m3==14 and amount>0 then E.set(s,i,E.ensure(s)[i]-amount) end
end
function E.heal(s,i,n,paste)
    local a=E.ensure(s)
    if paste then
        s.cure=s.cure or {}
        s.cure[i]=min(n,100-a[i])
    else E.set(s,i,a[i]+n) end
end
function E.curing(s,i)return s.cure and (s.cure[i] or 0)>0 end
function E.tick(s,dt)
    if not s.cure then return end
    local pending=false
    for i=1,4 do
        if E.curing(s,i) then
            local n=min(s.cure[i],dt*40/3)
            E.set(s,i,E.ensure(s)[i]+n)
            s.cure[i]=s.cure[i]-n
            if s.cure[i]<.00001 or s.pods[i]>=100 then s.cure[i]=0 else pending=true end
        end
    end
    if not pending then s.cure=nil end
    return true
end
function E.pack(a)
    if not a then return "-" end
    return string.format("%.6f,%.6f,%.6f,%.6f",a[1] or 0,a[2] or 0,a[3] or 0,a[4] or 0)
end
function E.read(line)
    if type(line)~="string" or #line>68 then return end
    local x={line:match("^([%d.]+),([%d.]+),([%d.]+),([%d.]+)$")}
    for i=1,4 do
        local n=tonumber(x[i])
        if not n or n>100 or n<0 then return end
        x[i]=n
    end
    return x
end
-- Only native Health survives a loose kit's inventory / world / coop round trip.
-- Use an exact float32 ticket, never nearest-mean matching for new records.
-- Mounted health is always recomputed from the original four readings.
local function bits(n)return (string.unpack("<I4",string.pack("<f",n))) end
local function number(k)return (string.unpack("<f",string.pack("<I4",k))) end
local function bank(s)
    local ok,result=pcall(function()return Mod:GetSharedVariable("ZE_KitProfiles2")end)
    if ok and type(result)=="string" then return result end
    return s.kitProfiles or ""
end
local function store(s,value)
    s.kitProfiles=value
    pcall(function()Mod:SetSharedVariable("ZE_KitProfiles2",value)end)
end
function E.clearBank(s)store(s,"")end
local function rows(list)
    local used,old={},{}
    for row in list:gmatch("([^;]+);") do
        local id,data=row:match("^(%d+)=(.+)$")
        if id then
            local key=tonumber(id)
            if used[key]~=nil then used[key]=false else used[key]=data end
        elseif E.read(row) then old[#old+1]=row end
    end
    return used,old
end
function E.raw(spec)
    return tonumber(spec:match(":h([^:]+)")) or 500
end
function E.tag(spec,raw)
    local tag=string.format(":h%.9g",raw)
    if spec:find(":h",1,true) then return (spec:gsub(":h[^:]+",tag)) end
    return spec..tag
end
function E.same(raw,expected)
    return type(raw)=="number" and bits(raw)==bits(expected)
end
-- Prepare without changing inventory or consuming a profile. The two cars use
-- disjoint ticket ranges so a pending guest grant cannot race car 1.
function E.prepare(s,mx,second)
    local a=E.ensure(s)
    local h=E.mean(a)
    local center=bits(mx*h/100)
    local used,old=rows(bank(s))
    local legacy=false
    for _,data in ipairs(old) do
        local v=E.mean(E.read(data))
        if abs(h-v)<.0012 then legacy=true end
        local raw=v*mx/100
        used[bits(raw)]=false
        used[bits(tonumber(string.format("%.5g",number(bits(raw)))))]=false
    end
    if h==0 or h==100 or (min(table.unpack(a))==max(table.unpack(a)) and center%2==0 and not legacy) then
        return {raw=number(center)}
    end
    local data=E.pack(a)
    local lane=second and 3 or 1
    -- Keep the HUD percentage in the same ceil bucket, within .009 percentage
    -- points. Retry adjacent float values on collision, never evict another kit.
    local first=center-(center-lane)%4
    for j=0,4095 do
        local low,high=first-j*4,first+(j+1)*4
        for _,k in ipairs({low,high}) do
            if k>0 and used[k]==nil then
                local raw=number(k)
                local pct=100*raw/mx
                if raw>0 and raw<mx and abs(pct-h)<.009 and math.ceil(pct)==math.ceil(h) then
                    return {raw=raw,row=tostring(k).."="..data..";"}
                end
            end
        end
    end
    return nil,"Нет свободной метки для комплекта"
end
function E.release(s,ticket)
    if ticket.row then store(s,ticket.row..bank(s)) end
    s.pods=nil;s.cure=nil
end
function E.lookup(s,raw,mx)
    if not raw or not (raw>=0 and raw<=mx) then return nil,"Неверная прочность комплекта" end
    local h=100*raw/mx
    local used,old=rows(bank(s))
    local k=bits(raw)
    local data=used[k]
    if data~=nil then
        local a=E.read(data)
        if not a or abs(E.mean(a)-h)>.00901 then return nil,"Повреждена запись комплекта" end
        return {pods=a,row=tostring(k).."="..data..";"}
    end
    -- Old loose kits had no identity. Only migrate an unambiguous legacy row.
    local legacy
    for _,row in ipairs(old) do
        if abs(E.mean(E.read(row))-h)<.0012 then
            if legacy and legacy~=row then return nil,"Старые комплекты неразличимы по прочности" end
            legacy=row
        end
    end
    if legacy then return {pods=E.read(legacy),row=legacy..";"} end
    return {pods={h,h,h,h}}
end
function E.fit(s,ticket)
    if ticket.row then
        local list=";"..bank(s)
        local i,j=list:find(";"..ticket.row,1,true)
        if i then store(s,list:sub(2,i)..list:sub(j+1)) end
    end
    s.pods=ticket.pods;s.cure=nil;s.h3=E.mean(s.pods)
end

function E.save(s,primary)
    local active=primary and s.m3==14 or not primary and s.gear and E.kit(s.gear[30])
    local list=primary and bank(s) or Parts.pack(s)
    local extra=not primary and s.cells and (" B4 "..Bank.pack(s)) or ""
    if not active and #list==0 and extra=="" then return "" end
    return " L4 "..E.pack(active and s.pods).." "..E.pack(active and s.cure).." ["..list.."]"..extra
end
function E.load(s,line,primary)
    local charges
    if not primary and line then
        local base,tail=line:match("^(.-) B4 (.+)$")
        if base then line,charges=base,tail end
    end
    local x,y,list=(line or ""):match("^ L4 ([%d.,%-]+) ([%d.,%-]+) %[([%d.,;=]*)%]$")
    if primary then store(s,list or "") else s.fixed=Parts.unpack(list) or nil;Bank.load(s,charges) end
    s.pods=nil;s.cure=nil
    local installed=primary and s.m3==14 or not primary and s.gear and E.kit(s.gear[30])
    if not installed then return end
    local mean=primary and s.h3 or (tonumber(s.gear[30]:match(":h([^:]+)")) or 500)/5
    local a=E.read(x)
    if a and abs(E.mean(a)-mean)<.002 then
        s.pods=a
        local cure=E.read(y)
        if cure and max(table.unpack(cure))<=40 then s.cure=cure end
    else s.pods={mean,mean,mean,mean} end
    s.h3=E.mean(s.pods)
end
function E.point(i)
    return i<=2 and 284 or -250,i%2==1 and -133 or 133,-22
end
function E.title(i,h)
    return "ЛИМ • "..E.names[i].."  "..(h<=0 and "0%  Сломан" or (h>=100 and 100 or max(1,min(99,math.ceil(h)))).."%")
end
end

B.emitters=E
return B
