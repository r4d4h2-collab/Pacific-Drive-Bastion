-- Post 07: only the host changes the real B-01. No extra BP_PlayerCar or
-- inventory manager: native garage station blueprints bind to the wagon.
local C,I,X,L=require("common"),require("b01input"),require("b01mesh"),require("postlogic")
local Parts,Bank,Fuel=require("b01parts"),require("b01bank"),require("b01fuel")
local S={}
local valid=X.valid
local costs={
    {"IA_Resource_Raw_Scrap_Steel","Металлолом",8,5,2},
    {"IA_Resource_Raw_Rubber","Резина",4,2,1},
    {"IA_Resource_Raw_Electronics","Электроника",2,2,1}
}
local function inventory(bag,stage)
    local need,items={},{}
    for _,v in ipairs(costs) do need[v[1]]=v[3+stage] end
    for i=0,bag:GetNumSlots()-1 do
        local slot=bag:GetSlot(i)
        if valid(slot) and slot:GetNumItems()>0 then
            local arch=slot:GetCurrentArchetype()
            local name=valid(arch) and arch:GetFName():ToString()
            if need[name] and need[name]>0 then
                for j=0,math.min(need[name],slot:GetNumItems())-1 do
                    local item=slot:GetItem(j)
                    if valid(item) then
                        items[#items+1]=item;need[name]=need[name]-1
                    end
                end
            end
        end
    end
    local ready,labels=true,{}
    for _,v in ipairs(costs) do
        local n=v[3+stage];local missing=need[v[1]]
        if missing>0 then ready=false end
        labels[#labels+1]=v[2].." "..(n-missing).."/"..n
    end
    return ready,table.concat(labels,"   "),items
end
local function bag()
    local m=FindFirstOf("BP_InventoryManager_C")
    if valid(m) and valid(m.Inventory_Player) then return m.Inventory_Player end
end
function S.install(a,id,c)
    local stage=a.p07
    if not c or not stage or stage<0 or stage>=3 then return false end
    local enough,_,items=inventory(c,stage)
    if not enough then return false end
    local count=c:GetNumItems()
    local ok,paid=pcall(function()
        for i,it in ipairs(items) do
            c:RemoveItem(it)
            if c:GetNumItems()~=count-i then return false end
        end
        a.p07=3
        return L.store(a,id)
    end)
    if ok and paid then return true end
    a.p07=stage
    local missing=count-c:GetNumItems()
    for i=1,missing do
        if items[i] and valid(items[i]) then c:AddItem(items[i],true) end
    end
    if count~=c:GetNumItems() then C.log("PT|post07 material rollback incomplete") end
    return false
end

-- Positions in the coordinate system of the station's camera root. The host
-- also checks which side of the solid wall a player is standing on.
S.points={charge={-36.43,-292.8,194.48},scan={-242.3,-246,238.7},fuel={-148.2,-12.1,110.4}}
local stations={
    charge={"Зарядная станция","BatteryCharger",81},
    scan={"Станция парадоксов","QuirkFixer",82},
    fuel={"Бензоколонка","GasPump",83}
}
local function path(key)
    local name=stations[key][2]
    return "/Game/Gameplay/CarGarage/Stations/"..name.."/IA_Garage_"..name
end
local function headsetBinding()
    local name="Tab"
    local settings=StaticFindObject("/Script/Engine.Default__InputSettings")
    settings.ActionMappings:ForEach(function(_,ref)
        local m=ref:get()
        if m.ActionName:ToString()~="HeadsetAction" then return end
        local k=m.Key.KeyName:ToString()
        if k~="None" and not k:find("Gamepad") then name=k end
    end)
    return name
end
-- Read the local driver's journal. Never unlock entries from proximity or
-- apply the other player's discoveries to this profile.
local function known(key)
    local pm=C.first("BP_ProgressionManager_C")
    if not valid(pm) or not valid(pm.LogBook) then return end
    local book=pm.LogBook
    local ia=require("ids").archetype(path(key))
    if not valid(ia) then return end
    local entry=book:FindEntry(ia)
    return valid(entry) and valid(entry.DataObject) and entry.DataObject:GetAddress()==ia:GetAddress()
end
function S.card(ctx,s,k,cmd,status,progress,point,t)
    local spec=stations[k]
    if not spec then return end
    if ctx.lookupKey~=k or t>=(ctx.lookupAt or 0) then
        local ok,result=pcall(known,k)
        ctx.lookupKey,ctx.lookupAt,ctx.known=k,t+.65,ok and result or false
    end
    if not ctx.headset then
        local ok,name=pcall(headsetBinding)
        ctx.headset=ok and name or "Tab"
    end
    local part={station=k,slot=spec[3],use=cmd and I.use or nil,status=status,known=ctx.known,headset=ctx.headset}
    if k=="fuel" then part.level=s.fuel;part.dispensing=ctx.site.filling end
    return {title=spec[1],part=part,progress=progress,time=t,
        scan=point and {path=path(k),point=point,key="post:"..k} or nil}
end
local function localPos(site,p)
    return p.X-site.x+64.5,p.Y-site.y+260,p.Z-site.z
end
function S.can(site,p,k)
    local at=S.points[k]
    if not site or not at then return false end
    local x,y,z=localPos(site,p)
    if k=="fuel" then
        if y< -113 or y>133 or z<30 or z>167 then return false end
    elseif y> -289 or y< -550 or x< -358 or x>99 or z<131 or z>270 then return false end
    return (x-at[1])^2+(y-at[2])^2+(z-at[3])^2<221^2
end
function S.target(site,pc,room)
    local p=pc.Pawn:K2_GetActorLocation()
    local cam=pc.PlayerCameraManager
    if not valid(cam) then return end
    local r=cam:GetCameraRotation()
    local x,y,z=localPos(site,cam:GetCameraLocation())
    local t,b=math.rad(r.Yaw),math.rad(r.Pitch)
    local dx,dy,dz=math.cos(t)*math.cos(b),math.sin(t)*math.cos(b),math.sin(b)
    local best,score,point=nil,1e9
    for key,v in pairs(S.points) do
        if S.can(site,p,key) then
            local vx,vy,vz=v[1],v[2],v[3]
            local radius=key=="scan" and 30 or 33
            if key=="charge" then
                -- Follow the grip as the lever crosses both contacts.
                local a=math.rad(room and room.angle or (site.charge and 80 or -70))
                vx=vx+22*math.sin(a);vz=vz+22*math.cos(a)
                radius=40
            elseif key=="fuel" and site.filling then
                vy,vz,radius=-53,100,66
            end
            local u,w,h=vx-x,vy-y,vz-z
            local depth=u*dx+w*dy+h*dz
            local err=u*u+w*w+h*h-depth*depth
            if depth>0 and depth<260 and err<score and err<radius^2 then
                best,score=key,err
                local near=math.max(12,depth-12)
                point=X.vec(x+dx*near+site.x-64.5,y+dy*near+site.y-260,z+dz*near+site.z)
            end
        end
    end
    return best,point
end
local function dock(site,s)
    if not site or not s or math.abs(s.v or 0)>1 then return false end
    local yaw=math.rad(s.yaw)
    return math.abs(s.x-site.x)<227 and math.abs(s.y-site.y)<139 and math.abs(s.z-site.z-72)<60
        and math.cos(yaw)>.86 and not (s.lim and s.lim.on)
end
S.docked=dock
local function canFuel(site,s)
    if not dock(site,s) then return "Поставь Б-01 в бокс носом к выезду" end
    if s.b01 and s.b01.key then return "Выключи зажигание" end
    if Parts.fixed(s,41)<=0 then return "Бак повреждён" end
    if s.fuel>=99.999 then return "Бак полон" end
    if not s.gear or (s.gear[14]~="-" and not require("b01swing").open(s.b01,"fuelF")) then return "Открой переднюю створку бака" end
    local a=math.rad(s.yaw)
    local x=s.x-site.x+213.5+47*math.cos(a)+128*math.sin(a)
    local y=s.y-site.y+275+47*math.sin(a)-128*math.cos(a)
    if x*x+y*y>530^2 then return "Подъедь ближе к колонке" end
end
local function canCharge(site,s)
    if not dock(site,s) then return "Поставь Б-01 в бокс носом к выезду" end
    if not Parts.power(s) then return "Все АКБ неисправны" end
    for i=1,4 do
        if Parts.fixed(s,41+i)>0 and Bank.get(s,i)<49.9999 then return end
    end
    return "Исправные АКБ заряжены"
end
S.cause={"Дверь закрывается","Включаются фары","Закрывается капот"}
S.effect={"Открывается капот","Включается радио","Включаются дворники"}
local function bad(s,i)return ((s.q07 or 0)&(1<<(i-1)))~=0 end
local function first(s)
    for i=1,3 do if bad(s,i) then return i end end
    return 4
end
-- Sample exposure once per second while moving in the Zone. No roll on
-- loading, entering the garage, inspecting a part, or reconnecting a guest.
function S.quirks(s,t,garage,read)
    local d=s.b01
    if not d or s.p07==nil then return end
    local changed=false
    if not garage and math.abs(s.v or 0)>100 and (s.q07 or 0)<7 and t>=(s.qTime or 0) then
        s.qTime=t+1
        local ok,r,strong=pcall(read,s)
        if ok and (strong or (tonumber(r) or 0)>=.15) then
            s.dose07=(s.dose07 or 0)+1
            if s.dose07>=45 then
                s.dose07=0
                for i=1,3 do
                    if not bad(s,i) then s.q07=(s.q07 or 0)|(1<<(i-1));changed=true;break end
                end
            end
        end
    end
    if s.qPrev and s.qPrev.d==d then
        local w=s.qPrev
        if bad(s,1) and ((w.left and not d.left) or (w.right and not d.right)) and
            s.gear and s.gear[6] and s.gear[6]~="-" and math.abs(s.v or 0)<=1 and not d.hood then
            d.hood=true;changed=true
        end
        if bad(s,2) and not w.lights and d.lights and not d.radio then d.radio=true;changed=true end
        if bad(s,3) and w.hood and not d.hood and not d.wipers then d.wipers=true;changed=true end
    end
    local w=s.qPrev or {};s.qPrev=w
    w.d=d;w.left=d.left;w.right=d.right;w.lights=d.lights;w.hood=d.hood
    return changed
end
function S.command(site,s,id,pc,cmd,mine,t)
    if not site or not s.p07 or t<(site.cool or 0) then return end
    local p=pc.Pawn:K2_GetActorLocation()
    if cmd=="build" then
        if not mine or not L.allowed(site,p,s.p07,s.p07) then return end
        local ok,done=pcall(S.install,s,id,bag())
        if not ok or not done then site.errorAt=t+2;return end
        site.build=true
    else
        local key=cmd=="scan" and "scan" or cmd:match("^fix[123]$") and "scan" or
            cmd:match("^([a-z]+)[01]$")
        if s.p07~=3 or not S.can(site,p,key) or not dock(site,s) then return end
        if key=="charge" and (cmd=="charge0" or cmd=="charge1" and not canCharge(site,s)) then
            site.charge=cmd=="charge1"
        elseif key=="fuel" and (cmd=="fuel0" or cmd=="fuel1" and not canFuel(site,s)) then
            site.filling=cmd=="fuel1"
        elseif cmd=="scan" then site.scan=first(s)
        elseif (site.scan or 0)>0 and site.scan<4 and cmd=="fix"..site.scan and bad(s,site.scan) then
            local old=s.q07
            s.q07=old & ~(1<<(site.scan-1))
            if not L.store(s,id) then s.q07=old;return end
            site.scan=first(s)
        else return end
    end
    site.cool=t+.48
    return true
end
function S.tick(site,s,dt,busy)
    local active=site.charge or site.filling
    local dirty=false
    if busy or not dock(site,s) then
        dirty=active or (site.scan or 0)>0
        site.scan=0;site.charge=false;site.filling=false
    else
        if site.charge then
            if not canCharge(site,s) then Bank.flow(s,12*dt) end
            if canCharge(site,s) then site.charge=false;dirty=true end
        end
        if site.filling then
            if not canFuel(site,s) then Fuel.add(s,7.8*dt) end
            if canFuel(site,s) then site.filling=false;dirty=true end
        end
    end
    return dirty,active
end
local function cancel(ctx)
    if ctx.pending=="build" then ctx.sound("sfx_station_upgrade_install_stop","build") end
    ctx.pending,ctx.started=nil,nil
end
function S.cancel(ctx)cancel(ctx)end
function S.hint(ctx,pc,t,busy,send,s)
    local site=ctx.site
    if busy or not s or not I.usable(pc) then cancel(ctx);ctx.pressed=true;return end
    local down=pc:IsInputKeyDown({KeyName=FName(I.use)})
    local key,cmd,text,delay,point,status
    if ctx.stage<3 then
        if L.distance(site,pc.Pawn:K2_GetActorLocation())<=217 then
            key="build"
            if ctx.hidden then text="ПОСТ 07   Осмотри грузовик под навесом"
            elseif C.netMode()=="client" then text="ПОСТ 07   Монтаж из рюкзака хоста"
            elseif t<(site.errorAt or 0) then text="Монтаж отменён. Проверь материалы и сохранение"
            else
                if t>=(ctx.bagAt or 0) then
                    ctx.bagAt=t+.32
                    local c=bag()
                    local ok,ready,label=pcall(inventory,c,ctx.stage)
                    ctx.ready=ok and ready;ctx.cost=ok and label or "Проверь рюкзак"
                end
                text=ctx.cost
                if ctx.ready then cmd="build";delay=3;text="Монтаж   "..text end
            end
        end
    else
        key,point=S.target(site,pc,ctx.room)
        if key and not dock(site,s) then text="Поставь Б-01 в бокс носом к выезду";status=text
        elseif key=="charge" then
            text=not site.charge and canCharge(site,s)
            status=text
            if not text then
                cmd=site.charge and "charge0" or "charge1"
                text=site.charge and "Отключить зарядку" or "Включить зарядку"
                if site.charge then status=string.format("Зарядка   %d/200",math.floor(s.battery*2+.5)) end
            end
            text=text..string.format("    •    АКБ %d/200",math.floor(s.battery*2+.5))
        elseif key=="fuel" then
            text=not site.filling and canFuel(site,s)
            status=text
            if not text then
                cmd=site.filling and "fuel0" or "fuel1"
                text=site.filling and "Остановить подачу" or "Заправить Б-01"
                if site.filling then status=text end
            end
            text=text..string.format("    •    Бак %d%%",math.floor(s.fuel+.5))
        elseif key=="scan" then
            local q=site.scan or 0
            if q==0 then cmd="scan";delay=1.2;text="Б-01   Диагностика странностей"
            elseif q==4 then text="Б-01   Странностей не обнаружено"
            else
                text="Устранить   •   "..S.cause[q].." → "..S.effect[q]
                cmd="fix"..q;delay=2
            end
            status=q==0 and "Удерживай для проверки" or q==4 and "Странностей нет" or "Удерживай для устранения"
        end
    end
    if not down or ctx.pending~=cmd then cancel(ctx) end
    local fresh=down and not ctx.pressed
    ctx.pressed=down
    if not text then return end
    if not cmd then return text,S.card(ctx,s,key,nil,status,nil,point,t) end
    if fresh then
        ctx.pending=cmd;ctx.started=t
        if cmd=="build" then ctx.sound("sfx_station_upgrade_install_start",key) end
    end
    local pct=0
    if ctx.pending then
        pct=delay and math.min(100,math.floor(100*(t-ctx.started)/delay)) or 100
        if pct>=100 then
            cancel(ctx);send("post:"..cmd)
        end
    end
    local label="["..I.use.."]  "..text..(delay and ("   "..pct.."%") or "")
    return label,S.card(ctx,s,key,cmd,status,delay and pct/100 or nil,point,t)
end
return S
