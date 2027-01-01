-- Zone Engines 1.9 | additive acceleration in cm/s^2, simulation authority only
local U=require("UEHelpers")
local names={[0]="Stock", "D-42 Diesel", "GT-9 Gas Turbine", "R-3 Rotary", "LIM Pulse","RTG Epicenter"}
local mode,spool=0,0
local car,cm,last,scan=nil,nil,0,-1
-- Ground engines, common to the wagon and the host's Bay 2 simulation.
-- The primary wagon already receives the donor motor from the game.
local Motor={spec={
    {code="Dizel",base=128,hp=210,special=210,knee=40,ceiling=125,boost=0.35,full=18,tau=0.4,cost=0.33,draw=0.065,idle=0.005},
    {code="Turbe",base=304,hp=450,special=450,knee=80,ceiling=190,boost=0.22,full=65,tau=0.85,cost=0.34,draw=0.143,idle=0.01125},
    {code="Rotor",base=196,hp=300,special=300,knee=68,ceiling=165,boost=0.4,full=50,tau=0.55,cost=0.36,draw=0.104,idle=0.0105},
    {code="Pulse",base=234,hp=280,special=420,knee=53,ceiling=165,boost=0.15,full=10,tau=0.18,cost=0.31,draw=0.6,idle=0.0075},
    {code="Riteg",base=234,hp=260,special=380,knee=50,ceiling=140,boost=0.2,full=35,tau=0.35,cost=0.31,draw=0.6,idle=0.0075},
}}
do
    local min,max,exp=math.min,math.max,math.exp
    local function sat(x)return min(1,max(0,x)) end
    local function ramp(a,b,x)return sat((x-a)/(b-a)) end
    local function follow(a,b,dt,tau)return b+(a-b)*exp(-dt/tau) end
    function Motor.clear(m)
        m.shaftHp=0
        m.rotor,m.charge,m.burst,m.spool,m.pressure=0,1,0,0,0
        m.delta,m.rate,m.delivered=0,1,0
    end
    function Motor.off(m)
        m.shaftHp=0
        m.spool,m.rotor,m.burst,m.pressure,m.delta,m.rate,m.delivered=0,0,0,0,0,1,0
    end
    -- hp -> watts -> tractive force at road speed -> cm/s², 1600 kg,
    -- 82% transmission efficiency. Below knee the torque is limited.
    local hpToAccel=735.5*.82*100*3.6/1600
    function Motor.run(m,p,v,gas,dt,hot,limit,turbo,storm,ratio,contact)
        if m.spec~=p then Motor.clear(m);m.spec=p end
        local w=1
        local assist=p.hp-p.base
        local free=0
        if p.code=="Dizel" then
            w=1-.55*ramp(35,100,v)
        elseif p.code=="Turbe" then
            m.rotor=follow(m.rotor,gas,dt,gas>m.rotor and .80 or .42)
            w=(.43+.57*m.rotor)*(.58+.42*ramp(0,80,v))
        elseif p.code=="Rotor" then
            w=.31+.69*ramp(8,68,v)
        elseif p.code=="Pulse" then
            if gas<.10 then
                m.charge=min(1,m.charge+dt/5);m.burst=0
            elseif gas>.8 and m.charge>=.999999 and contact>0 then
                m.burst=1.25;m.charge=0
            end
            if m.burst>0 then
                assist=assist+(p.special-p.hp)*sat(m.burst/max(dt,.00001))
                m.burst=max(0,m.burst-dt)
            end
        elseif p.code=="Riteg" then
            free=(p.special-p.hp)*sat(storm)
        end
        local ceiling=p.ceiling+(p.code=="Riteg" and 40*sat(storm) or 0)
        local endScale=1-ramp(ceiling-28,ceiling,v)
        local demand=sat((gas-.38)/.62)
        local target=turbo and demand*ramp(0,p.full,v) or 0
        if turbo then m.spool=follow(m.spool,target,dt,target>m.spool and p.tau or .21)
        else m.spool=0 end
        local pressure=turbo and min(target,m.spool)*sat(limit) or 0
        local added=assist*w
        -- T-9 acts on the entire available power band, including donor power.
        local boosted=(p.base+added+free)*pressure*p.boost
        local load=sat(gas)*max(0,ratio)*sat(hot)*endScale
        local power=(added+free+boosted)*load
        -- Equivalent shaft output at the current operating point (metric hp).
        -- Before gearbox and cargo losses. No second update of the engine state.
        m.shaftHp=(p.base+(added+free+boosted)*endScale)*sat(gas)*sat(hot)*sat(v/p.knee)*sat(contact)
        m.delta=hpToAccel*power/max(v,p.knee)
        m.pressure=pressure*endScale
        -- Only count hp actually reaching the driven wheels. The extra
        -- radiation supply is not drawn from the battery a second time.
        m.delivered=(added+boosted)*load*sat(contact)
        m.rate=1+p.cost*m.delivered/p.base
        return m.delta
    end
    function Motor.rate(m,p,s)
        if s and s.source and s.source>0 then return 0 end
        if m.spec~=p or m.delivered<=0 then return 1 end
        -- Weight and gear already change delivered power. Don't also stack
        -- the old blanket cargo and gear surcharges on top of it.
        local efficiency=1
        if s and s.h1 and s.h1>0 then
            if s.m1==6 then efficiency=.88
            elseif s.m1==5 and s.cost and s.cost<1 then efficiency=.94 end
        end
        return 1+(m.rate-1)*efficiency
    end
end
local motorState={}
Motor.clear(motorState)
local stormPower,inStorm,nextSample=0,false,-1
local generator={maxRate=1.0,level=0,rate=0,elapsed=0}
local function stopGenerator()
    generator.level,generator.rate,generator.elapsed=0,0,0
end
local effectiveBoost=0
local resourceField=nil
local consumptionHost=false
local function reset()
    stopGenerator()
    stormPower,inStorm,nextSample=0,false,-1
    spool=0;Motor.clear(motorState)
end
local function coast()
    spool=0;Motor.off(motorState)
end
local function clamp(x) return math.max(0,math.min(1,x)) end
local function approach(value,target,dt,tau)
    return target+(value-target)*math.exp(-dt/tau)
end
local function valid(a) return a and a:IsValid() and not a:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function find(cls)
    if cls=="BP_CarManager_C" or cls=="BP_InventoryManager_C" then
        local m=FindFirstOf(cls);if valid(m) then return m end
    end
    for _,a in ipairs(FindAllOf(cls) or {}) do
        if valid(a) and not a:GetFullName():find("/Engine/Transient",1,true) and not a:GetFullName():find("Default__",1,true) then return a end
    end
end
local function authority()
    local w=U.GetWorldContextObject()
    if not valid(w) then return false end
    local k=U.GetKismetSystemLibrary()
    return k:IsStandalone(w) or k:IsServer(w)
end
local boost={mounted=false,ready=false,wear=0,key=nil,percent=-1}
-- ConsumeResource reads the channel via GetEngineConsumptionMulti (minimum 1).
-- Keep vanilla difficulty, tank routing and externally applied modifiers intact.
local resource={owner=nil,field=nil,base=nil,written=nil}
local function sameRate(a,b)
    return type(a)=="number" and type(b)=="number" and math.abs(a-b)<.000005
end
local function releaseRate()
    local prev=resource
    resource={}
    if prev.owner and valid(prev.owner) and sameRate(prev.owner[prev.field],prev.written) then
        prev.owner[prev.field]=prev.base
    end
end
-- Shared LIM-4 controller. SI internally. FL, FR, RL, RR. No engine objects cached.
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
    local list=primary and bank(s) or ""
    if not active and #list==0 then return "" end
    return " L4 "..E.pack(active and s.pods).." "..E.pack(active and s.cure).." ["..list.."]"
end
function E.load(s,line,primary)
    local x,y,list=(line or ""):match("^ L4 ([%d.,%-]+) ([%d.,%-]+) %[([%d.,;=]*)%]$")
    if primary then store(s,list or "") end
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
    return i<=2 and 143.5 or -46.5,i%2==1 and -110 or 110,-30
end
function E.title(i,h)
    return "ЛИМ • "..E.names[i].."  "..(h<=0 and "0%  Сломан" or (h>=100 and 100 or max(1,min(99,math.ceil(h)))).."%")
end
end

local L={points={{1.975,-.85},{1.975,.85},{-1.005,-.85},{-1.005,.85}}}
do
local min,max,abs,sqrt=math.min,math.max,math.abs,math.sqrt
local function bound(a,l,h)return min(h,max(l,a))end
local function approach(x,y,d)return x+bound(y-x,-d,d)end
local function init(s)
    if not s.lim then
        local h={on=false,clock=0,height=0,ramp=0,va=0,vr=0,spin=0,lost=0,net=0,hot=22}
        for i=1,4 do h[i]={heat=22,force=0} end
        s.lim=h
    end
    return s.lim
end
function L.command(s,key)
    if s.m3~=14 then return end
    if key=="Home" then s.ride=((s.ride or 1)+1)%3 end
    if key=="End" then
        local h=init(s)
        if h.on then h.landing=true else h.request=true end
    end
end
function L.live(s)return s.lim and s.lim.on end
function L.reset(s)s.lim=nil;s.limRemote=nil end
function L.fault(s,msg)
    local h=init(s)
    h.on=false;h.request=false;h.ramp=0;h.height=0;h.net=0;h.fx=0;h.message=msg
    h.landing=nil;h.va=0;h.vr=0;h.spin=0
end
function L.idle(s,dt)
    local h=s.lim
    if not h then return end
    if s.m3~=14 then L.reset(s);return end
    if not h.on then
        for i=1,4 do h[i].heat=22+(h[i].heat-22)*math.exp(-dt*.08) end
    end
end
function L.label(s)
    local h=s.limRemote or s.lim
    if h and h.message then return "ЛИМ  "..h.message end
    if not h or not h.on then return "ЛИМ  [End] Взлёт  [Home] "..(({40,80,150})[(s.ride or 1)+1]).." см" end
    local warning=h.landing and "ПОСАДКА" or h.lost>0 and ("ОПОРА "..(4-h.lost).."/4") or
        h.hot>=140 and "ПЕРЕГРЕВ" or h.low and "АКБ <30%" or h.fast and "МАКС" or "ЛИМ"
    return string.format("%s  %.0f см  %+.2f ед./с  %.0f°",warning,h.height*100,h.net,h.hot)
end
local function edge(h,key,down)
    if down and not h[key] then
        local time=h[key.."At"]
        h[key.."At"]=h.clock
        h[key.."Twice"]=time and h.clock-time<=.36 or false
    end
    h[key]=down
    return down and h[key.."Twice"]
end
-- k.forward/right in m/s, yaw in radians/s. Ground distance relative to resting height.
-- k.legs entries contain individual range, vertical velocity and static corner load.
function L.solve(s,k,dt)
    local h=init(s)
    h.clock=h.clock+dt
    local pct=k.capacity>0 and k.battery/k.capacity or 0
    local pods=E.ensure(s)
    local health=E.mean(pods)/100
    local power=k.enabled and health>0 and not s.tripped and not s.jammed and k.battery>0
    local seen=0
    for i=1,4 do
        local a=k.legs[i]
        if pods[i]>0 and a.gap and a.gap>=-.65 and a.gap<=3 then seen=seen+1 else a.gap=nil end
    end
    if h.request then
        h.request=false
        if not power or pct<=.10 or seen<3 then
            L.fault(s,not power and "Нет питания" or pct<=.10 and "Мало заряда" or "Нет опоры")
            return
        end
        h.height,h.ramp,h.on,h.landing,h.message,h.miss=0,0,true,false,nil,0
        h.goAt,h.stopAt,h.go,h.stop=nil,nil,false,false
        h.prevV,h.lastCredit,h.keyUntil=nil,nil,nil
    end
    if not h.on or dt<=0 then return end
    h.lost=4-seen
    h.miss=seen<3 and h.miss+dt or 0
    if pct<=.10 or not power or h.miss>.28 then h.landing=true end
    h.low=pct<=.3
    local ride=pct<=.15 and 0 or (s.ride or 1)
    local target=({.4,.8,1.5})[ride+1]
    local drain=({.04,.08,.16})[ride+1]
    if h.landing then
        h.height=max(0,h.height-dt*1.25)
        if h.height<=.001 then h.ramp=max(0,h.ramp-dt*2.2) end
    else
        h.height=approach(h.height,target,dt*max(.5,target/1.5))
        h.ramp=min(1,h.ramp+dt*3.5)
    end
    if k.battery<=0 then h.height=0;h.ramp=0 end
    if h.ramp<=0 then L.fault(s,nil);return end
    local forward,right=k.forward,k.right
    local v=sqrt(forward^2+right^2)
    local uf,ur=forward/max(.001,v),right/max(.001,v)
    local boost=edge(h,"go",k.gas>0)
    local hard=edge(h,"stop",k.gas<0)
    h.fast=boost and pct>.2
    local hand=k.brake
    local stop=(k.gas<0 or hand) and not h.landing
    local thrust=k.gas>0 and not hand and not h.landing and not s.jammed
    local engine=k.engine or s.engine
    local tune=engine=="Dizel" and (1.15-.26*min(1,v/20)) or engine=="Turbe" and (.9+.28*min(1,v/25)) or 1
    local factor=tune*bound((s.torque or 1)*(1+.15*(s.boost or 0)),.6,1.3)
    local limit=pct<=.20 and 35 or h.fast and 155 or 60
    local drag=.0035*v*v
    local acc=thrust and bound((limit/3.6-v)*2+drag,0,4.2*factor*(pct<=.2 and .65 or 1)) or 0
    local decel=stop and min(hand and 2 or hard and 6 or 4,v/dt) or 0
    local steer=bound(k.turn or 0,-1,1)
    local omega=steer*min(1,v/3)*min(.94,4.8/max(.1,v))*(hand and 1.45 or stop and .69 or 1)
    local yaw=bound(5*(omega-k.yaw),-3,3)*2.35/(1.49^2+.85^2)
    local side=bound(v*k.yaw-2.7*right,-5.2,5.2)*(hand and .3 or 1)
    local vertical,ax,ay,forceSpin,tiltF,tiltR,heat,rec,output,spent=0,0,0,0,0,0,22,0,{},0
    local load=1+bound(s.mass or 0,0,.5)
    local powered=h.landing and 0 or h.ramp*min(1,h.height/.32)
    h.fx=0
    local friction=decel>0 and 0 or drag*powered
    for i=1,4 do
        local a,hp=k.legs[i],h[i]
        local front=i<=2 and 1.49 or -1.49
        local lateral=i%2==1 and -.85 or .85
        local bias=a.weight or 1
        local z=0
        if a.gap then
            z=bound(9.81*bias+28*(h.height-a.gap)-9.2*bound(a.vz,-6,6),0,21)*h.ramp
        end
        local strength=bound(pods[i]/25,0,1)
        local cap=21*strength*bound(1-max(0,hp.heat-120)*.008,.5,1)
        z=min(cap,z)
        local support=a.gap and powered*strength or 0
        local df=acc-decel*uf-side*ur-yaw*lateral
        local dr=-decel*ur+side*uf+yaw*front
        local norm=sqrt(df^2+dr^2)
        local scale=support*min(1,6.87/max(norm,.001),sqrt(max(0,cap*cap-z*z))/max(norm,.001))
        local f,r=df*scale,dr*scale
        -- Positive work and brake work are accounted independently. No credit for drag or impact.
        local regen=0
        local eff=hp.heat>=140 and 0 or hp.heat>=120 and .25 or hp.heat>=100 and .45 or .6
        if stop and v>0 then
            local amount=decel*scale
            local efficiency=min(eff,hand and .1 or hard and .30 or .60)
            regen=.0108*amount*max(0,v-.5*amount*dt)*efficiency*load/4
        end
        local mass=load/4
        local liftCost=drain*mass*z/9.81
        local motionCost=.0135*mass*acc*scale*(max(0,forward)+.5*acc*scale*dt)
        local turnCost=.006*mass*scale*(abs(side)+abs(yaw))
        local cost=liftCost+motionCost+turnCost
        hp.net=regen-cost
        rec=rec+regen;spent=spent+cost
        local heatIn=4*motionCost+decel*scale*1.3+norm*scale*.65+max(0,z-10)*.25
        local cooling=.045+.002*v+((s.limCooled or ((s.rhp or 0)>0 and (s.rad or 0)>0 and (s.fluid or 0)>0)) and .03 or 0)
        hp.heat=bound(hp.heat+dt*(heatIn-(hp.heat-22)*cooling),22,195)
        -- Impact on this sensor only, with a short latch for a single touchdown.
        local hit=0
        if a.gap and a.gap<.20 and h.clock>=(hp.afterHit or 0) then
            local speed=math.max(0,-a.vz,-(hp.oldVz or 0))
            if speed>3.2 then hit=math.min(36,(speed-3.2)*3.5);hp.afterHit=h.clock+.65 end
        end
        hp.oldVz=a.vz
        local wear=.003*math.max(0,z-9.81)+.0015*norm*scale+.012*math.max(0,hp.heat-140)
        E.hit(s,i,hit+dt*wear)
        local lamp=(hp.heat>=140 or not a.gap or strength==0) and 5 or hp.heat>=100 and 4
            or regen>0 and k.battery<k.capacity and 3 or acc>.35 and 2 or 1
        h.fx=10*h.fx+lamp
        heat=max(heat,hp.heat)
        f=f-friction*uf;r=r-friction*ur
        hp.force=z
        output[i]={f=f,r=r,z=z}
        vertical=vertical+z/4;ax=ax+f/4;ay=ay+r/4
        forceSpin=forceSpin+(front*r-lateral*f)/4
        tiltF=tiltF+front*z/4;tiltR=tiltR+lateral*z/4
    end
    -- No energy from a stationary car, lateral yaw or the part of a collision impulse
    -- the emitters did not produce. The chassis adapter also checks measured slowdown.
    if k.measured then
        local allowed=h.prevV and max(0,h.prevV*h.prevV-v*v)*.0054*.6*load or 0
        local offered=rec*dt
        rec=min(h.lastCredit or 0,allowed,dt*2)/dt
        h.lastCredit=offered
        h.prevV=v
    end
    h.hot=heat
    h.net=rec-spent

    return output,{f=ax,r=ay,z=vertical-9.81,p=tiltF/(1.49^2*.85),roll=tiltR/(.85^2*.85),
        angular=forceSpin/2.35,delta=h.net*dt,spent=spent,rec=rec}
end
end

local Z={slot={[5]=1,[6]=1,[7]=1,[8]=1,[9]=2,[10]=3,[11]=3,[12]=3,[13]=3,[14]=3,[15]=5,[16]=6,[17]=7,[18]=8,[19]=9,[20]=10,[21]=10,[22]=11,[23]=12},points={{X=174,Y=48,Z=22},{X=204,Y=54,Z=22},{X=235,Y=54,Z=22},{X=174,Y=76,Z=19},{X=205,Y=77,Z=19},{X=235,Y=77,Z=19},{X=174,Y=-54,Z=22},{X=205,Y=-54,Z=22},{X=235,Y=-54,Z=22},{X=174,Y=-77,Z=19},{X=205,Y=-77,Z=19},{X=235,Y=-77,Z=19}},indices={GMan1=5,GAut1=6,GSpt1=7,GTrl1=8,DLock=9,SCoil=10,SLift=11,SPneu=12,SDamp=13,SLim4=14,BDisc=15,BPads=16,EFuse=17,Lube1=18,Blow1=19,Hyb01=20,Stm01=21,HtwoO=22,Coal1=23}}
function Z.init(s)
    L.reset(s)
    for j=1,12 do s["m"..j]=0;s["h"..j]=100 end
    s.temp=s.temp or 22;s.gearSet=s.gearSet or 1;s.ride=s.ride or 1;s.stiff=s.stiff or 1;s.ev=s.ev or 0;s.brakeT=s.brakeT or 22
end
function Z.encode(s)
    local a={"M1"}
    for i=1,12 do a[#a+1]=string.format("%d:%.6f",s["m"..i],s["h"..i]) end
    a[#a+1]=string.format("C%d%d%d%d%d%d",s.ride,s.stiff,s.ev,s.gearSet,s.jammed and 1 or 0,s.tripped and 1 or 0)
    return table.concat(a," ")
end
function Z.load(s,line)
    Z.init(s)
    if not line or not line:match("^M1 ") then return end
    local a,b,c,d,e,f=line:match(" C([012])([012])([01])([12345])([01])([01])$")
    if a then s.ride,s.stiff,s.ev,s.gearSet,s.jammed,s.tripped=tonumber(a),tonumber(b),tonumber(c),tonumber(d),e=="1",f=="1" end
    local i=0
    for n,v in line:gmatch(" (%d+):([%d.]+)") do
        i=i+1;n=tonumber(n);v=tonumber(v)
        if i<=12 and (n==0 or Z.slot[n]==i) and v and v>=0 and v<=100 then s["m"..i]=n;s["h"..i]=v end
    end
end
function Z.status(s)
    local out={}
    if s.mass and s.mass>.01 then out[#out+1]="+"..math.floor(s.mass*1600).." кг" end
    if s.m1>0 then out[#out+1]=({"М","А","С","В"})[s.m1-4]..s.gearSet end
    if s.m3==14 then out[#out+1]=L.label(s) elseif s.m3>0 then out[#out+1]=string.format("%+.0f см",s.appliedLift or 0)..(s.m3==10 and (" Ж"..(1+s.stiff)) or "") end
    if s.m8>0 or s.jammed then out[#out+1]=(s.jammed or s.h8<=0) and "ЗАКЛИНИЛО" or "Масло "..math.ceil(s.h8).."%" end
    if s.m10==20 then out[#out+1]=s.source==1 and "АКБ" or "Бензин" end
    if s.m10==21 then out[#out+1]=s.source==2 and ("Вода "..math.ceil(s.h11).."%  Уголь "..math.ceil(s.h12).."%") or "Котёл выключен" end
    if s.brakeT>190 then out[#out+1]="Тормоза "..math.floor(s.brakeT).."°" end
    if s.tripped or (s.m7>0 and s.h7<=0) then out[#out+1]="ЗАМЕНИ ПРЕДОХРАНИТЕЛЬ" end
    return table.concat(out,"  ")
end
function Z.command(s,k)
    L.command(s,k)
    if not s.m1 then return end
    if s.m1==5 then
        if k=="PageUp" then s.gearSet=math.min(5,s.gearSet+1) end
        if k=="PageDown" then s.gearSet=math.max(1,s.gearSet-1) end
    end
    if k=="Home" and (s.m3==10 or s.m3==12) then s.ride=(s.ride+1)%3 end
    if k=="End" and s.m3==10 then s.stiff=(s.stiff+1)%3 end
    if k=="Insert" and s.m10==20 then s.ev=1-s.ev end
end
function Z.poll(s,pc,send)
    s.keys=s.keys or {}
    for _,key in ipairs({"PageUp","PageDown","Home","End","Insert"}) do
        local down=pc:IsInputKeyDown({KeyName=FName(key)})
        if down and not s.keys[key] and not pc.bShowMouseCursor then send(key) end
        s.keys[key]=down
    end
end
function Z.run(s,dt,on,v,gas,brake,boost,slip,battery,petrol)
    local function sat(x)return math.max(0,math.min(1,x))end
    local function unit(i)return s["h"..i]>0 and s["m"..i] or 0 end
    local function wear(i,n)
        if unit(i)>0 then s["h"..i]=math.max(0,s["h"..i]-dt*n) end
    end
    gas=on and gas or 0
    local g,sp=unit(1),unit(3)
    local mass=s.mass or 0
    local drive,burn=1/(1+mass),1+.45*mass
    local ideal=1+(v>=22 and 1 or 0)+(v>=43 and 1 or 0)+(v>=68 and 1 or 0)+(v>=96 and 1 or 0)
    if g~=5 then s.gearSet=ideal end
    if g==5 then
        local mismatch=math.abs(s.gearSet-ideal)
        drive=drive*(mismatch==0 and 1.28 or math.max(.32,1-.24*mismatch))
        burn=burn*(mismatch==0 and .94 or 1+.08*mismatch)
    elseif g==6 then burn=burn*(1-.12*sat(v/55));drive=drive*1.06
    elseif g==7 then drive=drive*(1+.24*sat((138-v)/50));burn=burn*1.14
    elseif g==8 then drive=drive*(.92+.46*sat((80-v)/50)) end
    local low=sat(1-v/60)
    if unit(2)>0 and slip then drive=drive*(1+.35*sat(1-v/55)) end
    s.brakeT=math.min(620,math.max(22,s.brakeT+dt*(brake*math.min(v,140)*1.15-(s.brakeT-22)*(.045+v*.0007+(unit(5)>0 and .105 or 0)))))
    local fade=sat((s.brakeT-(unit(6)>0 and 330 or 190))/240)
    s.stop=(unit(5)>0 and 1.26 or 1)*(unit(6)>0 and 1.12 or 1)*(1-.45*fade)/(1+.6*mass)
    wear(6,brake*v*.003*(1+fade));wear(5,brake*v*.0005)
    wear(1,gas*(.004+.012*boost+.02*sat((s.temp-100)/30)))
    wear(2,slip and gas*.025 or 0);if s.m3==14 then
        if L.live(s) then
            for i=1,4 do E.hit(s,i,dt*math.min(v,120)*.00006) end
        end
    else wear(3,math.min(v,120)*.00006) end
    if on then wear(8,.007+gas*.018+.18*sat((s.temp-103)/25)) end
    if s.m8>0 then s.jammed=s.h8==0 end
    if s.m7>0 then s.tripped=s.h7==0 end
    local electric=not s.tripped
    local active=s.m10==20 and s.ev==1
    if on and (active or sp==12 or L.live(s)) then
        local overload=sat((s.temp-105)/25)+sat((s.brakeT-240)/200)
        wear(7,.002+overload*4)
        if s.m7>0 and s.h7<=0 then s.tripped=true end
        local stress=overload*dt
        if s.m7==0 and not s.tripped then
            s.short=(s.short or 0)+stress
            if s.short>8 then s.tripped=true;s.short=0 end
        else s.short=0 end
        electric=not s.tripped
    end
    s.lift=sp==11 and 10 or sp==10 and (s.ride-1)*5 or sp==12 and electric and battery>0 and (s.ride-1)*9 or 0
    s.spring=sp==10 and (.8+.2*s.stiff) or sp==11 and 1.15 or 1
    s.damping=sp==13 and 1.6 or sp==12 and 1.25 or 1
    s.source=0
    if battery<=1 then s.ev=0 end
    if on and petrol and not s.jammed then
        if unit(10)==20 and active and battery>1 and electric then
            s.source=1;drive=drive*(1+.18*low)
        elseif unit(10)==21 and unit(11)>0 and unit(12)>0 then
            s.source=2;drive=drive*(.88+.55*low)
            wear(11,.025+gas*.105);wear(12,.018+gas*.082)
        end
    end
    s.drain=(s.source==1 and (.04+gas*.25) or 0)+(on and sp==12 and s.lift~=0 and .012 or 0)
    s.compression=unit(9)>0 and gas*low or 0
    drive=drive*(1+.35*s.compression);burn=burn*(1+.15*s.compression)
    wear(9,s.compression*.02);wear(10,s.source>0 and .008 or 0)
    s.factor=s.jammed and 0 or drive
    s.cost=s.source>0 and 0 or burn
end



local function syncRate()
    if not consumptionHost or not resourceField or not valid(cm) or not valid(car)
       or cm.CarIgnitionState~=2 or not authority() then
        if resource.owner then releaseRate() end
        return
    end
    local p=Motor.spec[mode]
    local k
    if p then
        k=Motor.rate(motorState,p,Z.s)
    else
        k=(1+.24*(boost.ready and effectiveBoost or 0))*(Z.s and Z.s.cost or 1)
    end
    if resource.owner and (not valid(resource.owner) or resource.owner:GetAddress()~=cm:GetAddress() or
        resource.field~=resourceField or sameRate(k,1)) then releaseRate() end
    if sameRate(k,1) then return end
    local current=cm[resourceField]
    if type(current)~="number" or current~=current or current<0 then return end
    if not sameRate(current,resource.written) then
        resource={owner=cm,field=resourceField,base=current}
    end
    local value=math.max(1,resource.base)*k
    if not sameRate(current,value) then
        cm[resourceField]=value
        resource.written=cm[resourceField]
    end
end
local rateWarning=false
local function updateRate()
    local ok,err=pcall(syncRate)
    if not ok and not rateWarning then
        print("[ZoneEngines] consumption: "..tostring(err).."\n");rateWarning=true
    end
end
RegisterLoadMapPreHook(function()
    pcall(releaseRate);resourceField=nil;consumptionHost=false;effectiveBoost=0
end)
local function clearBoost()
    boost.mounted=false;boost.ready=false;boost.key=nil;boost.wear=0;boost.percent=-1;spool=0;motorState.spool=0
end
-- One socket per host car. Only commit its state after the game's successful SaveGame.
local socketDir=debug.getinfo(1,"S").source:match("^@(.*[\\/])Scripts[\\/]") or "ue4ss/Mods/ZoneEngines/"
local archPath="/Game/Gameplay/Inventory/Items/Car/Engine/Engine_Speed_01/IA_Attach_Engine_Boost.IA_Attach_Engine_Boost"
local pendingHeal=0
local active,chargeLeft,saving,loaded,saveHook=nil,nil,nil,false,false
local focus,untilUp,started,wasL,wasR=false,false,nil,true,true
local hud,msg,notice,noticeEnd=nil,nil,nil,0
local function path(id) return socketDir.."T9-slot-"..tostring(id)..".txt" end
local function log(s) print("[ZoneEngines] "..tostring(s).."\n") end
local Drive={index=0,hp=100,codes={"AxFwd","AxAwd","AxVar","AxRwd"},labels={[0]="Штатный","Передний","Полный","Полный АВТО","Задний"},
    keys={"FrontLeftWheel","FrontRightWheel","RearLeftWheel","RearRightWheel"},
    down=true,untilTime=0,next=0}
function Drive.reset()
    Drive.w=nil;Drive.owner=nil;Drive.original=nil;Drive.phase="both"
    Drive.candidate=nil;Drive.hold=0;Drive.next=0;Drive.down=true;Drive.untilTime=0
end
function Drive.bind()
    if Drive.w and Drive.owner==car:GetAddress() then
        local ok=true
        for i=1,4 do if not valid(Drive.w[i]) then ok=false end end
        if ok then return true end
    end
    local w,orig,byName={},{},nil
    for i,key in ipairs(Drive.keys) do
        local wheel=car[key]
        if not valid(wheel) then
            if not byName then
                byName={}
                for _,ref in ipairs(car:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.SceneComponent"))) do
                    local component=ref:get()
                    if valid(component) then byName[component:GetFName():ToString()]=component end
                end
            end
            wheel=byName[key]
        end
        if not valid(wheel) or type(wheel.bDrive)~="boolean" then return false end
        w[i],orig[i]=wheel,wheel.bDrive
    end
    Drive.w,Drive.original,Drive.owner=w,orig,car:GetAddress()
    Drive.phase="both";Drive.hold=0;Drive.candidate=nil
    return true
end
function Drive.apply(phase)
    local w=Drive.w
    local target=phase=="stock" and Drive.original or
        {phase~="rear",phase~="rear",phase~="front",phase~="front"}
    local old={}
    for i=1,4 do old[i]=w[i].bDrive end
    local ok=pcall(function()
        for i=1,4 do
            if old[i]~=target[i] then
                w[i].bDrive=target[i]
                assert(w[i].bDrive==target[i])
            end
        end
    end)
    if not ok then
        for i=1,4 do pcall(function() w[i].bDrive=old[i] end) end
        return false
    end
    Drive.phase=phase
    return true
end
function Drive.auto(t,vc)
    if cm.CarIgnitionState~=2 or vc:GetParkingBrakeActive() or vc.BrakeInput>.05 or vc.ThrottleInput<.12 then
        Drive.candidate=nil;Drive.hold=0;return "both"
    end
    if t<Drive.hold then return Drive.phase end
    if Drive.phase~="both" then
        Drive.recheck=t+.22
        return "both"
    end
    if t<(Drive.recheck or 0) then return "both" end
    local function spin(i)
        local w=Drive.w[i]
        return math.abs(w:GetAngularVelocity())*(tonumber(w.Radius) or 1)
    end
    local front,rear=spin(1)+spin(2),spin(3)+spin(4)
    local fast,slow=math.max(front,rear),math.min(front,rear)
    -- Require sustained wheel speed divergence. Briefly unload the slipping
    -- axle, then sample again with all four wheels powered.
    if fast<100 or fast<slow*1.42+35 then Drive.candidate=nil;return "both" end
    local nextPhase=front>rear and "rear" or "front"
    if Drive.candidate~=nextPhase then Drive.candidate=nextPhase;Drive.since=t
    elseif t-Drive.since>=.16 then
        Drive.candidate=nil;Drive.hold=t+.38
        return nextPhase
    end
    return "both"
end
function Drive.note(t,text)
    Drive.text="ПРИВОД    "..text
    Drive.untilTime=t+2.6
    log(Drive.text)
end
function Drive.tick(t)
    if t<Drive.next then return end
    Drive.next=t+.045
    if not consumptionHost or not valid(car) or not valid(cm) or not valid(car.Chassis) then return end
    if Drive.index==0 and (not Drive.w or Drive.phase=="stock") then return end
    if not loaded or not authority() then return end
    local vc=car.VehicleController
    if not valid(vc) or not Drive.bind() then Drive.next=t+.5;return end
    local phase=({[0]="stock","front","both","both","rear"})[Drive.index]
    if Drive.index==3 then phase=Drive.auto(t,vc) end
    if not Drive.apply(phase) then
        Drive.note(t,"Ошибка переключения");Drive.next=t+2;return
    end

end
RegisterLoadMapPreHook(Drive.reset)



local Cool={codes={"Rad01","Int01","Rad02","Int02"},labels={"Р-1 «Поток»","И-1 «Сквозняк»","Р-2 «Каскад»","И-2 «Иней»"}}
do
local heatRates={Basic=2.45,Speed=2.85,SuperTurbo=3.25,Electric=1.65,Dizel=2.65,Rotor=3.15,Turbe=3.55,Pulse=2.4,Riteg=2.05}
local function thermal(s,running,gas,speed,boost,dt,rad,ic,rhp,ihp,grade)
    local function sat(x)return math.max(0,math.min(1,x))end
    local air,temp=s.air or 22,s.temp or 22
    local flow=sat(speed/90)
    local valve=sat((temp-74)/16)
    local leak=rad>0 and sat(1-rhp/50) or 0
    local lossRate=rad>0 and (leak*valve*.35+math.max(0,temp-105)*.018) or 0
    s.fluid=math.max(0,(s.fluid or 100)-dt*lossRate)
    local radiator=(rad==2 and .043 or rad==1 and .021 or 0)*sat(rhp/100)*s.fluid/100
    local intercooler=(ic==2 and .72 or ic==1 and .46 or 0)*sat(ihp/100)*(.55+.45*flow)
    -- Keyboard throttle stays at 1 while cruising. Measure sustained effort separately.
    local accel=(speed-(s.lastKmh or speed))/.85
    s.lastKmh=speed-accel*.85*math.exp(-dt/.85)
    s.avgGrade=(s.avgGrade or 0)+((grade or 0)-(s.avgGrade or 0))*(1-math.exp(-dt/.85))
    local climb=sat((s.avgGrade-.025)/.16)
    local demand=math.max(climb,sat((accel-.6)/9),sat((8-speed)/8))
    if not running or gas<.05 then demand=0 end
    s.effort=(s.effort or 0)+(demand-(s.effort or 0))*(1-math.exp(-dt/2.5))
    local cruise=.28+.24*flow
    local load=cruise+(1-cruise)*s.effort
    local heat=running and (1+load*(gas*(heatRates[s.engine] or 2.8)+boost*1.85)) or 0
    local loss=(running and .005 or .017)+flow*.003+valve*(.028+.018*flow+radiator)
    s.temp=math.max(22,math.min(150,temp+dt*(running and .48 or 1)*(heat-(temp-22)*loss)))
    local target=22+(s.temp-22)*.1+boost*(.35+.65*load)*(100-18*flow)*(1-intercooler)
    s.air=air+(target-air)*(1-math.exp(-dt*(.12+.08*flow+.13*intercooler)))
    s.limit=(1-.55*sat((s.air-65)/45))*(1-.65*sat((s.temp-100)/30))
    s.torque=1-.42*sat((s.temp-110)/30)
end

Cool.step=thermal
end
function Cool.load(line)
    local s={rad=0,ic=0,rhp=100,ihp=100,temp=22,air=22,fluid=100,limit=1,torque=1}
    Cool.s=s;Z.s=s;Z.init(s)
    if not line then return end
    local a,b,c,d,e,f,g=line:match("^CL1 (%d) (%d) ([%d.]+) ([%d.]+) ([%d.]+) ([%d.]+) ([%d.]+)$")
    a,b,c,d,e,f,g=tonumber(a),tonumber(b),tonumber(c),tonumber(d),tonumber(e),tonumber(f),tonumber(g)
    if (a==0 or a==1 or a==3) and (b==0 or b==2 or b==4) and c and c<=100 and d and d<=100 and e and e>=22 and e<=150 and f and f>=22 and f<=150 and g and g<=100 then
        s.rad,s.ic,s.rhp,s.ihp,s.temp,s.air,s.fluid=a,b,c,d,e,f,g
    end
end
Cool.load()
function Cool.pack()
    local s=Cool.s
    return string.format("CL1 %d %d %.6f %.6f %.4f %.4f %.4f",s.rad,s.ic,s.rhp,s.ihp,s.temp,s.air,s.fluid)
end
local function loadState(id,fresh)
    id=tonumber(id)
    if not id or id<0 then return end
    Cool.load();active=id;loaded=true;chargeLeft=nil;pendingHeal=0;started=nil;clearBoost()
    Drive.index=0;Drive.hp=100;Drive.down=true;Drive.hold=0;Drive.candidate=nil
    E.clearBank(Cool.s)
    if fresh then return end
    local f=io.open(path(id),"r") or io.open(path(id)..".bak","r")
    if f then
        local v=tonumber(f:read("*l"));local left=tonumber(f:read("*l"))
        local drive=tonumber(f:read("*l"));local hp=tonumber(f:read("*l"));Cool.load(f:read("*l"));Z.load(Cool.s,f:read("*l"));E.load(Cool.s,f:read("*l"),true);f:close()
        if hp and hp>0 and hp<=100 then Drive.hp=hp end
        if drive and Drive.labels[drive] then Drive.index=drive end
        if v and v>=0 and v<=100 then chargeLeft=v;if left and left>0 then pendingHeal=math.min(left,40,100-v) end end
    end
end
local function commit(id)
    local dst=path(id)
    local f=assert(io.open(dst..".tmp","w"))
    assert(f:write(string.format("%.9f\n%.9f\n%d\n%.9f\n",chargeLeft or -1,pendingHeal,Drive.index,Drive.hp)));assert(f:write(Cool.pack(),"\n",Z.encode(Cool.s),"\n",E.save(Cool.s,true),"\n"));assert(f:close())
    local old=io.open(dst,"r")
    if old then old:close();os.remove(dst..".bak");assert(os.rename(dst,dst..".bak")) end
    assert(os.rename(dst..".tmp",dst))
    active=id
end
local base="/Script/PenDriverPro.BaseSaveGameManager:"
saveHook=pcall(RegisterHook,base.."SaveGame",function(_,s)
    saving=tonumber(s:get())
end,function(_,ok)
    local id=saving;saving=nil
    if id and id>=0 and loaded and ok:get() and authority() then
        local success,err=pcall(commit,id)
        if not success then log(err);notice="Т-9: ошибка сохранения слота";noticeEnd=os.clock()+6 end
    end
end)
for _,fn in ipairs({"LoadGame","UserLoadGame","UserNewGame"}) do
    local fresh=fn=="UserNewGame"
    pcall(RegisterHook,base..fn,function(_,s) loadState(s:get(),fresh) end)
end
local function readSlot()
    if loaded then return true end
    local mgr=FindFirstOf("BP_SaveGameManager_C")
    if valid(mgr) then loadState(mgr:GetCurrentSlot(),false) end
    return loaded
end
local function motor()
    if not valid(cm) then return end
    local b={}
    cm:GetItemManifestationEquippedInSlot({TagName=FName("Car.Equip.Essentials.Engine")},b,{})
    if valid(b.Manifestation) then return b.Manifestation end
end
local function scanBoost(host)
    if not host or not valid(car) or not motor() or not readSlot() or not chargeLeft then clearBoost();return end
    boost.mounted=true;boost.ready=chargeLeft>0;boost.percent=math.ceil(chargeLeft)
end
local function health(it)
    local prop
    it.Archetype.Properties:ForEach(function(_,v)
        local p=v:get()
        if valid(p) and p:GetFName():ToString()=="IP_Health" then prop=p end
    end)
    local b=FindObject("BFL_ItemPropertyUtilityFns_C","Default__BFL_ItemPropertyUtilityFns_C")
    if not prop or not valid(b) then return end
    local o={{},{},{},{},{},{},{},{},{},{}}
    b:GetHealth(it,U.GetWorld(),table.unpack(o))
    local hp,mx=o[3].Health,o[4].MaxHealth
    if type(hp)=="number" and type(mx)=="number" and mx>0 and hp>=0 and hp<=mx*1.001 then
        return math.min(100,100*hp/mx),prop,mx,hp
    end
end
local function held(hand)
    if hand:GetNumItems()~=1 then return end
    for j=0,hand:GetNumSlots()-1 do
        local s=hand:GetSlot(j)
        if s:GetNumItems()==1 then
            local it=s:GetItem(0)
            if valid(it) and valid(it.Archetype) and it.Archetype:GetFullName():find("/IA_Attach_Engine_Boost.",1,true) then return it end
        end
    end
end
local function transfer(hand,take)
    if not saveHook or not readSlot() then return "Слот сохранения недоступен" end
    if not authority() or not motor() then return "Двигатель недоступен" end
    if cm.CarIgnitionState==2 then return "Заглуши двигатель" end
    if take then
        if pendingHeal>0 then return "Паста ещё застывает" end
        if not chargeLeft or hand:GetNumItems()~=0 then return "Освободи руки" end
        local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
        local a=StaticFindObject(archPath)
        if not valid(a) then pcall(LoadAsset,archPath);a=StaticFindObject(archPath) end
        if not valid(lib) or not valid(a) then return "Т-9 недоступна" end
        local it=lib:CreateItemInstance(U.GetWorld(),a,0)
        if not valid(it) then return "Не удалось снять Т-9" end
        local hp,prop,mx=health(it)
        if not hp then return "Нет данных о прочности" end
        if math.abs(hp-chargeLeft)>.00001 then
            local bits=string.unpack("<i4",string.pack("<f",mx*chargeLeft/100))
            lib:SetItemProperty(prop,it,FName("Health"),bits)
            local check=health(it)
            if not check or math.abs(check-chargeLeft)>.01 then return "Не удалось перенести прочность" end
        end
        hand:AddItem(it,true)
        if hand:GetNumItems()~=1 then return "Не удалось взять Т-9" end
        chargeLeft=nil;clearBoost();scan=-1;log("unmounted")
        return "Т-9 снята"
    end
    if chargeLeft then return "Слот занят" end
    local it=held(hand)
    if not it then return "Возьми Т-9 в руки" end
    local hp=health(it)
    if not hp then return "Нет данных о прочности" end
    local f=io.open(path(active)..".tmp","w")
    if not f then return "Нет доступа к файлу слота" end
    f:close();os.remove(path(active)..".tmp")
    hand:RemoveItem(it)
    if hand:GetNumItems()~=0 then return "Не удалось установить Т-9" end
    chargeLeft=hp;scan=-1;log("mounted "..hp)
    return "Т-9 установлена"
end

-- Shared handler for additional sockets. Standard engine slots stay native.
local Mount={install=1.5,remove=1.2}
local rot={Pitch=0,Yaw=0,Roll=0}
local function sound(event,point)
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if not valid(ak) then return end
    if event:sub(1,6)=="paste_" then
        local name="sfx_tool_kit_body_repair_"..event:sub(7)
        local ev=StaticFindObject("/Game/WwiseAudio/Events/Tools/bodyRepair_kit/"..name.."."..name)
        if valid(ev) then ak:PostEventAtLocation(ev,point,rot,"",U.GetWorldContextObject()) end
        return
    end
    local name="sfx_station_car_"..event
    local ev=StaticFindObject("/Game/WwiseAudio/Events/Props/garage/stations/carPartInstall/"..name.."."..name)
    if valid(ev) then ak:PostEventAtLocation(ev,point,rot,"",U.GetWorldContextObject())
    else ak:PostEventAtLocationByName(name,point,rot,U.GetWorldContextObject()) end
end
local function fx(name,p,once)
    local lib=StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary")
    if not valid(lib) then return end
    local path="/Game/VFX/Systems/CarItemInstall/"..name.."."..name
    local effect=StaticFindObject(path)
    if not valid(effect) then pcall(LoadAsset,path);effect=StaticFindObject(path) end
    if valid(effect) then
        return lib:SpawnSystemAtLocation(U.GetWorldContextObject(),effect,p,rot,{X=1,Y=1,Z=1},true,true,0,false)
    end
end
local function puttyInHand(hand)
    if hand:GetNumItems()~=1 then return end
    for j=0,hand:GetNumSlots()-1 do
        local slot=hand:GetSlot(j)
        if slot:GetNumItems()==1 then
            local it=slot:GetItem(0)
            if valid(it) and valid(it.Archetype) and it.Archetype:GetFullName():find(
                "/IA_Tool_Target_Consumable_PatchKit.IA_Tool_Target_Consumable_PatchKit",1,true) then return it end
        end
    end
end
local function repairComponent(item,toolClass)
    local cls=StaticFindObject("/Game/Gameplay/Inventory/GenericItemProperties/Components/BP_DurabilityComponent.BP_DurabilityComponent_C")
    if not valid(cls) then return end
    for _,tool in ipairs(FindAllOf(toolClass or "BP_Tool_Target_Consumable_PatchKit_C") or {}) do
        if valid(tool) then
            local c=tool:GetComponentByClass(cls)
            if valid(c) then
                local obj=tool.Instance
                if not valid(obj) then obj=c.ItemInstance end
                if valid(obj) and obj:GetAddress()==item:GetAddress() then
                    if valid(tool.TargetedActor) then return nil,"Смести прицел на Т-9" end
                    return c,nil,tool
                end
            end
        end
    end
end
local function doses(item)
    local lib=FindObject("BFL_ItemPropertyUtilityFns_C","Default__BFL_ItemPropertyUtilityFns_C")
    if not valid(lib) then return end
    local d={}
    lib:GetDurability(item,U.GetWorld(),{},{},d,{},{})
    return d.Durability
end
local torches={
    Basic={class="BP_Tool_Target_Healer_Basic_C",gain=1},
    Tutorial={class="BP_Tool_Target_Healer_Basic_C",gain=1},
    T2={class="BP_Tool_Target_Healer_T2a_C",gain=1.5}
}
local function torchInHand(hand)
    if hand:GetNumItems()~=1 then return end
    for j=0,hand:GetNumSlots()-1 do
        local s=hand:GetSlot(j)
        if s:GetNumItems()==1 then
            local item=s:GetItem(0)
            if valid(item) and valid(item.Archetype) then
                local kind=item.Archetype:GetFullName():match("/IA_Tool_Target_Healer_(%w+)%.")
                if torches[kind] then return item,torches[kind] end
            end
        end
    end
end
local function torchFeedback(p)
    local lib=StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary")
    local spark=StaticFindObject("/Game/VFX/Items/Tools/Healer/NS_Healer_Spark.NS_Healer_Spark")
    if valid(lib) and valid(spark) then
        return lib:SpawnSystemAtLocation(U.GetWorldContextObject(),spark,p,rot,{X=.65,Y=.65,Z=.65},true,true,0,false)
    end
end
local function beginTorch(t,id,item,profile,p)
    local comp,err,tool=repairComponent(item,profile.class)
    if not valid(comp) then return err or "Лампа ещё не готова" end
    local n=doses(item)
    if not n or n<=0 then return "Лампа пуста" end
    started={torch=profile,id=id,part=item:GetAddress(),tool=tool,comp=comp,count=n,time=t,p=p}
end
local function torchStep(job,t,item,hand)
    if not valid(job.tool) or not valid(job.comp) or valid(job.tool.TargetedActor) then
        return "Смести прицел на Т-9"
    end
    local steps=math.min(3,math.floor((t-job.time+.000001)*10))
    if steps<1 then return end
    job.time=math.max(job.time+steps*.1,t-.09999)
    -- Never charge again for a tick already handled by the game's tool.
    if doses(item)~=job.count then return "Отпусти ЛКМ и наведи на Т-9" end
    local paid,empty={},{}
    local cost=math.min(job.count,steps,math.ceil((100-chargeLeft)/job.torch.gain))
    if cost<=0 then return "Ремонт завершён" end
    job.comp["Reduce Durability"](job.comp,cost,paid,empty)
    local used=paid["Amount Emptied"]
    if not used or used<=0 then
        local remaining=torchInHand(hand)
        if remaining and remaining:GetAddress()==job.part then
            local left=doses(remaining)
            if left then used=job.count-left end
        elseif empty.Empty==true and hand:GetNumItems()==0 then used=job.count end
    end
    if not used or used<=0 or used>cost then return "Лампа недоступна" end
    job.count=job.count-used
    local broken=chargeLeft<=0
    chargeLeft=math.min(100,chargeLeft+job.torch.gain*used)
    if broken then scan=-1 end
    if chargeLeft>=100 then return "Т-9 отремонтирована" end
    if job.count<=0 or empty.Empty==true then return "Лампа пуста" end
    if not job.lit then
        job.lit=true
        local ok,c=pcall(torchFeedback,job.p)
        if ok then job.fx=c end
    end
end

local function beginPaste(t,id,item,point)
    local c,err=repairComponent(item)
    if not valid(c) then return err or "Паста ещё не готова" end
    local n=doses(item)
    if not n or n<=0 then return "Паста закончилась" end
    started={repair=true,time=t,duration=1,id=id,part=item:GetAddress(),count=n,p=point}
    pcall(sound,"paste_start",point)
end
local function applyPaste(job,hand)
    local it=puttyInHand(hand)
    local engine=motor()
    if not valid(it) or it:GetAddress()~=job.part or not engine or engine:GetAddress()~=job.id
        or not chargeLeft or chargeLeft>=100 or pendingHeal>0 or not authority()
        or cm.CarIgnitionState==2 or doses(it)~=job.count then return "Ремонт отменён" end
    local comp,err=repairComponent(it)
    if not valid(comp) then return err or "Паста недоступна" end
    local spent,empty={},{}
    comp["Reduce Durability"](comp,1,spent,empty)
    local accepted=spent["Amount Emptied"]==1
    if not accepted then
        local remaining=puttyInHand(hand)
        if remaining and remaining:GetAddress()==job.part then
            accepted=doses(remaining)==job.count-1
        elseif job.count==1 and hand:GetNumItems()==0 then
            accepted=empty.Empty==true
        end
    end
    if not accepted then return "Не удалось нанести пасту" end
    pendingHeal=math.min(40,100-chargeLeft)
    return nil
end
local function healTurbo(dt)
    if pendingHeal<=0 or not chargeLeft or not consumptionHost or not valid(car) then return end
    local amount=math.min(pendingHeal,dt*40/3)
    local broken=chargeLeft<=0
    chargeLeft=math.min(100,chargeLeft+amount)
    pendingHeal=math.max(0,pendingHeal-amount)
    if pendingHeal<.000001 or chargeLeft>=100 then pendingHeal=0 end
    if broken or pendingHeal==0 then scan=-1 end
end

function Mount.stop(success)
    local job=started;started=nil
    if not job then return end
    if job.torch then
        pcall(function()
            if valid(job.fx) then job.fx:Deactivate() end
        end)
        if success then
            pcall(function()
                local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
                local ev=StaticFindObject("/Game/WwiseAudio/Events/Tools/torch/sfx_tool_torch_fix_complete.sfx_tool_torch_fix_complete")
                if valid(ak) and valid(ev) then ak:PostEventAtLocation(ev,job.p,rot,"",U.GetWorldContextObject()) end
            end)
        end
        return
    end
    if job.repair then pcall(sound,success and "paste_gooSplat" or "paste_start_cancel",job.p);return end
    pcall(sound,"install_stop",job.p)
    pcall(function() if valid(job.fx) then job.fx:Deactivate() end end)
    if success then
        pcall(sound,job.take and "uninstall_end" or "install_end",job.p)
        if not job.take then pcall(fx,"NS_InstallComplete",job.p,true) end
    end
end
function Mount.begin(t,take,p,id,part)
    started={time=t,take=take,p=p,id=id,part=part,duration=take and Mount.remove or Mount.install}
    pcall(sound,"install",p)
    local ok,c=pcall(fx,"NS_EmptyInstall_Loop",p,false)
    if ok then started.fx=c end
end
-- Use separate instances so the base game's engine prompt stays untouched.
local nativeUI={}
local function clearNative()
    local prev=nativeUI
    nativeUI={}
    if valid(prev.root) then prev.root:RemoveFromParent() end
end

local function mountHUD(pc,title,action,progress,hp)
    if valid(hud) then hud:RemoveFromParent();hud=nil;msg=nil end
    local panel=nativeUI
    if not valid(panel.root) or not panel.root:IsInViewport() then
        clearNative()
        panel=nativeUI
        local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        local root=lib:Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
        assert(valid(root) and valid(root.WidgetTree),"mount canvas")
        panel.root=root
        local tree=root.WidgetTree
        local seq=0
        local function make(c)
            seq=seq+1
            return StaticConstructObject(StaticFindObject("/Script/UMG."..c),tree,FName("MountCard"..seq))
        end
        local function game(path)
            local name=path:match("([^/]+)$")
            local cls=StaticFindObject("/Game/UI/"..path.."."..name.."_C")
            if not valid(cls) then return nil end
            local obj=lib:Create(pc,cls,pc)
            if valid(obj) then return obj end
        end
        local canvas=make("CanvasPanel");tree.RootWidget=canvas
        local row,col=make("HorizontalBox"),make("VerticalBox")
        local cream={R=.883,G=.915,B=.646,A=1}
        local ink={R=.008,G=.011,B=.009,A=.93}
        local function border(child,c,x,y)
            local b=make("Border")
            b:SetPadding({Left=x,Top=y,Right=x,Bottom=y});b:SetBrushColor(c)
            if child then b:SetContent(child) end
            return b
        end
        local function label(pt)
            local t=make("TextBlock");local f=t.Font;f.Size=pt
            local font=StaticFindObject("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
            if valid(font) then f.FontObject=font end
            t:SetFont(f);t:SetColorAndOpacity({SpecifiedColor=cream,ColorUseRule=0})
            t:SetShadowOffset({X=1,Y=1});t:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
            return t
        end
        local function line(width,height)
            local box=make("SizeBox")
            box:SetWidthOverride(width);box:SetHeightOverride(height)
            local strip=make("HorizontalBox");box:SetContent(strip)
            local fill=make("SizeBox");fill:SetWidthOverride(0);fill:SetHeightOverride(height)
            local paint=border(nil,cream,0,0);fill:SetContent(paint)
            strip:AddChildToHorizontalBox(fill)
            local frame=border(border(box,ink,2,2),cream,1,1)
            frame:SetVisibility(1)
            return function(value)
                frame:SetVisibility(value~=nil and 3 or 1)
                if value~=nil then
                    fill:SetWidthOverride(width*value)
                    paint:SetVisibility(value>0 and 3 or 1)
                    if height>4 then
                        paint:SetBrushColor(value<=.2 and {R=.92,G=.26,B=.05,A=1} or cream)
                    end
                end
            end,frame
        end
        local ok,bind=pcall(game,"InputWidget/UMG_BindKeyIconPrompts")
        if ok and bind then
            panel.bind=bind
            bind.ActionBind=FName(action or "ToolPrimaryUse")
            bind.ForHoldPress=true;bind.AlwaysVisible=true
            row:AddChildToHorizontalBox(bind):SetVerticalAlignment(2)
        end
        panel.key=label(16)
        local keys=make("VerticalBox")
        keys:AddChildToVerticalBox(border(border(panel.key,ink,7,3),cream,1,1)):SetHorizontalAlignment(2)
        local step,bar=line(53,3);panel.step=step
        keys:AddChildToVerticalBox(bar):SetPadding({Left=0,Top=3,Right=0,Bottom=0})
        panel.keys=keys;keys:SetVisibility(1)
        row:AddChildToHorizontalBox(keys):SetVerticalAlignment(2)
        local cell=row:AddChildToHorizontalBox(col)
        cell:SetVerticalAlignment(2);cell:SetPadding({Left=8,Top=0,Right=0,Bottom=0})
        local ready,info=pcall(game,"Inventory/ItemWidgets/HighlightWidget/UMG_HighlightWidget_BasicInfo_HUD")
        if ready and info then
            panel.info=info
            col:AddChildToVerticalBox(info)
        end
        panel.label=label(16)
        panel.caption=border(panel.label,ink,9,4);panel.caption:SetVisibility(1)
        col:AddChildToVerticalBox(panel.caption)
        local health,track=line(178,7);panel.health=health
        col:AddChildToVerticalBox(track):SetHorizontalAlignment(1)
        local slot=canvas:AddChildToCanvas(row)
        slot:SetAnchors({Minimum={X=.5,Y=.5},Maximum={X=.5,Y=.5}})
        slot:SetAlignment({X=.5,Y=0});slot:SetPosition({X=0,Y=62});slot:SetAutoSize(true)
        canvas:SetVisibility(3);root:SetVisibility(3);root:AddToViewport(17000)
        if panel.info then
            pcall(function() info:SetIconVisible(false) end)
            pcall(function() info:SetCriticalIconVisible(false) end)
            pcall(function() info:SetCheckboxVisible(false,false) end)
            pcall(function() info:SetBatteryFuelInfo(false) end)
        end
        if panel.bind then pcall(function() bind:SetListenForEvents(false) end) end
    end
    local pct=hp and math.max(0,math.min(1,hp/100)) or nil
    local held=action and progress and math.max(0,math.min(1,progress)) or nil
    local bind=panel.bind
    if bind then
        local ok=pcall(function()
            if action and action~=panel.action then
                bind.ActionBind=FName(action)
                bind["Set Action Bind"](bind)
                bind["Set Show Hold"](bind)
                pcall(function() bind["Set Bind Icon Visible"](bind,true) end)
            end
            bind:SetVisibility(action and 3 or 1)
            bind["Set Held Percent"](bind,held or 0)
        end)
        if not ok then
            pcall(function() bind:SetVisibility(1) end)
            panel.bind=nil
        end
    end
    local manual=action and not panel.bind
    panel.keys:SetVisibility(manual and 3 or 1)
    if manual then panel.key:SetText(FText(action=="SwapEquipment" and "R" or "ЛКМ")) end
    panel.step(manual and held or nil)
    panel.action=action
    local info=panel.info
    if info and panel.text~=title then
        if not pcall(function() info:SetTitleText(FText(title)) end) then
            pcall(function() info:SetVisibility(1) end)
            panel.info=nil;info=nil
        end
    end
    if not info then
        panel.caption:SetVisibility(3)
        if panel.text~=title then panel.label:SetText(FText(title)) end
    end
    panel.text=title
    if panel.lastHealth~=pct or not panel.initialized then
        panel.initialized=true;panel.lastHealth=pct
        local ok=info and pcall(function()
            local group=info.HealthDurabilityBar
            assert(valid(group) and valid(group.HealthBar))
            group:SetVisibility(pct and 3 or 1)
            if not pct then return end
            if valid(info.HealthAndSEs) then info.HealthAndSEs:SetVisibility(3) end
            if valid(group.BreakBar) then group.BreakBar:SetVisibility(1) end
            group.HealthBar:SetVisibility(3)
            group.HealthBar:SetPercent(pct)
            pcall(function()
                local out={};group:GetHealthColor(pct,out)
                if out.Color then group.HealthBar:SetForegroundColor(out.Color) end
            end)
        end)
        if not ok and info then pcall(function() info.HealthDurabilityBar:SetVisibility(1) end) end
        panel.health(not ok and pct or nil)
    end
end

local function hide()
    clearNative()
    if valid(hud) then hud:RemoveFromParent() end
    hud=nil;msg=nil
end
local function prompt(pc,s)
    clearNative()
    if not s then hide();return end
    if not valid(hud) or not valid(msg) or not hud:IsInViewport() then
        hide()
        local w=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
        if not valid(w) or not valid(w.WidgetTree) then return end
        local tree=w.WidgetTree
        local function make(c) return StaticConstructObject(StaticFindObject("/Script/UMG."..c),tree,FName("T9"..c)) end
        local canvas=make("CanvasPanel");tree.RootWidget=canvas
        local box=make("Border");box:SetBrushColor({R=.008,G=.011,B=.009,A=.96})
        box:SetPadding({Left=18,Top=10,Right=18,Bottom=10})
        msg=make("TextBlock");local font=msg.Font;font.Size=16
        local face=StaticFindObject("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
        if valid(face) then font.FontObject=face end
        msg:SetFont(font)
        msg:SetColorAndOpacity({SpecifiedColor={R=.883,G=.915,B=.646,A=1},ColorUseRule=0})
        box:SetContent(msg)
        local slot=canvas:AddChildToCanvas(box)
        slot:SetAnchors({Minimum={X=.5,Y=.68},Maximum={X=.5,Y=.68}})
        slot:SetAlignment({X=.5,Y=.5});slot:SetAutoSize(true)
        canvas:SetVisibility(3);w:SetVisibility(3);w:AddToViewport(17000);hud=w
    end
    msg:SetText(FText(s))
end
-- World instruments have no viewport, input handling, or simulation authority.
do
    local ok,mod=pcall(require,"zecluster")
    if ok then Cool.cluster=mod else log("instruments unavailable "..tostring(mod)) end
end
RegisterLoadMapPreHook(function()
    Cool.next=0
    if Cool.cluster then Cool.cluster.travel() end
end)
-- Cached, read-only instrument inputs. Never sample the tank delta: refills,
-- leaks and fuel synthesis do not measure what the engine is consuming.
do
    local meter,retryAt=nil,0
    local stock={
        Basic={base=128,knee=42,draw=.065,idle=.005},
        Speed={base=196,knee=55,draw=.104,idle=.0105},
        SuperTurbo={base=304,knee=68,draw=.143,idle=.01125},
        Electric={base=234,knee=45,draw=.6,idle=.0075}
    }
    local function number(x)
        return type(x)=="number" and x==x and math.abs(x)<100000
    end
    local function sink(t)
        if t<retryAt then return end
        if not valid(meter) then
            local resources=FindFirstOf("BP_ResourceManager_C")
            if valid(resources) then meter=resources.FuelRate end
        end
        if not valid(meter) then retryAt=t+1;return end
        local v=meter:GetSinkRate()
        if number(v) and math.abs(v)<10 then return math.abs(v) end
    end
    local function demand(vc)
        local braking={}
        local value=vc:GetTotalDemandedForce(braking,true)
        if braking.bIsBraking then return 0 end
        if number(value) then return math.abs(value)*.5/.35 end
    end
    local function read(s,t,boostLevel)
        local p=Motor.spec[mode]
        local cfg=p or stock[s.engine]
        local vc=car.VehicleController
        if not cfg or not resourceField or not valid(vc) then return end
        local battery=resourceField=="EngineLIMMultiplier"
        local gas=clamp(tonumber(vc.ThrottleInput) or 0)
        local stop=vc:GetParkingBrakeActive() or (tonumber(vc.BrakeInput) or 0)>.05
        local idle=stop or s.jammed or L.live(s)
        local ok,k=pcall(demand,vc)
        -- Same mapping as BP_CarPart_Engine_Base. The game uses an
        -- unclamped lerp, and switches to the idle draw under braking.
        local load=ok and number(k) and k or gas
        if stop then load=0 end
        local flow
        if not battery then
            local hit,value=pcall(sink,t)
            if hit then flow=value else meter=nil;retryAt=t+6 end
        end
        if flow==nil then
            flow=(cfg.idle+(cfg.draw-cfg.idle)*load)*math.max(1,tonumber(cm[resourceField]) or 1)
        end
        local power=0
        if not idle then
            if p and p==motorState.spec then
                power=motorState.shaftHp or 0
            elseif not p and gas>.02 then
                local vel=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
                local f=car:GetActorForwardVector()
                local speed=math.max(0,vel.X*f.X+vel.Y*f.Y+vel.Z*f.Z)*.036
                local extra=156*(boostLevel or 0)*speed/135.69975
                power=cfg.base*gas*clamp(speed/cfg.knee)+extra
            end
        end
        s.shaftHp=power
        s.motorFlow=flow
        s.batteryDrive=battery
    end
    function Cool.readMeter(s,t,boostLevel)
        s.shaftHp,s.motorFlow,s.batteryDrive=nil,nil,nil
        local ok,err=pcall(read,s,t,boostLevel)
        if not ok and not Cool.meterWarning then
            log("dashboard inputs "..tostring(err));Cool.meterWarning=true
        end
    end
    RegisterLoadMapPreHook(function()meter=nil;retryAt=0;Cool.meterWarning=nil end)
end

function Cool.instruments(t,boostLevel)
    if not Cool.cluster or t<(Cool.next or 0) then return end
    Cool.next=t+.20
    if not valid(car) or not valid(cm) or not valid(car.Chassis) then return end
    local s=Cool.s
    local status=""
    if consumptionHost and cm.CarIgnitionState==2 then
        Cool.readMeter(s,t,boostLevel)
        status=Z.status(s)
        if boost.mounted and not boost.ready then status="Т-9 ОТКЛЮЧЁН  "..status end
        if status=="" then
            local motor=({[0]="УНИВЕРСАЛ","ДИЗЕЛЬ Д-42","ГТ-9","РОТОРНЫЙ Р-3","ЛИМ","РИТЭГ"})[mode] or "УНИВЕРСАЛ"
            status=motor.."  /  "..(Drive.labels[Drive.index] or "Штатный").." привод"
        end
    end
    Cool.cluster.primary(car,car.Chassis,U.GetPlayerController(),s,cm.CarIgnitionState==2,
        boost.mounted and boostLevel or nil,status,t,consumptionHost)
end
-- AC_CarHandling initializes SuspensionDefaults in FL,FR,RL,RR order and
-- UpdateSuspensionNoise computes each wheel's live suspension travel from
-- that array every frame. Leave the live distances entirely to the game.
do
    local tune,inspectAt,warning=nil,0,false
    local function step(a,b,amount)
        if math.abs(b-a)<=amount then return b end
        return a+(b>a and amount or -amount)
    end
    local function apply(s,t,dt)
        local height=s.lift or 0
        local spring=s.spring or 1
        -- Cargo affects acceleration. Only a fitted mechanical suspension
        -- may tune damping. Restore the OEM damper on removal/failure.
        local tuned=(s.m3 or 0)>=10 and s.m3<=13 and (s.h3 or 0)>0
        local damping=(s.damping or 1)+(tuned and .22*(s.mass or 0) or 0)
        if not tune and height==0 and spring==1 and damping==1 then
            s.appliedLift=0
            return
        end
        local id=car:GetAddress()
        if tune and tune.car==id and tune.height==height and tune.spring==spring
            and tune.damping==damping and t<inspectAt then
            s.appliedLift=tune.height
            return
        end
        local handling=car.AC_CarHandling
        if not valid(handling) then return end
        local defaults=handling.SuspensionDefaults
        if not defaults or #defaults~=4 then return end
        local owner=handling:GetAddress()
        local wheels={handling.Wheel_FL,handling.Wheel_FR,handling.Wheel_RL,handling.Wheel_RR}
        -- The class default has four zeroes until InitializeComponent has run.
        -- Never learn a baseline from transient wheel travel or partially bound wheels.
        for i=1,4 do
            local w=wheels[i]
            if not valid(w) or not (defaults[i]>0 and defaults[i]<500)
                or not (w.SuspensionSpring>0 and w.SuspensionDamper>0) then return end
        end
        if not tune or tune.car~=id or tune.owner~=owner then
            tune={car=id,owner=owner,height=0,spring=1,damping=1,base={}}
        end
        local q=tune
        local elapsed=math.min(math.max(dt,0),.05)
        if elapsed==0 then return end
        local lift=step(q.height,height,12*elapsed)
        local k=step(q.spring,spring,.6*elapsed)
        local c=step(q.damping,damping,1.2*elapsed)
        for i=1,4 do
            local w=wheels[i]
            local old=q.base[i]
            if not old or old.wheel~=w:GetAddress() then
                -- Replacing a wheel can leave the car's baseline array intact.
                local travel=old and old.travel or defaults[i]
                q.base[i]={wheel=w:GetAddress(),travel=travel,spring=w.SuspensionSpring,damper=w.SuspensionDamper}
            end
        end
        for i=1,4 do
            local base=q.base[i]
            local dist=base.travel+lift
            if math.abs(defaults[i]-dist)>.0001 then
                defaults[i]=dist
                assert(math.abs(defaults[i]-dist)<.0001,"suspension baseline unavailable")
            end
            local w=wheels[i]
            local force,resist=base.spring*k,base.damper*c
            if math.abs(w.SuspensionSpring-force)>.0001 then w.SuspensionSpring=force end
            if math.abs(w.SuspensionDamper-resist)>.00001 then w.SuspensionDamper=resist end
        end
        q.height,q.spring,q.damping=lift,k,c
        s.appliedLift=lift
        if lift==height and k==spring and c==damping then
            inspectAt=t+.65
            if q.report~=height then
                q.report=height
                log(string.format("ride settled %+.1f cm, native travel %.1f/%.1f/%.1f/%.1f",height,defaults[1],defaults[2],defaults[3],defaults[4]))
            end
            if height==0 and spring==1 and damping==1 then tune=nil end
        else
            inspectAt=0
        end
    end
    function Z.ride(s,t,dt)
        if not consumptionHost or not valid(car) or t<(s.retryRide or 0) then return end
        local ok,err=pcall(apply,s,t,dt)
        if not ok then
            s.retryRide=t+2
            if not warning then log("suspension "..tostring(err));warning=true end
        end
    end
    RegisterLoadMapPreHook(function()tune=nil;inspectAt=0;warning=false end)
end
-- Main vehicle: act only on the currently simulated chassis, in the game thread.
do
local function xyz(x,y,z)return {X=x,Y=y,Z=z}end
local function dot(v,x,y)return v.X*x+v.Y*y end
local function clamp(x,l,r)return math.min(r,math.max(l,x))end
local function finite(x)return type(x)=="number" and x==x and math.abs(x)<1e8 end
local function seated(pc)
    if not valid(pc) or not valid(pc.Pawn) then return false end
    if pc.Pawn:GetAddress()==car:GetAddress() then return true end
    local p=pc.Pawn:GetAttachParentActor()
    return valid(p) and p:GetAddress()==car:GetAddress()
end
local function ignored(pc)
    local actors={car}
    if valid(pc) and valid(pc.Pawn) then actors[#actors+1]=pc.Pawn end
    local list={}
    car:GetAttachedActors(list,true)
    for _,ref in ipairs(list) do
        local a=ref:get()
        if valid(a) then actors[#actors+1]=a end
    end
    return actors
end
local function sample(s,ctrl,h,pc,dt,on,vc)
    local body=car.Chassis
    if not valid(body) or not body.BodyInstance.bSimulatePhysics or not valid(vc) or not authority() then
        L.fault(s,"Нет физики кузова");return
    end
    local bone=FName("None")
    local up=car:GetActorUpVector()
    local mass=tonumber(body:GetMass())
    if up.Z<.5 or not finite(mass) or mass<100 or mass>12000 then L.fault(s,"Посадка");return end
    local battery=tonumber(cm.AggregateBatteryCurrent)
    local cap=tonumber(cm.AggregateBatteryMax)
    if not finite(cap) or not finite(battery) or cap<=0 then L.fault(s,"Проверь АКБ");return end
    local front=car:GetActorForwardVector()
    local side=car:GetActorRightVector()
    local base=body:K2_GetComponentLocation()
    local com=body:GetCenterOfMass(bone)
    local dir=math.sqrt(front.X^2+front.Y^2)
    if dir<.2 then L.fault(s,"Крен");return end
    local fx,fy=front.X/dir,front.Y/dir
    local offset=xyz(com.X-base.X,com.Y-base.Y,com.Z-base.Z)
    local frontRatio=clamp((dot(offset,fx,fy)+100.5)/298,.22,.78)
    local rightRatio=clamp((dot(offset,-fy,fx)+85)/170,.27,.73)
    local vel=body:GetPhysicsLinearVelocity(bone)
    local w=body:GetPhysicsAngularVelocityInDegrees(bone)
    local drive=ctrl and on and not pc.bShowMouseCursor
    if not drive and h.request then L.fault(s,"Сядь за руль");return end
    local function key(code)return drive and pc:IsInputKeyDown({KeyName=FName(code)}) end
    local rawBrake,rawGo=key("S"),key("W")
    if rawBrake or rawGo then h.keyUntil=h.clock+.45 end
    local analog=drive and h.clock>=(h.keyUntil or 0)
    local gas=rawBrake and -1 or rawGo and 1 or analog and vc.BrakeInput>.12 and -1 or analog and vc.ThrottleInput>.12 and 1 or 0
    local turn=key("A") and -1 or key("D") and 1 or drive and (tonumber(vc.SteerInput) or 0) or 0
    local k={enabled=ctrl and on,gas=gas,brake=key("SpaceBar") or vc:GetParkingBrakeActive(),turn=turn,
        engine=s.engine,battery=battery,capacity=cap,yaw=math.rad(w.Z),measured=true,
        forward=dot(vel,fx,fy)/100,right=dot(vel,-fy,fx)/100,legs={}}
    local sys=U.GetKismetSystemLibrary()
    local context,ignore=U.GetWorldContextObject(),ignored(pc)
    local blank={R=0,G=0,B=0,A=0}
    for i,q in ipairs(L.points) do
        local x,y=q[1]*100,q[2]*100
        local p=xyz(base.X+x*front.X+y*side.X,base.Y+x*front.Y+y*side.Y,base.Z+x*front.Z+y*side.Z)
        local v=body:GetPhysicsLinearVelocityAtPoint(p,bone)
        local hit={}
        local ok=sys:LineTraceSingle(context,xyz(p.X,p.Y,p.Z+5),xyz(p.X,p.Y,p.Z-373),0,false,ignore,0,hit,true,blank,blank,0)
        local gap=ok and (p.Z-hit.ImpactPoint.Z-72)/100 or nil
        local weight=4*(x>0 and frontRatio or 1-frontRatio)*(y>0 and rightRatio or 1-rightRatio)
        k.legs[i]={p=p,gap=gap,vz=v.Z/100,weight=weight}
    end
    local out,r=L.solve(s,k,dt)
    if not out then return end
    -- Debit actual game batteries first. Meter exact net energy, never reward a failed impulse.
    if r.delta<0 then cm["Drain All Batteries"](cm,math.min(battery,-r.delta),{},{}) end
    local scale=mass*25*dt
    for i,a in ipairs(out) do
        local j=xyz((a.f*fx-a.r*fy)*scale,(a.f*fy+a.r*fx)*scale,a.z*scale)
        if not finite(j.X) or not finite(j.Y) or not finite(j.Z) then error("LIM: invalid impulse") end
        if j.X~=0 or j.Y~=0 or j.Z~=0 then body:AddImpulseAtLocation(j,k.legs[i].p,bone) end
    end
    if r.delta>0 then
        local add=math.min(math.max(0,cap-battery),r.delta)
        if add>0 then
            local paid={}
            cm:ChargeAllBatteries(add,paid,{})
            h.net=clamp(tonumber(paid.AmountCharged) or 0,0,add)/dt
        else h.net=0 end
    end
    if ctrl and (not h.nextLog or h.clock>=h.nextLog) then
        h.nextLog=h.clock+5
        log(string.format("LIM-4 supports %d/4  battery %.2f/%.2f  height %.0fcm  net %+.3f/s",4-h.lost,battery,cap,h.height*100,h.net))
    end
end
function L.main(s,dt,on,vc)
    if s.m3~=14 then if s.lim then L.reset(s) end;return end
    E.tick(s,dt)
    L.idle(s,dt)
    local h=s.lim
    if not h or not (h.on or h.request) or dt<=0 then return end
    local pc=U.GetPlayerController()
    local ok,err=pcall(function()
        if U.GetGameplayStatics and U.GetGameplayStatics():IsGamePaused(U.GetWorldContextObject())==true then return end
        sample(s,seated(pc),h,pc,dt,on,vc)
    end)
    if not ok then
        L.fault(s,"Ошибка поля")
        log("LIM-4 stopped: "..tostring(err))
    end
end
RegisterLoadMapPreHook(function()L.reset(Cool.s)end)
end

-- Sample the game's own contacts on the authority. Never reposition meshes,
-- edit live travel, add downforce, or make an airborne wheel produce thrust.
do
    local prev,reportAt,retryAt=nil,0,0
    local function clear()
        prev=nil
        Drive.road=nil
    end
    Drive.clearRoad=clear
    RegisterLoadMapPreHook(function()
        clear()
        reportAt,retryAt=0,0
    end)

    local function readRoad()
        if not Drive.bind() then return end
        local driven,grip,touch,mask=0,0,0,0
        local nx,ny,nz=0,0,0
        for i=1,4 do
            local w=Drive.w[i]
            local power=w.bDrive
            if power then driven=driven+1 end
            -- PartProperty_Wheel locks the visual offset on an empty slot.
            if not w.bLockSuspensionVisualOffset then
                local hit=w:GetWheelTrace()
                local blocked=hit.bBlockingHit
                if type(blocked)~="boolean" then
                    local time=hit.Time
                    assert(type(time)=="number","missing wheel trace")
                    blocked=time>=0 and time<1
                end
                if blocked and not hit.bStartPenetrating then
                    local n=hit.ImpactNormal
                    if n.Z>.32 then
                        touch=touch+1
                        mask=mask|(1<<(i-1))
                        if power then
                            grip=grip+1
                            nx,ny,nz=nx+n.X,ny+n.Y,nz+n.Z
                        end
                    end
                end
            end
        end
        return driven,grip,touch,mask,nx,ny,nz
    end

    function Drive.sampleRoad(s,t,dt,forward,vel,gas,brake)
        Drive.road=nil
        if dt<=0 or (gas<=.02 and brake<=.05) or t<retryAt then clear();return end
        local ok,driven,grip,touch,mask,nx,ny,nz=pcall(readRoad)
        if not ok or not driven then
            clear()
            if not ok then
                retryAt=t+10
                log("Wheel trace unavailable, using native propulsion: "..tostring(driven))
            end
            return
        end
        local id=car:GetAddress()
        if not prev or prev.id~=id or t-prev.t>.10 or t<=prev.t then
            prev={id=id,t=t,share=0,mask=mask,since=t,changes=0,slow=0}
        end
        local q=prev
        local speed=vel.X*forward.X+vel.Y*forward.Y+vel.Z*forward.Z
        local planar=math.sqrt(vel.X*vel.X+vel.Y*vel.Y)
        local active=gas>.02 and brake<=.05 and speed>=-20 and not s.jammed
        local gain=0
        if active and q.speed and grip>0 and mask==q.mask and q.driven==driven then
            -- Compare against the last post-correction speed. Never take
            -- engine load out of existing momentum or a downward bounce.
            gain=math.max(0,math.min(speed,speed-q.speed,planar-q.planar))
        end
        if t-q.since>.5 then q.changes=0;q.since=t end
        if q.mask~=mask then q.changes=q.changes+1 end
        q.slow=(active and gas>.55 and math.abs(speed)<35) and q.slow+dt or 0
        if t>=reportAt and (q.changes>=4 or q.slow>1.3) then
            log(string.format("road %s FL/FR/RL/RR %d%d%d%d driven=%d/%d gear=%d speed=%.1f gas=%.2f lift=%.1f",
                q.changes>=4 and "contact changes" or "slow start",mask&1,(mask>>1)&1,(mask>>2)&1,(mask>>3)&1,
                grip,driven,s.gearSet or 0,speed*.036,gas,s.appliedLift or 0))
            reportAt=t+8
        end
        q.t,q.mask,q.driven,q.planar=t,mask,driven,planar
        -- A missing contact cuts its share immediately. Restore it over
        -- 120 ms on landing instead of a full impulse on one good frame.
        local fraction=grip/math.max(1,driven)
        q.share=math.min(fraction,q.share+dt/.12)
        q.speed=active and grip>0 and speed or nil
        local x,y=forward.X,forward.Y
        -- Follow the surface under the driven wheels, not a pitching hood.
        local z=nz>0 and math.max(-.65,math.min(.65,-(x*nx+y*ny)/nz)) or 0
        local length=math.sqrt(x*x+y*y+z*z)
        if length<.1 then clear();return end
        q.x,q.y,q.z=x/length,y/length,z/length
        q.gain,q.touch=gain,touch
        Drive.road=q
        return q
    end

    function Drive.loadDelta(q,s,request,dt,speed)
        if not q or q.share<=0 or speed< -20 then return 0 end
        local dv=request*dt*q.share
        if dv<0 then
            if s.jammed then return -math.min(-dv,math.max(0,speed)) end
            -- A tall gear or heavy cargo can reduce acceleration, never
            -- apply a fixed brake while trying to start (M5 + 468 kg).
            dv=-math.min(-dv,q.gain*clamp(1-s.factor))
            if q.speed then
                q.speed=q.speed+dv
                q.planar=math.max(0,q.planar+dv*math.sqrt(q.x*q.x+q.y*q.y))
            end
        end
        return dv
    end
end

function Z.main(s,t,dt,on,v,gas,vc,boostLevel)
    local brake=valid(vc) and clamp(vc.BrakeInput) or 0
    local slip=false
    if s.m2>0 and gas>.05 and v<55 and Drive.bind() then
        for _,w in ipairs(Drive.w) do
            if w.bDrive and math.abs(w:GetAngularVelocity())*(tonumber(w.Radius) or 1)*.036>v*1.35+6 then slip=true end
        end
    end
    if on and (s.m1==5 or s.m3>0 or s.m10==20) then
        local pc=U.GetPlayerController()
        if valid(pc) then Z.poll(s,pc,function(k)Z.command(s,k)end) end
    end
    local battery=0
    if s.m10==20 or s.m3==12 then pcall(function()battery=tonumber(cm.AggregateBatteryCurrent) or 0 end) end
    Z.run(s,dt,on,v,gas,brake,boostLevel,slip,battery,resourceField=="EngineFuelMultiplier")
    if s.drain>0 then
        s.draw=(s.draw or 0)+s.drain*dt
        if s.draw>=.02 then
            local ok=pcall(function() cm["Drain All Batteries"](cm,s.draw,{},{}) end)
            if not ok then s.ev=0;s.cost=1;s.source=0 end
            s.draw=0
        end
    end
    Z.ride(s,t,dt)
    L.main(s,dt,on,vc)
    if L.live(s) or not consumptionHost or not valid(vc) or not car.Chassis.BodyInstance.bSimulatePhysics
        or vc:GetParkingBrakeActive() or (brake<=.05 and gas<=.02) or car:GetActorUpVector().Z<=.55 then
        Drive.clearRoad()
        return
    end
    local d=car:GetActorForwardVector()
    local vel=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
    local speed=d.X*vel.X+d.Y*vel.Y+d.Z*vel.Z
    local q=Drive.sampleRoad(s,t,dt,d,vel,gas,brake)
    if not q then return end
    local dv=0
    if brake>.05 then
        if speed>50 then dv=-550*(s.stop-1)*brake*dt*q.touch/4 end
    elseif on and speed>=-20 and gas>.02 then
        local request=320*(s.factor-1)*gas*clamp((150-v)/25)
        if s.jammed then request=-850 end
        dv=Drive.loadDelta(q,s,request,dt,speed)
    end
    if dv~=0 then
        car.Chassis:AddImpulse({X=q.x*dv,Y=q.y*dv,Z=q.z*dv},FName("None"),true)
    end
end
function Z.weigh(s,im,box)
    local kg=0
    for _,inv in ipairs({im.Inventory_Trunk,im.Inventory_LargeTrunk}) do
        if valid(inv) then kg=kg+inv:GetNumItems()*3 end
    end
    box.Slots:ForEach(function(_,e)
        e:get().Items:ForEach(function(_,w)
            local it=w:get()
            if valid(it) and valid(it.Archetype) then
                local path=it.Archetype:GetFullName()
                if path:find("Titanium") or path:find("Armored") then kg=kg+22
                elseif path:find("Steel") then kg=kg+9 end
            end
        end)
    end)
    s.mass=math.min(.38,kg/1600)
end

function Cool.update(t,dt,boostLevel)
    if not consumptionHost or not valid(car) or not valid(cm) or not valid(car.Chassis) then
        return
    end
    local s,vc=Cool.s,car.VehicleController
    local on=cm.CarIgnitionState==2
    local gas=on and valid(vc) and clamp(vc.ThrottleInput) or 0
    local v=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
    local speed=math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)*.036
    local good,err=pcall(Z.main,s,t,dt,on,speed,gas,vc,boostLevel)
    if not good and not s.zwarn then s.zwarn=true;log(err) end
    Cool.step(s,on,gas,speed,boostLevel+.42*(s.compression or 0),dt,(s.rad+1)//2,s.ic//2,s.rhp,s.ihp,v.Z*.036/math.max(speed,12))
    if s.rad>0 and s.temp>107 then s.rhp=math.max(0,s.rhp-dt*(s.temp-107)*.004) end
    if s.ic>0 and s.air>82 then s.ihp=math.max(0,s.ihp-dt*(s.air-82)*.006) end
end
local function previewHP(item)
    if valid(item) then
        local ok,v=pcall(health,item)
        if ok then return v end
    end
end
local function showMount(pc,text,action,progress,hp)
    if hp and not text:find("%",1,true) then text=text.."  "..math.min(100,math.ceil(hp)).."%" end
    if os.clock()>=(Mount.uiRetry or 0) then
        local ok,err=pcall(mountHUD,pc,text,action,progress,hp)
        if ok then return end
        Mount.uiRetry=os.clock()+3
        if not Mount.uiWarning then log("mount HUD fallback: "..tostring(err));Mount.uiWarning=true end
    end
    local key=action=="ToolPrimaryUse" and "[ЛКМ]  " or action=="SwapEquipment" and "[R]  " or ""
    prompt(pc,key..text..(progress and ("  "..math.floor(100*progress).."%") or ""))
end
local turboSeats={
    Dizel={model="Turbe",X=189,Y=-29,Z=25},
    Rotor={model="T9v02",X=219,Y=-6,Z=25.3},
    Gas09={model="T9v03",X=223,Y=1,Z=23.1},
    Pulse={model="T9v04",X=213,Y=-15,Z=26.1},
    Riteg={model="T9v05",X=220,Y=4,Z=24},
    Basic={model="T9v06",X=225,Y=-7,Z=23.2},
    Speed={model="T9v07",X=231,Y=-3,Z=23.3},
    Electric={model="T9v08",X=232,Y=0,Z=23},
    SuperTurbo={model="T9v09",X=231,Y=-6,Z=24},
    Evolved={model="T9v10",X=229,Y=0,Z=25.7},
}
local function seatCode(c)
    if not valid(c) or not valid(c.StaticMesh) then return end
    local code=c.StaticMesh:GetFullName():match("SM_CarPart_Engine_(%w+)_01_Wagon")
    if code and code~="Turbe" and not code:match("^T9") and not code:match("^Ax") and not code:match("^Rad") and not code:match("^Int") and not Z.indices[code] then return code end
end
local function target(pc,engine,axle,heldAxle,custom)
    local cam=pc.PlayerCameraManager
    if not valid(cam) then return end
    local o,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local pitch,yaw=math.rad(r.Pitch),math.rad(r.Yaw)
    local dx,dy,dz=math.cos(pitch)*math.cos(yaw),math.cos(pitch)*math.sin(yaw),math.sin(pitch)
    local cls=StaticFindObject("/Script/Engine.StaticMeshComponent")
    for _,v in ipairs(engine:K2_GetComponentsByClass(cls)) do
        local c=v:get()
        local code=seatCode(c)
        if code then
            local seat=turboSeats[code] or turboSeats.Speed
            local mathlib=StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
            local p=mathlib:TransformLocation(c:K2_GetComponentToWorld(),custom or axle and {X=210,Y=25,Z=23} or {X=seat.X,Y=seat.Y,Z=seat.Z})
            local x,y,z=p.X-o.X,p.Y-o.Y,p.Z-o.Z
            local along=x*dx+y*dy+z*dz
            local radius=custom and (heldAxle and 23 or 13) or axle and (heldAxle and 43 or 15) or (chargeLeft and 25 or 47)
            if along<10 or along>225 or x*x+y*y+z*z-along*along>radius*radius then return end
            local hit={}
            local trace=U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),o,p,0,false,{pc.Pawn},0,hit,true,{R=0,G=0,B=0,A=0},{R=0,G=0,B=0,A=0},0)
            if trace then
                local point=hit.ImpactPoint
                if (point.X-p.X)^2+(point.Y-p.Y)^2+(point.Z-p.Z)^2>60^2 then return end
                local ok,actor=pcall(function()return hit.Actor:get()end)
                if ok and valid(actor) and actor:GetFullName():find("BP_Panel_Base",1,true) then return end
            end
            return {X=p.X,Y=p.Y,Z=p.Z},x*x+y*y+z*z-along*along+.5*along
        end
    end
end
local function isHood(h)
    local a=h:GetOwner()
    if not valid(a) then return false end
    local n=a:GetFullName()
    if n:find("BP_Panel_Base",1,true) then return true end
    if n:find("BP_CarPart_Interactive",1,true) then
        local s={};a:GetSlotComponent(s)
        return valid(s.SlotSceneComponent) and s.SlotSceneComponent:GetFName():ToString()=="SLOT_Hood"
    end
    return false
end
local filterOK=pcall(RegisterHook,"/Script/PenDriverPro.BaseHighlightManager:PassesFilter",function(_,h)
    if focus or untilUp then
        local obj=h:get()
        if valid(obj) and not isHood(obj) then return false end
    end
end)
local Pour={}
function Pour.sound(event,p)
    if not p then return end
    pcall(function()
        local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
        if valid(ak) then ak:PostEventAtLocationByName("sfx_tool_fuel_"..event,p,{Pitch=0,Yaw=0,Roll=0},U.GetWorldContextObject()) end
    end)
end
function Pour.stop(full)
    if Pour.point then Pour.sound(full and "full" or "car_remove",Pour.point) end
    Pour.point=nil;Pour.last=nil;Pour.id=nil;Pour.credit=0
end
function Pour.flow(t,item,p)
    local id=item:GetAddress()
    if id~=Pour.id or t-(Pour.last or t)>.28 then
        Pour.stop()
        Pour.id=id;Pour.last=t;Pour.point=p
        Pour.sound("car_insert",p)
    end
    Pour.credit=math.min(5,Pour.credit+math.max(0,t-Pour.last)*20)
    Pour.last=t
end
function Pour.isCan(it)
    return valid(it) and valid(it.Archetype) and it.Archetype:GetFullName():find("/IA_Attach_Engine_Frost.",1,true)
end
function Pour.debit(hand,it,amount)
    if not Pour.isCan(it) or not amount or amount<=0 or amount>5 then return end
    local left,prop,mx=health(it)
    if not left or left+.00001<amount then return end
    if left-amount<.00001 then
        hand:RemoveItem(it)
        if hand:GetNumItems()==0 then return left,0 end
        return
    end
    local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
    if not valid(lib) then return end
    lib:SetItemProperty(prop,it,FName("Health"),(string.unpack("<i4",string.pack("<f",(left-amount)*mx/100))))
    local now=health(it)
    if now and math.abs(left-now-amount)<.0001 then return left-now,now end
end
function Pour.label(fluid,left)
    return string.format("Антифриз   %.2f / 5 л   •   Канистра %.2f л",fluid*.05,left*.05)
end
function Pour.add(s,n)
    s.fluid=math.min(100,(s.fluid or 100)+n)
    if s.fluid>99.99999 then s.fluid=100 end
end
function Pour.localFill(s,hand,it,left)
    local amount=math.min(Pour.credit,100-s.fluid,left)
    local spent,remaining=Pour.debit(hand,it,amount)
    Pour.credit=0
    if not spent then Pour.stop();return end
    Pour.add(s,spent)
    if remaining==0 or s.fluid==100 then Pour.stop(s.fluid==100) end
    return remaining
end

RegisterLoadMapPreHook(function() Pour.point=nil;Pour.stop() end)
-- This block is shared by the primary socket UI and the second-car workbench.
local R4={}
do
local function res(item)
    local d=doses(item)
    if type(d)=="number" and d>0 then return d end
end
function R4.tool(hand)
    if hand:GetNumItems()==0 then return nil,"view" end
    local paste=puttyInHand(hand)
    if paste then return paste,"paste" end
    local it,profile=torchInHand(hand)
    if it then return it,profile.gain==1.5 and "t2" or "torch",profile end
end
function R4.aim(pc,at)
    local cam=pc.PlayerCameraManager
    if not valid(cam) then return end
    local origin,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local a,b=math.rad(r.Pitch),math.rad(r.Yaw)
    local dx,dy,dz=math.cos(a)*math.cos(b),math.cos(a)*math.sin(b),math.sin(a)
    local pick,point,score
    for i=1,4 do
        local p,nx,ny=at(i)
        local x,y,z=p.X-origin.X,p.Y-origin.Y,p.Z-origin.Z
        local along=x*dx+y*dy+z*dz
        local error2=x*x+y*y+z*z-along*along
        if along>8 and along<225 and error2<14^2 and x*nx+y*ny<10 and (not score or error2+along*.6<score) then
            pick,point,score=i,p,error2+along*.6
        end
    end
    if not pick then return end
    local hit={}
    if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),origin,point,0,false,{pc.Pawn},0,hit,true,{},{},0) then
        local p=hit.ImpactPoint
        if not p or (point.X-p.X)^2+(point.Y-p.Y)^2+(point.Z-p.Z)^2>18^2 then return end
    end
    return pick,point
end
function R4.stop(success)
    local j=R4.job
    R4.job=nil
    if not j then return end
    if j.kind=="paste" then
        pcall(sound,success and "paste_gooSplat" or "paste_start_cancel",j.p)
    elseif j.fx then
        pcall(function()if valid(j.fx) then j.fx:Deactivate() end end)
    end
end
function R4.gain(kind)return kind=="paste" and 40 or kind=="t2" and 1.5 or 1 end
function R4.start(i,kind,tool,profile,p,t,hp)
    local c,err,actor=repairComponent(tool,profile and profile.class)
    if not valid(c) then return err and "Смести прицел на излучатель" or "Инструмент не готов" end
    local n=res(tool)
    if not n then return "Инструмент пуст" end
    R4.job={i=i,kind=kind,address=tool:GetAddress(),p=p,begin=t,clock=t,count=n,initial=hp,actor=actor,comp=c}
    if kind=="paste" then pcall(sound,"paste_start",p) end
end
function R4.match(j,i,kind,tool)
    return j and j.i==i and j.kind==kind and valid(tool) and tool:GetAddress()==j.address
       and valid(j.comp) and valid(j.actor) and not valid(j.actor.TargetedActor) and doses(tool)==j.count
end
function R4.units(j,t,hp)
    if j.kind=="paste" then return t-j.begin>=1 and 1 or 0 end
    return math.max(0,math.min(j.count,3,math.floor((t-j.clock+.000001)*10),math.ceil((100-hp)/R4.gain(j.kind))))
end
function R4.pay(j,t,tool,hand,amount)
    if not R4.match(j,j.i,j.kind,tool) or amount<1 or amount>j.count then return end
    local paid,empty={},{}
    j.comp["Reduce Durability"](j.comp,amount,paid,empty)
    local n=paid["Amount Emptied"]
    if not n or n<=0 then
        local other=R4.tool(hand)
        if valid(other) and other:GetAddress()==j.address then
            local left=doses(other)
            if left then n=j.count-left end
        elseif empty.Empty==true and hand:GetNumItems()==0 then n=j.count end
    end
    if not n or n<1 or n>amount then return end
    j.count=j.count-n
    j.clock=math.max(j.clock+.1*n,t-.099)
    if j.kind~="paste" and not j.lit then
        j.lit=true
        local ok,spark=pcall(torchFeedback,j.p)
        if ok then j.fx=spark end
    end
    return n
end
function R4.label(i,h,kind,why,t)
    local title=E.title(i,h)
    if why then return title.."  "..why end
    if kind=="view" then return title end
    local paste=kind=="paste"
    local j=R4.job
    local pct
    if j then
        pct=paste and t-j.begin or (h-j.initial)/math.max(.001,100-j.initial)
        pct=math.min(1,math.max(0,pct))
    end
    return title..(paste and "  Паста" or "  Лампа"),"ToolPrimaryUse",pct
end
end

function R4.primary(pc,t,hand,l,r,edge)
    local s=Cool.s
    if s.m3~=14 or not valid(car.Chassis) then R4.stop(false);return false end
    local item,kind,profile=R4.tool(hand)
    if not kind then R4.stop(false);return false end
    local root=car.Chassis:K2_GetComponentLocation()
    if not root or type(root.X)~="number" then R4.stop(false);return false end
    local f,y,u=car:GetActorForwardVector(),car:GetActorRightVector(),car:GetActorUpVector()
    local function point(i)
        local x,b,z=E.point(i)
        local sign=b>0 and 1 or -1
        return {X=root.X+x*f.X+b*y.X+z*u.X,Y=root.Y+x*f.Y+b*y.Y+z*u.Y,Z=root.Z+x*f.Z+b*y.Z+z*u.Z},sign*y.X,sign*y.Y
    end
    local i,p=R4.aim(pc,point)
    if not i then R4.stop(false);return false end
    if started then Mount.stop(false);untilUp=true end
    if Pour.point then Pour.stop() end
    focus=true
    local hp=E.ensure(s)[i]
    local why
    if E.curing(s,i) then why="Паста застывает"
    elseif kind~="view" then
        local v=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
        if cm.CarIgnitionState==2 or L.live(s) then why="Заглуши мотор"
        elseif v.X*v.X+v.Y*v.Y+v.Z*v.Z>25 then why="Останови машину"
        elseif hp>=100 then why="Ремонт не нужен" end
    end
    if R4.job and (why or not l or r or not R4.match(R4.job,i,kind,item)) then R4.stop(false) end
    if not why and not untilUp and edge and not r and item and not R4.job then
        why=R4.start(i,kind,item,profile,p,t,hp)
    end
    local j=R4.job
    if j then
        local amount=R4.units(j,t,hp)
        if amount>0 then
            local paid=R4.pay(j,t,item,hand,amount)
            if paid then
                E.heal(s,i,paid*R4.gain(kind),kind=="paste")
                hp=s.pods[i]
                if kind=="paste" or hp>=100 or j.count<=0 then
                    why=kind=="paste" and "Паста нанесена" or hp>=100 and "Готово" or "Лампа пуста"
                    R4.stop(true);untilUp=true
                end
            else
                why="Проверь инструмент";R4.stop(false);untilUp=true
            end
        end
    end
    local label,action,progress=R4.label(i,hp,kind,why,t)
    showMount(pc,label,action,progress,hp)
    return true
end

local function cancel(pc,t)
    R4.stop(false)
    if Pour.point then Pour.stop() end
    focus=false
    if started then untilUp=true;Mount.stop(false) end
    if valid(pc) and t<Drive.untilTime and not pc.bShowMouseCursor then prompt(pc,Drive.text)
    elseif valid(pc) and not pc.bShowMouseCursor and t<noticeEnd then showMount(pc,notice)
    elseif valid(pc) and mode==5 and (stormPower>.0001 or generator.level>0) and not pc.bShowMouseCursor then
        local status=string.format("РИТЭГ    %s  %d%%",inStorm and "ТЯГА" or "ОСТЫВАНИЕ",math.floor(stormPower*100+.5))
        if generator.level>0 then
            status=string.format("РИТЭГ    ФОН %d%%    ЗАРЯД +%.2f ед./с",math.floor(generator.level*100+.5),generator.rate)
            if stormPower>.0001 then status=status..string.format("    ТЯГА %d%%",math.floor(stormPower*100+.5)) end
        end
        prompt(pc,status)
    else hide() end
end
function Drive.held(hand)
    if hand:GetNumItems()~=1 then return end
    for i=0,hand:GetNumSlots()-1 do
        local slot=hand:GetSlot(i)
        if valid(slot) and slot:GetNumItems()==1 then
            local it=slot:GetItem(0)
            if valid(it) and valid(it.Archetype) then
                local code=it.Archetype:GetFullName():match("/IA_Attach_Engine_(Ax%w+)%.")
                for j,c in ipairs(Drive.codes) do if c and c==code then return it,j end end
            end
        end
    end
end
function Drive.blocked(hand,take)
    if cm.CarIgnitionState==2 then return "Заглуши двигатель" end
    if not saveHook or not loaded then return "Слот сохранения недоступен" end
    if take and hand:GetNumItems()~=0 then return "Освободи руки для снятия модуля" end
    if not valid(car.Chassis) then return "Шасси недоступно" end
    local v=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
    if v.X*v.X+v.Y*v.Y+v.Z*v.Z>28*28 then return "Останови машину" end
end
function Drive.transfer(hand,take,index)
    if not authority() or not motor() then return false,"Двигатель недоступен" end
    local why=Drive.blocked(hand,take)
    if why then return false,why end
    if not Drive.codes[index] then return false,"Модуль недоступен" end
    local check=io.open(path(active)..".tmp","w")
    if not check then return false,"Нет доступа к файлу слота" end
    check:close();os.remove(path(active)..".tmp")
    if take then
        if Drive.index~=index then return false,"Модуль изменился" end
        local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
        local name=archPath:gsub("Engine_Boost","Engine_"..Drive.codes[index])
        local obj=StaticFindObject(name)
        if not valid(obj) then pcall(LoadAsset,name);obj=StaticFindObject(name) end
        if not valid(lib) or not valid(obj) then return false,"Нет модели привода" end
        local item=lib:CreateItemInstance(U.GetWorld(),obj,0)
        if not valid(item) then return false,"Не удалось снять привод" end
        local hp,prop,mx=health(item)
        if not hp then return false,"Нет данных о прочности" end
        if math.abs(hp-Drive.hp)>.001 then
            lib:SetItemProperty(prop,item,FName("Health"),(string.unpack("<i4",string.pack("<f",mx*Drive.hp/100))))
            if math.abs((health(item) or -1)-Drive.hp)>.01 then return false,"Ошибка переноса прочности" end
        end
        hand:AddItem(item,true)
        if hand:GetNumItems()~=1 then return false,"Не удалось взять привод" end
        Drive.index,Drive.hp=0,100
    else
        local it,id=Drive.held(hand)
        if not it or id~=index or Drive.index~=0 then return false,"Проверь модуль и слот" end
        local hp=health(it)
        if not hp or hp<=0 then return false,"Привод повреждён" end
        if not Drive.bind() then return false,"Колёса недоступны" end
        hand:RemoveItem(it)
        if hand:GetNumItems()~=0 then return false,"Не удалось установить привод" end
        Drive.index,Drive.hp=index,hp
    end
    Drive.hold=0;Drive.candidate=nil;Drive.next=0;scan=-1
    return true,take and "Привод снят" or "Привод установлен"
end
function Drive.interact(pc,t,hand,engine,point,it,idx,armed,l,r,edgeL,edgeR)
    local take=Drive.index~=0
    local index=take and Drive.index or idx
    local reason=Drive.blocked(hand,take)
    local part=it and it:GetAddress() or 0
    local id=engine:GetAddress()
    if started and (started.axle~=index or started.id~=id or started.take~=take or started.part~=part
        or not armed or reason or (take and not r) or (not take and not l) or (l and r)) then Mount.stop(false) end
    if armed and not reason and not started and ((take and edgeR and not l) or (not take and edgeL and not r)) then
        Mount.begin(t,take,point,id,part)
        started.axle=index
    end
    local progress=started and math.min(1,(t-started.time)/started.duration)
    if progress and progress>=1 then
        untilUp=true
        local ok,result=Drive.transfer(hand,take,index)
        Mount.stop(ok)
        notice=result;noticeEnd=t+1.6
        showMount(pc,result);return
    end
    local label=({"Передний привод","Полный привод","Полный привод АВТО","Задний привод"})[index]
    local text=reason or ((take and "Снять  " or "Установить  ")..label)
    local action=armed and not reason and (take and "SwapEquipment" or "ToolPrimaryUse") or nil
    showMount(pc,text,action,progress,take and Drive.hp or previewHP(it))
end


for i,c in ipairs({"GMan1","GAut1","GSpt1","GTrl1","DLock","SCoil","SLift","SPneu","SDamp","SLim4","BDisc","BPads","EFuse","Lube1","Blow1","Hyb01","Stm01","HtwoO","Coal1"}) do Cool.codes[4+i]=c end
for i,c in ipairs({"МКПП «Штурман»","АКПП «Плавный ход»","КПП «Спринт»","КПП «Перевал»","Самоблок «Клин»","Стойки «Винт»","Лифт-комплект «Просека»","Пневмоподвеска «Облако»","Амортизаторы «Отбой»","ЛИМ-подвеска «Контур»","Диски «Вихрь»","Колодки «Керамика»","Блок предохранителей «Щит»","Масляный картридж «М-8»","Компрессор «Улитка»","Гибрид «Дублёр»","Паровая установка «Кочегар»","Бак «Родник»","Топка «Жар»"}) do Cool.labels[4+i]=c end
function Cool.held(hand)
    if hand:GetNumItems()~=1 then return end
    for i=0,hand:GetNumSlots()-1 do
        local slot=hand:GetSlot(i)
        if valid(slot) and slot:GetNumItems()==1 then
            local it=slot:GetItem(0)
            if valid(it) and valid(it.Archetype) then
                local code=it.Archetype:GetFullName():match("/IA_Attach_Engine_(%w+)%.")
                if code=="Frost" then return it,1,true end
                for j,c in ipairs(Cool.codes) do if c and c==code then return it,j end end
            end
        end
    end
end
function Cool.keys(i)
    if Z.slot[i] then return "m"..Z.slot[i],"h"..Z.slot[i] end
    if i%2==1 then return "rad","rhp" end
    return "ic","ihp"
end
function Cool.transfer(hand,take,index,field,hpKey)
    local state=Cool.s
    if not authority() or not motor() then return false,"Двигатель недоступен" end
    local why=Drive.blocked(hand,take)
    if why then return false,why end
    if index==14 and take and state.cure then return false,"Дождись застывания пасты" end
    if not Cool.codes[index] then return false,"Модуль недоступен" end
    local check=io.open(path(active)..".tmp","w")
    if not check then return false,"Нет доступа к файлу слота" end
    check:close();os.remove(path(active)..".tmp")
    local ticket,err
    if take then
        if state[field]~=index then return false,"Модуль изменился" end
        local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
        local name=archPath:gsub("Engine_Boost","Engine_"..Cool.codes[index])
        local obj=StaticFindObject(name)
        if not valid(obj) then pcall(LoadAsset,name);obj=StaticFindObject(name) end
        if not valid(lib) or not valid(obj) then return false,"Нет модели модуля" end
        local item=lib:CreateItemInstance(U.GetWorld(),obj,0)
        if not valid(item) then return false,"Не удалось снять модуль" end
        local hp,prop,mx=health(item)
        if not hp then return false,"Нет данных о прочности" end
        if index==14 then
            ticket,err=E.prepare(state,mx,false)
            if not ticket then return false,err end
            lib:SetItemProperty(prop,item,FName("Health"),(string.unpack("<i4",string.pack("<f",ticket.raw))))
            local _,_,_,raw=health(item)
            if not E.same(raw,ticket.raw) then return false,"Не удалось записать метку подвески" end
        elseif math.abs(hp-state[hpKey])>.001 then
            lib:SetItemProperty(prop,item,FName("Health"),(string.unpack("<i4",string.pack("<f",mx*state[hpKey]/100))))
            if math.abs((health(item) or -1)-state[hpKey])>.01 then return false,"Ошибка переноса прочности" end
        end
        hand:AddItem(item,true)
        if hand:GetNumItems()~=1 then return false,"Не удалось взять модуль" end
        state[field],state[hpKey]=0,100
    else
        local it,id=Cool.held(hand)
        if not it or id~=index or state[field]~=0 then return false,"Проверь модуль и слот" end
        local hp,_,mx,raw=health(it)
        if not hp or hp<=0 then return false,"Модуль повреждён" end
        if index==14 then
            ticket,err=E.lookup(state,raw,mx)
            if not ticket then return false,err end
        end
        
        hand:RemoveItem(it)
        if hand:GetNumItems()~=0 then return false,"Не удалось установить модуль" end
        state[field],state[hpKey]=index,hp
    end
    if index==14 then
        if take then E.release(state,ticket) else E.fit(state,ticket) end
        L.reset(state);state.ride=1
    end
    scan=-1
    return true,take and "Модуль снят" or "Модуль установлен"
end
function Cool.interact(pc,t,hand,engine,point,it,idx,armed,l,r,edgeL,edgeR)
    local state=Cool.s
    local field,hpKey=Cool.keys(idx)
    local take=state[field]~=0
    local index=take and state[field] or idx
    local reason=Drive.blocked(hand,take)
    local part=it and it:GetAddress() or 0
    local id=engine:GetAddress()
    if started and (started.cool~=index or started.id~=id or started.take~=take or started.part~=part
        or not armed or reason or (take and not r) or (not take and not l) or (l and r)) then Mount.stop(false) end
    if armed and not reason and not started and ((take and edgeR and not l) or (not take and edgeL and not r)) then
        Mount.begin(t,take,point,id,part)
        started.cool=index
    end
    local progress=started and math.min(1,(t-started.time)/started.duration)
    if progress and progress>=1 then
        untilUp=true
        local ok,result=Cool.transfer(hand,take,index,field,hpKey)
        Mount.stop(ok)
        notice=result;noticeEnd=t+1.6
        showMount(pc,result);return
    end
    local label=Cool.labels[index]
    local text=reason or ((take and "Снять  " or "Установить  ")..label)
    local action=armed and not reason and (take and "SwapEquipment" or "ToolPrimaryUse") or nil
    showMount(pc,text,action,progress,take and state[hpKey] or previewHP(it))
end


local function socketTick(t)
    local pc=U.GetPlayerController()
    if not valid(pc) or not valid(pc.Pawn) or not valid(car) or not valid(cm) or not authority() then
        untilUp=false;cancel(nil,t);wasL=true;wasR=true;return
    end
    local l=pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")})
    local r=pc:IsInputKeyDown({KeyName=FName("R")})
    local edgeL,edgeR=l and not wasL,r and not wasR
    wasL,wasR=l,r
    if not l and not r then untilUp=false end
    if untilUp or pc.bShowMouseCursor or not filterOK or not readSlot() then cancel(pc,t);return end
    local im=FindFirstOf("BP_InventoryManager_C")
    local hand=valid(im) and im.Inventory_PlayerHand
    if not valid(hand) then cancel(pc,t);return end
    if R4.primary(pc,t,hand,l,r,edgeL) then return end
    local take=chargeLeft~=nil
    local it=not take and held(hand)
    local unit,idx=Drive.held(hand)
    local driveAim=unit or (Drive.index~=0 and hand:GetNumItems()==0)
    local cooler,ci,can=Cool.held(hand)
    if Pour.point and not can then Pour.stop() end
    local cs=Cool.s
    local candidates={cs.rad,cs.ic}
    for i=1,12 do if cs["m"..i]>0 then candidates[#candidates+1]=cs["m"..i] end end
    local browse=hand:GetNumItems()==0 and (cs.rad>0 or cs.ic>0 or #candidates>2)
    if not take and not it and not driveAim and not cooler and not browse then cancel(pc,t);return end
    local engine=motor()
    local cp,best
    if engine and (cooler or browse) then
        for _,idx in ipairs(ci and {ci} or candidates) do
            if idx>0 then
                local q,score=target(pc,engine,false,cooler,Z.points[Z.slot[idx]] or {X=269,Y=idx%2==1 and -17 or 17,Z=28})
                if q and (not best or score<best) then ci,cp,best=idx,q,score end
            end
        end
    end
    if not cp and started and started.cool then Mount.stop(false);untilUp=true;cancel(pc,t);return end
    if can and not cp then cancel(pc,t);return end
    if cooler and not cp then
        if started or not engine then cancel(pc,t);return end
        focus=false
        if engine and Z.slot[ci] then
            local q=Z.points[Z.slot[ci]]
            prompt(pc,Cool.labels[ci].." • "..(q.Y<0 and "водитель" or "пассажир").." • "..(math.abs(q.Y)>66 and "внешний ряд" or "внутренний ряд").." • "..(q.X<185 and "у стекла" or q.X>220 and "спереди" or "центр"))
        elseif engine then prompt(pc,ci%2==1 and "Радиатор • передняя кромка со стороны водителя" or "Интеркулер • передняя кромка со стороны пассажира") end
        return
    end
    local axlePoint=engine and driveAim and target(pc,engine,true,unit)
    local point=cp or axlePoint or (engine and not unit and (take or it) and target(pc,engine))
    if not point then cancel(pc,t);return end
    local hm=FindFirstOf("BP_HighlightManager_C")
    local h=valid(hm) and hm.CurrentHighlight
    if valid(h) and isHood(h) then cancel(pc,t);return end
    local armed=focus and not valid(h)
    focus=true
    if cp and can then
        if started then Mount.stop(false);untilUp=true;return end
        local left=health(cooler)
        local reason=Drive.blocked(hand,false) or (cs.rad==0 and "Сначала установи радиатор")
            or (not left and "Не удалось проверить канистру") or (cs.fluid>=100 and "Радиатор полон")
            or (left<=0 and "Канистра пуста")
        if armed and not reason and l and not r then
            Pour.flow(t,cooler,cp)
            if Pour.credit>=1 then
                left=Pour.localFill(cs,hand,cooler,left)
                if not left then reason="Не удалось перелить антифриз";untilUp=true
                elseif left==0 or cs.fluid==100 then
                    untilUp=true;notice=cs.fluid==100 and "Радиатор полон" or "Канистра опустела";noticeEnd=t+1.5
                end
            end
        elseif Pour.point then Pour.stop() end
        showMount(pc,reason or Pour.label(cs.fluid,left),not reason and "ToolPrimaryUse" or nil,cs.fluid/100,left)
        return
    end
    if cp then
        Cool.interact(pc,t,hand,engine,cp,cooler,ci,armed,l,r,edgeL,edgeR)
        return
    end
    if axlePoint then
        Drive.interact(pc,t,hand,engine,point,unit,idx,armed,l,r,edgeL,edgeR)
        return
    end
    if started and started.axle then Mount.stop(false) end
    local paste=take and puttyInHand(hand)
    local torch,profile
    if take and not paste then torch,profile=torchInHand(hand) end
    local repairTool=paste or torch
    local text=take and "Снять Т-9" or "Установить Т-9"
    local action=take and not repairTool and "SwapEquipment" or "ToolPrimaryUse"
    local progress
    local reason
    if cm.CarIgnitionState==2 then reason="Заглуши двигатель"
    elseif pendingHeal>0 then reason="Паста застывает"
    elseif (paste and chargeLeft>99) or (torch and chargeLeft>=100) then reason="Ремонт не нужен"
    elseif take and not repairTool and hand:GetNumItems()~=0 then reason="Освободи руки для снятия Т-9"
    elseif not saveHook then reason="Сохранение слота недоступно" end
    local id=engine:GetAddress()
    local part=repairTool and repairTool:GetAddress() or (it and it:GetAddress() or 0)
    local useR=take and not repairTool
    if started and (not armed or reason or started.id~=id or started.part~=part
        or started.torch~=profile or (started.repair==true)~=(paste and true or false)
        or (useR and not r) or (not useR and not l) or (l and r)) then
        Mount.stop(false)
    end
    if armed and not reason and not started and ((useR and edgeR and not l) or (not useR and edgeL and not r)) then
        if torch then
            reason=beginTorch(t,id,torch,profile,point)
            if reason then notice=reason;noticeEnd=t+1 end
        elseif paste then
            reason=beginPaste(t,id,paste,point)
            if reason then notice=reason;noticeEnd=t+1 end
        else Mount.begin(t,take,point,id,part) end
    end
    if started and started.torch then
        started.uiStartHP=started.uiStartHP or chargeLeft
        local result=torchStep(started,t,torch,hand)
        if result then
            untilUp=true
            Mount.stop(chargeLeft>=100)
            notice=result;noticeEnd=t+1.2
            showMount(pc,notice,nil,nil,chargeLeft);return
        end
        progress=math.min(1,(chargeLeft-started.uiStartHP)/math.max(.001,100-started.uiStartHP))
    elseif started then
        local frac=math.min(1,(t-started.time)/started.duration)
        progress=frac
        if frac>=1 then
            untilUp=true
            if started.repair then
                local err=applyPaste(started,hand)
                Mount.stop(not err)
                notice=err or "Паста нанесена на Т-9";noticeEnd=t+1
                showMount(pc,notice,nil,nil,chargeLeft);return
            end
            notice=transfer(hand,take);noticeEnd=t+1.6
            Mount.stop((chargeLeft~=nil)~=take)
            showMount(pc,notice);return
        end
    elseif reason then text=reason;action=nil
    elseif t<noticeEnd then text=notice;action=nil
    elseif not armed then text="Турбонагнетатель Т-9";action=nil end
    if take then
        local label=chargeLeft==0 and "Т-9  0%  •  Сломана" or ("Т-9  "..(chargeLeft<100 and math.min(99,math.ceil(chargeLeft)) or 100).."%")
        if action then text=(torch and "Починить " or paste and "Нанести пасту на " or "Снять ")..label
        elseif reason then text=label.."   "..reason
        elseif t<noticeEnd then text=label.."   "..notice
        else text=label end
    end
    showMount(pc,text,action,progress,chargeLeft or previewHP(it))
end
local lastSocket=-1
RegisterLoadMapPreHook(function()
    R4.job=nil
    if started and started.torch then Mount.stop(false) end
    started=nil;focus=false;untilUp=false;wasL=true;wasR=true;hud=nil;msg=nil;nativeUI={};noticeEnd=0
end)
local function updateSocket(t)
    if t-lastSocket<(focus and .025 or .09) then return end
    lastSocket=t
    local ok,e=pcall(socketTick,t)
    if not ok then
        R4.stop(false);focus=false;untilUp=false;Mount.stop(false);pcall(hide)
        if not Mount.warn then log(e);Mount.warn=true end
    end
end

local function curve(v,gas,dt,contact)
    local s=Cool.s
    effectiveBoost=0
    contact=contact or 1
    if s.jammed then coast();return 0 end
    local ready=boost.ready and chargeLeft and chargeLeft>0
    local p=Motor.spec[mode]
    local a,wear=0,0
    if p then
        a=Motor.run(motorState,p,v,gas,dt,s.torque,s.limit,ready,stormPower,s.factor or 1,contact)
        wear=motorState.pressure*contact
    elseif ready then
        -- Preserve the standalone T-9 for original engines.
        local load=clamp((gas-.42)/.58)
        local flow=clamp((v-8)/28)
        local target=load*flow
        spool=approach(spool,target,dt,target>spool and .72 or .21)
        local pressure=target*spool*s.limit*clamp((155-v)/45)
        a=156*pressure
        wear=pressure*contact
    else
        spool=0
    end
    effectiveBoost=wear
    if wear>0 then
        chargeLeft=math.max(0,chargeLeft-dt*wear/18)
        if chargeLeft==0 then boost.ready=false;spool=0;motorState.spool=0 end
    end
    return a
end
local engines={Dizel=1,Turbe=2,Rotor=3,Pulse=4,Riteg=5}
local function installed()
    resourceField=nil
    local im=find("BP_InventoryManager_C")
    if not valid(im) then return 0 end
    local out={}
    im:GetCarEquippedContainer(out)
    local box=out.Inventory_CarEquipped
    if not valid(box) then return 0 end
    pcall(Z.weigh,Cool.s,im,box)
    local result=0
    box.Slots:ForEach(function(_,entry)
        local slot=entry:get()
        if not slot.SlotName:ToString():find("Essentials.Engine",1,true) then return end
        slot.Items:ForEach(function(_,wrapped)
            local it=wrapped:get()
            if valid(it) and valid(it.Archetype) then
                local id=it.Archetype:GetFullName():match("IA_Attach_Engine_(%w+)")
                Cool.s.engine=id;result=engines[id] or 0
                if id=="Riteg" or id=="Pulse" or id=="Electric" then resourceField="EngineLIMMultiplier"
                elseif result>0 or id=="Basic" or id=="Speed" or id=="SuperTurbo" then
                    resourceField="EngineFuelMultiplier"
                end
            end
        end)
    end)
    return result
end
local dir=debug.getinfo(1,"S").source:match("^@(.*[\\/])Scripts[\\/]")
local tone,lastSound,previous=0,-1,0
local function audio(t)
    if not dir or t-lastSound<0.12 then return end
    lastSound=t
    local id,gas,vel=0,0,0
    if (tone>0 or boost.ready) and valid(car) and valid(cm) and cm.CarIgnitionState==2 and valid(car.Chassis) then
        local v=car.Chassis:GetPhysicsLinearVelocity(FName("None"))
        vel=math.min(1,math.sqrt(v.X*v.X+v.Y*v.Y)/3500)
        if valid(car.VehicleController) then gas=math.max(0,math.min(1,car.VehicleController.ThrottleInput)) end
        id=boost.ready and 2 or (tone==5 and 4 or tone)
        if tone==5 and not boost.ready then vel=math.min(1,vel*.7+stormPower*.3) end
    end
    if id==0 and previous==0 then return end
    local f=io.open(dir.."motor.state","w")
    if f then
        f:write(string.format("%d %d %d",id,math.floor(gas*100),math.floor(vel*100)))
        f:close();previous=id
    end
end

RegisterLoadMapPreHook(function() car,cm=nil,nil;clearBoost();mode=0;tone=0;scan=-1;reset() end)
local codes={"Dizel","Turbe","Rotor","Pulse","Riteg"}
for i,code in ipairs(Drive.codes) do codes[i+5]=code end
for i,code in ipairs(Cool.codes) do codes[i+9]=code end
local shells={"Dizel","Gas09","Rotor","Pulse","Riteg"}
local addons,known,miss={}, {}, {}
local paints={{"ZE000",0.188235,0.290196,0.356863},{"ZE001",0.051717,0.215861,0.215861},{"ZE002",0.229167,0.021484,0.021484},{"ZE003",0.015399,0.056031,0.130208},{"ZE004",0.094036,0.135417,0.036102},{"ZE005",0.046875,0.020447,0.011637},{"ZE006",0.010417,0.010417,0.010417},{"ZE007",0.750000,0.678139,0.539062},{"ZE008",0.025065,0.062500,0.040157},{"ZE009",0.775822,0.385419,0.020204},{"ZE007",0.067708,0.001411,0.005209},{"ZE011",0.219526,0.039376,0.003347},{"ZE012",0.092694,0.122375,0.130208},{"ZE013",0.343750,0.087728,0.284011},{"ZE014",0.423268,0.230740,0.104616}}
local function closest(r,g,b)
    local best,dist=nil,math.huge
    for _,v in ipairs(paints) do
        local d=(math.sqrt(r)-math.sqrt(v[2]))^2+(math.sqrt(g)-math.sqrt(v[3]))^2+(math.sqrt(b)-math.sqrt(v[4]))^2
        if d<dist then best,dist=v[1],d end
    end
    return best
end
local function readPaint(slot)
    local out,extra={},{}
    cm:GetItemManifestationEquippedInSlot({TagName=FName("Car.Equip.Body."..slot)},out,extra)
    local part=out.Manifestation
    if not valid(part) then return end
    local cls=StaticFindObject("/Script/Engine.StaticMeshComponent")
    if not valid(cls) then return end
    for _,w in ipairs(part:K2_GetComponentsByClass(cls)) do
        local mesh=w:get()
        if valid(mesh) then
            for index=0,math.min(11,mesh:GetNumMaterials()-1) do
                local mat=mesh:GetMaterial(index)
                if valid(mat) and mat:GetFullName():find("MaterialInstanceDynamic",1,true) then
                    local col=mat:K2_GetVectorParameterValue(FName("Paint Color Tint"))
                    if col and col.R>=0 and col.G>=0 and col.B>=0 and col.R+col.G+col.B>.002 and col.R+col.G+col.B<2.95 then
                        return closest(col.R,col.G,col.B)
                    end
                end
            end
        end
    end
end
local paintAt=-10
local function repaint(t)
    if tone==0 or not valid(cm) or t-paintAt<2 then return end
    paintAt=t
    local ok,code=pcall(readPaint,"PanelHood")
    if not ok or not code then ok,code=pcall(readPaint,"DoorsFL") end
    if not ok or not code then code=({"ZE008","ZE011","ZE001","ZE000","ZE009"})[tone] end
    local owner=motor()
    if not valid(owner) or not shells[tone] then return end
    local cls=StaticFindObject("/Script/Engine.StaticMeshComponent")
    if not valid(cls) then return end
    local target="SM_CarPart_Engine_"..shells[tone].."_01_Wagon"
    for _,wrapper in ipairs(owner:K2_GetComponentsByClass(cls)) do
        local c=wrapper:get()
        if valid(c) and valid(c.StaticMesh) and c.StaticMesh:GetFullName():find(target,1,true) then
            local name="MI_Engine_"..code.."_01_Metal"
            local path="/Game/Gameplay/Inventory/Items/Car/Engine/Engine_Speed_01/"..name.."."..name
            local mat=StaticFindObject(path)
            if not valid(mat) then mat=LoadAsset(path) end
            if valid(mat) and c:GetMaterial(1)~=mat then c:SetMaterial(1,mat) end
            return
        end
    end
end

local function dress(owner,id,kind,live)
    if not valid(owner) then return end
    local key=id>=10 and ("cool"..id..":"..owner:GetAddress()) or id>5 and ("axle"..owner:GetAddress()) or owner:GetAddress()

    local cls=StaticFindObject("/Script/Engine.StaticMeshComponent")
    if not valid(cls) then return end
    for _,wrapper in ipairs(owner:K2_GetComponentsByClass(cls)) do
        local parent=wrapper:get()
        local code=seatCode(parent)
        if code then
            local model=id==2 and (turboSeats[code] or turboSeats.Speed).model or codes[id]
            local name="SM_CarPart_Engine_"..model.."_01_"..kind
            local old=addons[key]
            if old and valid(old.c) and old.name==name and old.parent==parent:GetAddress() then live[key]=true;return end
            if old and valid(old.c) then old.c:DestroyComponent() end
            addons[key]=nil
            if miss[name] then return end
            local path="/Game/Gameplay/Inventory/Items/Car/Engine/Engine_Speed_01/"..name.."."..name
            local mesh=known[name]
            if not valid(mesh) then
                mesh=StaticFindObject(path)
                if not valid(mesh) then mesh=LoadAsset(path) end
                if not valid(mesh) then miss[name]=true; print("[ZoneEngines] missing "..name.."\n");return end
                known[name]=mesh
            end
            local c=owner:AddComponentByClass(cls,false,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}},false)
            if not valid(c) then return end
            addons[key]={c=c,name=name,parent=parent:GetAddress()}
            c:SetMobility(2)
            c:SetCollisionEnabled(0)
            c:K2_AttachToComponent(parent,FName("None"),2,2,2,false)
            c:SetStaticMesh(mesh)
            live[key]=true
            return
        end
    end
end
-- Complete engine models come from their item definitions, including loose parts.
-- Only attachments are separate runtime components.
local function visuals(t)
    local live={}
    if boost.mounted and valid(cm) then dress(motor(),2,"Wagon",live) end
    local ra,ic=Cool.s.rad,Cool.s.ic
    if consumptionHost then
        pcall(function() Mod:SetSharedVariable("ZE_CoolHost",ra*10+ic) end)
    else
        ra,ic=0,0
        pcall(function()
            local v=Mod:GetSharedVariable("ZE_CoolGuest") or 0
            ra,ic=v//10,v%10
        end)
    end
    local remote={}
    if consumptionHost then
        pcall(function() Mod:SetSharedVariable("ZE_Fit",Z.encode(Cool.s)) end)
    else
        Z.init(remote)
        pcall(function() Z.load(remote,Mod:GetSharedVariable("ZE_RemoteFit")) end)
    end
    local equipped=consumptionHost and Cool.s or remote
    for j=1,12 do
        local idx=equipped["m"..j]
        if idx and idx>0 then dress(motor(),9+idx,"Wagon",live) end
    end
    if ra==1 or ra==3 then dress(motor(),9+ra,"Wagon",live) end
    if ic==2 or ic==4 then dress(motor(),9+ic,"Wagon",live) end
    if Drive.index>0 and consumptionHost then dress(motor(),Drive.index+5,"Wagon",live) end
    for k,item in pairs(addons) do
        if not live[k] then
            if valid(item.c) then item.c:DestroyComponent() end
            addons[k]=nil
        end
    end
end
local warned=false
RegisterLoadMapPreHook(function() addons,known,miss={},{},{};warned=false end)

local function strongStorm()
    local mgr=FindFirstOf("BP_StormManager_C")
    if not valid(mgr) then return false end
    local value=mgr.CarInsideStrongStorm
    if type(value)=="boolean" then return value end
    local result={}
    mgr:IsCarInsideStorm(result)
    return result.Result==true
end
-- Use the game's reading at the car, independent of the driver's shielding.
local function sampleRadiation()
    local h=FindFirstOf("BP_HazardManager_C")
    if not valid(h) then return 0 end
    local strong,spot,normalized,weak,safe={},{},{},{},{}
    h["Determine Ambient Radiation at Location"](h,car:K2_GetActorLocation(),strong,spot,normalized,weak,safe)
    local level=normalized.NormalizedRadiation
    if type(level)~="number" or level~=level or level<=0 then return 0 end
    -- Local hotspots and storm volumes can overlap. Use one normalized reading.
    local localZone=(tonumber(spot.LocalDamage) or 0)>0
    local stormZone=inStorm or (tonumber(weak.StormDamage_Weak) or 0)>0
        or (tonumber(strong.StormDamage_Strong) or 0)>0
    if not localZone and not stormZone then return 0 end
    return clamp(level)
end
local function feedBattery(dt)
    if generator.level<=0 then stopGenerator();return end
    generator.elapsed=generator.elapsed+dt
    if generator.elapsed<.2-1e-8 then return end
    local elapsed=generator.elapsed
    generator.elapsed=0
    if not authority() or installed()~=5 then stopGenerator();return end
    local amount=elapsed*generator.maxRate*generator.level
    local out,full={},{}
    cm:ChargeAllBatteries(amount,out,full)
    generator.rate=math.min(amount,math.max(0,tonumber(out.AmountCharged) or 0))/elapsed
end
local function warnGenerator(e)
    stopGenerator()
    if not generator.warned then generator.warned=true;log("RTG charger: "..tostring(e)) end
end
local function updateRTG(t,dt)
    if mode~=5 then return end
    if not consumptionHost or not valid(car) or not valid(cm) then
        stopGenerator()
        stormPower,inStorm,nextSample=0,false,-1
        return
    end
    if t>=nextSample then
        nextSample=t+.15
        local ok,inside=pcall(strongStorm)
        inStorm=ok and inside==true
        local measured,level=pcall(sampleRadiation)
        if measured then generator.level=level else warnGenerator(level) end
        if not ok and not Mount.stormWarning then
            Mount.stormWarning=true;log("storm sensor: "..tostring(inside))
        end
    end
    local charged,err=pcall(feedBattery,dt)
    if not charged then warnGenerator(err) end
    if cm.CarIgnitionState~=2 then stormPower=0;return end
    stormPower=clamp(stormPower+dt*(inStorm and 1/12 or -1/8))
end
-- Local, non-colliding lights. Only the four state digits travel over the network.
local function fieldLights(valid,helpers)
    local cache,ownerKey,lastCode,failed={},nil,0,false
    local rgb={{.08,.52,1},{.54,.14,1},{.08,1,.42},{1,.32,.025},{1,.028,.012}}
    local function pulse(owner,on)
        local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
        if valid(ak) then
            ak:PostEventAtLocationByName("sfx_car_antiGravityCore_"..(on and "engage" or "disengage"),
                owner:K2_GetActorLocation(),{Pitch=0,Yaw=0,Roll=0},helpers.GetWorldContextObject())
        end
    end
    local function discard()
        for _,lamp in pairs(cache) do
            pcall(function()if valid(lamp) then lamp:DestroyComponent() end end)
        end
        cache,ownerKey,lastCode={},nil,0
    end
    RegisterLoadMapPreHook(function()cache,ownerKey,lastCode,failed={},nil,0,false end)
    local function paint(actor,parent,code)
        if not valid(actor) or not valid(parent) then return end
        local id=actor:GetAddress()
        if ownerKey and id~=ownerKey then discard() end
        if lastCode==code then return end
        if (lastCode==0)~=(code==0) then pcall(pulse,actor,code~=0) end
        if code==0 then discard();return end
        local cls=StaticFindObject("/Script/Engine.PointLightComponent")
        if not valid(cls) then return end
        ownerKey=id
        for i=1,4 do
            local lamp=cache[i]
            if not valid(lamp) then
                local loc={X=i<3 and 197.5 or -100.5,Y=i%2==1 and -68 or 68,Z=-48}
                lamp=actor:AddComponentByClass(cls,false,{Rotation={X=0,Y=0,Z=0,W=1},Translation=loc,Scale3D={X=1,Y=1,Z=1}},false)
                if not valid(lamp) then error("no light component") end
                cache[i]=lamp
                lamp:SetMobility(2)
                lamp:K2_AttachToComponent(parent,FName("None"),2,2,2,false)
                lamp:K2_SetRelativeLocationAndRotation(loc,{Pitch=0,Yaw=0,Roll=0},false,{},true)
                lamp:SetCastShadows(false)
                lamp:SetAttenuationRadius(270)
                lamp:SetIntensity(470)
            end
            local c=rgb[math.floor(code/10^(4-i))%10] or rgb[1]
            lamp:SetLightColor({R=c[1],G=c[2],B=c[3],A=1},true)
        end
        lastCode=code
    end
    return function(actor,parent,code)
        if failed or (code==0 and lastCode==0) then return end
        local ok,err=pcall(paint,actor,parent,code)
        if not ok then
            failed=true;discard()
            print("[LIM-4] lights off: "..tostring(err).."\n")
        end
    end
end

local lights=fieldLights(valid,U)
local lastFX=0
local function displayField()
    local fx=L.live(Cool.s) and Cool.s.lim.fx or 0
    if consumptionHost then
        if lastFX~=fx then Mod:SetSharedVariable("ZE_LimFx",fx);lastFX=fx end
    else
        fx=tonumber(Mod:GetSharedVariable("ZE_LimGuest")) or 0
    end
    if valid(car) then lights(car,car.Chassis,fx) end
end
RegisterLoadMapPreHook(function()
    lastFX=0
    pcall(function()Mod:SetSharedVariable("ZE_LimFx",0);Mod:SetSharedVariable("ZE_LimGuest",0) end)
end)
local function tick()
    local prevBoost=effectiveBoost
    motorState.shaftHp=0
    motorState.delivered=0 -- never bill last frame after a skipped or airborne update
    effectiveBoost=0
    local t=os.clock()
    local dt=math.min(0.05,math.max(0,t-last));last=t
    if t-scan>0.5 then
        scan=t
        local nextMode=0
        local host=authority();tone=0;consumptionHost=host;resourceField=nil
        do
            car=find("BP_PlayerCarNew_C");cm=find("BP_CarManager_C")
            if valid(car) and valid(cm) then tone=installed(); if host then nextMode=tone end end
        end
        local okB,errB=pcall(scanBoost,host)
        if not okB then
            clearBoost()
            if not warned then print("[ZoneEngines] T9 slot "..tostring(errB).."\n");warned=true end
        end
        local okV,errV=pcall(visuals,t)
        if okV then pcall(repaint,t) end
        if not okV and not warned then warned=true;print("[ZoneEngines] visuals "..tostring(errV).."\n") end
        if nextMode~=mode then
            mode=nextMode;reset();print("[ZoneEngines] "..names[mode].."\n")
        end
    end
    healTurbo(dt)
    updateRTG(t,dt)
    local driveOK,driveErr=pcall(Drive.tick,t)
    if not driveOK then
        Drive.next=t+2
        if not Drive.warned then log(driveErr);Drive.warned=true end
        if Drive.index==3 and Drive.w then pcall(Drive.apply,"both") end
    end
    updateSocket(t)
    Drive.road=nil -- engine and T-9 use only this frame's contact sample
    local okHeat,errHeat=pcall(Cool.update,t,dt,prevBoost)
    if not okHeat and not Cool.warned then Cool.warned=true;log(errHeat) end
    pcall(audio,t)
    pcall(displayField)
    if L.live(Cool.s) then return end
    if boost.ready and mode==0 and not authority() then return end
    if (mode==0 and not boost.ready) or not valid(car) or not valid(cm) or not valid(car.Chassis) then return end

    if cm.CarIgnitionState~=2 then coast();return end
    local vc=car.VehicleController
    local body=car.Chassis
    local bone=FName("None")
    if not valid(vc) or not body.BodyInstance.bSimulatePhysics or vc:GetParkingBrakeActive() then coast();return end
    local gas=math.max(0,math.min(1,vc.ThrottleInput))
    if vc.BrakeInput>0.05 then gas=0 end
    local v=body:GetPhysicsLinearVelocity(bone)
    local d=car:GetActorForwardVector()
    local forward=v.X*d.X+v.Y*d.Y+v.Z*d.Z
    if forward < -30 or car:GetActorUpVector().Z<0.55 then coast();return end
    local q=Drive.road
    local share=forward>=-20 and q and q.share or 0
    local a=curve(math.max(0,forward*.036),gas,dt,share)
    if a<=0 or not q or q.share<=0 or gas<=.02 or forward< -20 then return end
    local dv=a*dt*q.share
    body:AddImpulse({X=q.x*dv,Y=q.y*dv,Z=q.z*dv},bone,true)
end
LoopInGameThreadWithDelay(16,function()
    local ok,e=pcall(tick)
    if ok then
        updateRate()
        local okD,errD=pcall(Cool.instruments,last,effectiveBoost)
        if not okD and not Cool.dashWarning then Cool.dashWarning=true;log("instruments "..tostring(errD)) end
    else consumptionHost=false;pcall(releaseRate);scan=-1;mode=0;reset();print("[ZoneEngines] disabled: "..tostring(e).."\n") end
end)
print("[ZoneEngines] load-based engines / live dash ready\n")









