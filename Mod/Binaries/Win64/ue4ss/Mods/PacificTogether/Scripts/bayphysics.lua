-- B-01 road chassis. The donor engine keeps its original shaft rating.
local truckKg=3800
local gearRatio=.67
local accelRatio=1600/truckKg
-- Host only. Distances in cm, velocity cm/s. No references to the primary car.
local G=require("baygear")
local P={}
-- Shared LIM-4 controller. SI internally. FL, FR, RL, RR. No engine objects cached.
local E=G.emitters
local L={points={{2.84,-1.33},{2.84,1.33},{-2.50,-1.33},{-2.50,1.33}}}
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
    local yaw=bound(5*(omega-k.yaw),-3,3)*2.35/(2.67^2+1.33^2)
    local side=bound(v*k.yaw-2.7*right,-5.2,5.2)*(hand and .3 or 1)
    local vertical,ax,ay,forceSpin,tiltF,tiltR,heat,rec,output,spent=0,0,0,0,0,0,22,0,{},0
    local load=1+bound(s.mass or 0,0,.5)
    local powered=h.landing and 0 or h.ramp*min(1,h.height/.32)
    h.fx=0
    local friction=decel>0 and 0 or drag*powered
    for i=1,4 do
        local a,hp=k.legs[i],h[i]
        local front=i<=2 and 2.67 or -2.67
        local lateral=i%2==1 and -1.33 or 1.33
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

    return output,{f=ax,r=ay,z=vertical-9.81,p=tiltF/(2.67^2*.85),roll=tiltR/(1.33^2*.85),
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
    if s.m1>0 then out[#out+1]=({"М","А","С","В"})[s.m1-4]..s.gearSet end
    if s.m3==14 then out[#out+1]=L.label(s) elseif s.m3>0 then out[#out+1]=string.format("%+d см",s.lift or 0) end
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




P.command=Z.command
P.poll=Z.poll
P.status=Z.status
function P.applyGear(s)
    if not s.m1 then Z.init(s) end
    s.sourceSpec=s.sourceSpec or {}
    for j=1,12 do
        local spec=s.gear[27+j] or "-"
        if spec~=s.sourceSpec[j] then
            if j==3 and s.sourceSpec[j] and (s.sourceSpec[j]:match("^[^:]+")~=spec:match("^[^:]+")) then L.reset(s);s.ride=1 end
            s.sourceSpec[j]=spec
            s["m"..j]=Z.indices[spec:match("IA_Attach_Engine_(%w+)")] or 0
            s["h"..j]=math.min(100,math.max(0,(tonumber(spec:match(":h([^:]+)")) or 500)/5))
        end
    end
    if s.lastCargo~=s.cargo or s.lastArmor~=s.armor then
        s.lastCargo=s.cargo;s.lastArmor=s.armor
        local cargo=s.cargo or ""
        local _,n=cargo:gsub("/IA_","")
        for k in cargo:gmatch("%*(%d+)") do n=n+math.max(0,tonumber(k)-1) end
        local kg=3*n
        for j=6,17 do
            local path=s.gear[j] or ""
            if path:find("Titanium") or path:find("Armored") then kg=kg+22 elseif path:find("Steel") then kg=kg+9 end
        end
        s.mass=math.min(.38,kg/1600)
    end
end
function P.flush(s)
    if not s or not s.sourceSpec then return end
    local changed=false
    for j=1,12 do
        local spec=s.gear[27+j]
        if s["m"..j]>0 and spec and s.sourceSpec[j]==spec then
            local value=s["h"..j]*5
            if math.abs(value-(tonumber(spec:match(":h([^:]+)")) or 500))>.0001 then
                local tag=string.format(":h%.5f",value)
                local nextSpec=spec:find(":h",1,true) and spec:gsub(":h[^:]+",tag) or spec..tag
                s.gear[27+j]=nextSpec;s.sourceSpec[j]=nextSpec;changed=true
            end
        end
    end
    return changed
end
local min,max,abs=math.min,math.max,math.abs
local function clamp(x,l,h)return max(l,min(h,x))end
local function ease(a,b,k,dt)return a+(b-a)*(1-math.exp(-k*dt))end
local Parts=require("b01parts")
local Bank=require("b01bank")
local Impact=require("b01impact")
local hp=Parts.raw
local function damage(s,i,amount)
    local spec=s.gear[i]
    if hp(spec)<=0 or amount<=0 then return end
    s.gear[i]=Parts.set(spec,hp(spec)-amount)
    s.damaged=true
end
local function impact(s,hit,front,speed,dt)
    local contact=type(hit)=="table" and hit or {kind="end",x=front and 434 or -434,y=hit or 0,z=5}
    if contact.kind=="door" then
        -- Normal velocity of the struck half, including lateral drift and yaw.
        -- The hinge's own rotation is intentionally excluded.
        speed=contact.path/max(.001,dt)
    elseif contact.kind=="side" then
        local lateral=contact.out and contact.out/max(.001,dt) or abs(s.slip or 0)
        speed=math.sqrt((.24*speed)^2+lateral^2)
    end
    if speed<=Impact.threshold(contact) then return end
    -- Flush wear before changing tags. A later save must not restore pre-hit health.
    if P.flush(s) then s.damaged=true end
    if Impact.apply(s,contact,speed) and contact.kind=="door" then
        s.doorSound=contact.mounted
    end
    P.flush(s);P.applyGear(s)
end
local function stopDoor(s,contact,x,y,yaw,travel)
    if type(contact)~="table" or contact.kind~="door" then return end
    -- Stop just short of contact instead of losing a whole frame of travel.
    local t=max(0,contact.at-1.5/contact.span)
    s.x=s.x+(x-s.x)*t;s.y=s.y+(y-s.y)*t
    s.yaw=(s.yaw+((yaw-s.yaw+180)%360-180)*t)%360
    s.km=(s.km or 0)+abs(travel)*t/100000
    s.spin=((s.spin or 0)+math.deg(travel*t/58))%360
end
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
    -- hp -> watts -> tractive force at road speed -> cm/s² at B-01 chassis mass,
    -- 82% transmission efficiency. Below knee the torque is limited.
    local hpToAccel=735.5*.82*100*3.6/truckKg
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
local rates={Speed=1.18,SuperTurbo=1.35}
local motors={}
for _,p in ipairs(Motor.spec) do motors[p.code]=p end
local function electricMotor(key)return key=="Electric" or key=="Pulse" or key=="Riteg" end
function P.prepare(s)
    if not s.gear then s.gear=G.defaults() end
    if not s.power then G.tune(s) end
    Bank.sync(s)
    P.applyGear(s)
end
-- F6 is a deliberate recall. Normal load, travel and joining a peer never run it.
function P.restoreForRecall(s)
    local stock=G.defaults()
    local g=s.gear or stock
    for i=5,39 do
        if not g[i] or (g[i]=="-" and (i==5 or (i>=20 and i<=23))) then g[i]=stock[i] end
        local spec=g[i]
        if spec~="-" then
            local mx=Parts.max(spec)
            if mx and spec:find(":h",1,true) then g[i]=Parts.set(spec,mx) end
        end
    end
    s.gear=g
    Bank.sync(s)
    s.fixed=nil;s.hp=100
    Bank.sync(s)
    s.jammed,s.tripped,s.short=false,false,0
    s.cure,s.podsDirty,s.nextPodSave=nil,nil,nil
    s.pods=E.kit(g[30]) and {100,100,100,100} or nil
    s.rWear,s.iWear,s.brakeT,s.temp,s.air=0,0,22,22,22
    s.sourceSpec=nil;s.lastArmor=nil
    G.tune(s);P.applyGear(s)
end
function P.radiation(s,dt,t,read)
    P.prepare(s)
    if s.m3==14 and E.tick(s,dt) then s.podsDirty=true end
    if s.engine~="Riteg" or hp(s.gear[5])<=0 then s.rad=0;s.stormDrive=0;s.nextRad=nil;return end
    if t>=(s.nextRad or 0) then
        local success,r,strong=pcall(read,s)
        s.inStorm=success and strong==true
        s.radiation=success and type(r)=="number" and r==r and clamp(r,0,1) or 0
        s.nextRad=t+.3
    end
    s.rad=ease(s.rad or 0,s.radiation or 0,1.3,dt)
    if (s.radiation or 0)>0 then Bank.flow(s,dt*s.rad) end
end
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

function P.cool(s,running,load,speed,pressure,dt)
    local g=s.gear or {}
    local r=tonumber((g[26] or ""):match("Engine_Rad0([12])")) or 0
    local i=tonumber((g[27] or ""):match("Engine_Int0([12])")) or 0
    s.limCooled=r>0 and hp(g[26])>0 and (s.fluid or 0)>0
    thermal(s,running,load,speed,pressure,dt,r,i,hp(g[26])/5,hp(g[27])/5,math.sin(math.rad(s.roadPitch or 0))*((s.v or 0)<0 and -1 or 1))
    if r>0 and s.temp>107 then s.rWear=(s.rWear or 0)+dt*(s.temp-107)*.02 end
    if i>0 and s.air>82 then s.iWear=(s.iWear or 0)+dt*(s.air-82)*.03 end
    if (s.rWear or 0)>=1 then damage(s,26,s.rWear);s.rWear=0 end
    if (s.iWear or 0)>=1 then damage(s,27,s.iWear);s.iWear=0 end
end
local ratedHp={Basic=128,Speed=196,SuperTurbo=304,Electric=234}
local speedKnee={Basic=42,Speed=55,SuperTurbo=68,Electric=45}
local function integrate(s,k,dt)
    local v=s.v or 0
    local speed=abs(v)
    local gas=k.gas or 0
    local reversing=gas*v<0
    local brake=k.brake or reversing
    local electric=electricMotor(s.engine)
    local running=k.ignition~=false and s.power>0 and Parts.power(s) and ((electric and s.battery>0) or (not electric and s.fuel>0 and Parts.fixed(s,41)>0))
    local load=running and not brake and abs(gas) or 0
    Z.run(s,dt,running,speed*.036,load,brake and 1 or 0,s.boost or 0,abs(s.slip or 0)>16 or abs(s.roadPitch or 0)>6 or (s.front+s.rear<1.9),s.battery,not electric)
    Bank.flow(s,-dt*s.drain)
    local gear=s.trans or 1
    local shift={460,835,1250,1690,2370,2810}
    if s.m1==5 and s.h1>0 then gear=s.gearSet
    elseif speed>shift[gear] and gear<5 then gear=gear+1;s.delay=.14
    elseif gear>1 and speed<shift[gear-1]*.78 then gear=gear-1;s.delay=.1 end
    s.delay=max(0,(s.delay or 0)-dt)
    if s.m1==7 then s.delay=min(s.delay,.055) end
    s.trans=gear
    s.rpm=running and math.floor(850+min(1,speed/shift[gear])*4900+load*460) or 0
    s.rawBoost=ease(s.turbo and (s.rawBoost or s.boost or 0) or 0,s.turbo and load*clamp((s.rpm-1050)/2850,0,1) or 0,load>0 and 2.4 or 5,dt)
    P.cool(s,running,load,speed*.036,(s.boost or 0)+s.compression*.42,dt)
    s.boost=s.rawBoost*s.limit
    local extra=(1+.22*s.boost)*s.torque
    local steer=ease(s.wheelAngle or 0,k.turn or 0,6,dt)
    s.wheelAngle=steer
    local front,rear=s.front,s.rear
    local split=s.split or front/max(.01,front+rear)
    local traction=min(front,split*1.45)+min(rear,(1-split)*1.45)
    local limit=gas<0 and 530 or min(3020,2880*gearRatio*extra*math.sqrt(s.power))
    local torque=({1.35,1.13,.97,.85,.77,.71})[gear]
    if s.delay>0 and not electric then torque=torque*.36 end
    local p=motors[s.engine]
    s.shaftHp,s.motorFlow,s.batteryDrive=0,0,electric
    local drive,costScale
    if p then
        local m=s.motorBand or {}
        s.motorBand=m
        if p.code=="Riteg" then
            s.stormDrive=running and clamp((s.stormDrive or 0)+dt*(s.inStorm and 1/12 or -1/8),0,1) or 0
        end
        local direction=gas<0 and -1 or 1
        local vkm=speed*.036
        local shiftLoss=s.delay>0 and not electric and .36 or 1
        local ceiling=p.ceiling+(p.code=="Riteg" and 40*(s.stormDrive or 0) or 0)
        local range=clamp(((gas<0 and 530 or min(3020,ceiling*gearRatio/.036))-speed)/340,0,1)
        local base=485*accelRatio*(1+.0015*(p.base-128))*s.torque*torque*load*s.factor*range
        local add=Motor.run(m,p,vkm,load,dt,s.torque,s.limit,s.turbo,s.stormDrive or 0,
            s.factor*shiftLoss*range,traction>0 and 1 or 0)
        local grip=930*traction
        local used=min(add,max(0,grip-base))
        if used<add then
            local share=used/add
            m.delivered=m.delivered*share
            m.rate=1+(m.rate-1)*share
        end
        if running and not s.jammed then
            s.shaftHp=m.shaftHp*shiftLoss*range
        end
        s.boost=running and m.pressure or 0
        drive=direction*(min(grip,base)+used)
        costScale=Motor.rate(m,p,s)
        if not running then Motor.off(m) end
    else
        s.motorBand=nil
        drive=gas*load*s.factor*min(750*traction,485*accelRatio*s.power*extra*torque)*clamp((limit-speed)/340,0,1)
        if drive~=0 then
            s.shaftHp=(ratedHp[s.engine] or 0)*load*extra*min(1,speed*.036/(speedKnee[s.engine] or 50))
                *((s.delay>0 and not electric) and .36 or 1)
        end
    end
    local slope=math.sin(math.rad(s.roadPitch or 0))
    local drag=49+.000026*speed*speed+(load==0 and 55 or 0)
    if brake then drag=drag+1050*min(1,(front+rear)/2) end
    if k.brake then drag=max(drag,800) end
    if brake then drag=drag*s.stop end
    local before=v
    local lift=(s.strayUntil or 0)>os.clock() and (s.strayLift or 0) or 0
    v=v+dt*(drive/(1-lift)-950*slope*(1-lift))
    drag=drag*(1-lift*.45)
    v=v>0 and max(0,v-drag*dt) or min(0,v+drag*dt)
    if brake and (v*before<=0 or abs(v)<3) then v=0 end
    s.v=clamp(v,-680,3320) -- downhill headroom above the powered range
    local angle=steer*math.rad(32)/(1+speed/1150)
    local yawRate=v*math.tan(angle)/575*min(1,front)*s.steer
    local lateral=clamp(yawRate*v,-940,940)
    local grip=max(.1,rear)/(1+.5*s.mass)*(k.brake and .44 or 1)
    s.slip=ease(s.slip or 0,-lateral/(6*grip),7,dt)
    if abs(v)<10 then s.slip=0 end
    s.yaw=(s.yaw+math.deg(yawRate*dt))%360
    s.lean=clamp(-lateral*.004*(1+s.mass)/s.damping,-4,4)
    s.squat=clamp((v-before)/dt*.002,-2.5,1.5)
    if running then
        local cost
        if p then
            cost=(p.idle+(p.draw-p.idle)*load)*costScale
        else
            cost=(.006+load*(.055+speed*.000064))*(rates[s.engine] or 1)*(1+.33*s.boost)*s.burn*s.cost*(electric and 1.3 or 1)
        end
        -- Same draw as debited below, separate from body health and regen.
        s.motorFlow=cost
        if s.source==1 then s.batteryDrive=true;s.motorFlow=s.drain end
        if electric then Bank.flow(s,-dt*cost)
        else s.fuel=max(0,s.fuel-dt*cost);if s.source==0 then Bank.flow(s,dt*.045) end end
    end
end
-- Bay 2 is a kinematic vehicle. Integrate the same four forces on the host.
P.clearField=L.reset
P.fieldActive=L.live
function P.fieldState(s)
    local h=s.lim
    if not h or not h.on then return "0,0,0,0,0,0" end
    return string.format("%d,%d,%.3f,%d,%d,%d",h.landing and 2 or 1,math.floor(h.height*100+.5),h.net,
        math.floor(h.hot),h.lost,h.fast and 1 or 0)
end
function P.remoteField(s,a)
    s.limRemote=nil
    if (a.limOn or 0)>0 then
        s.limRemote={on=true,landing=a.limOn==2,height=a.limHeight/100,net=a.limNet,hot=a.limHot,
            lost=a.limLost,fast=a.limFast==1,low=a.battery<=30}
    end
end
local function flight(s,k,dt,ground,blocked)
    local h=s.lim
    if not h or not (h.request or h.on) then return false end
    local groundZ=ground({X=s.x,Y=s.y,Z=s.z},s.yaw,true)
    if type(groundZ)~="table" then L.fault(s,"Нет опоры");return false end
    local seen,floor=0,nil
    for i=1,4 do
        local z=groundZ[i]
        if z then seen=seen+1;floor=(floor or 0)+z end
    end
    if floor then floor=floor/seen+72 end
    if h.request and not h.on and seen<3 then L.fault(s,"Нет опоры");return false end
    if seen>=3 and (seen==4 or not h.safe) then h.safe={x=s.x,y=s.y,z=floor} end
    if seen==0 and h.safe and s.z<h.safe.z-950 then
        -- Same last solid position for host and guest if there is no collision floor.
        s.x,s.y,s.z=h.safe.x,h.safe.y,h.safe.z
        s.v,s.vz,s.slip,s.roll,s.pitch=0,0,0,0,0
        L.fault(s,"Потеря опоры")
        return true
    end
    local n=math.ceil(dt*100)
    local speed=math.sqrt((s.v or 0)^2+(s.slip or 0)^2)*.036
    local electric=electricMotor(s.engine)
    local running=k.ignition~=false and not k.park and s.power>0 and Parts.power(s) and ((electric and s.battery>0) or (not electric and s.fuel>0 and Parts.fixed(s,41)>0))
    local load=running and not k.brake and (k.gas or 0)>0 and 1 or 0
    Z.run(s,dt,running,speed,load,0,s.boost or 0,false,s.battery,not electric)
    P.cool(s,running,load,speed,s.boost or 0,dt)
    s.boost=ease(s.boost or 0,s.turbo and load*s.limit or 0,3,dt)
    local x,y,yaw=s.x,s.y,s.yaw
    local travel=0
    for j=1,n do
        local d=dt/n
        local a,b=math.rad(s.pitch or 0),math.rad(s.roll or 0)
        local vz=(s.vz or 0)/100
        local r,f=(s.slip or 0)/100,(s.v or 0)/100
        local drive={engine=s.engine,gas=k.gas or 0,turn=k.turn or 0,brake=k.brake,enabled=running,
            capacity=200,battery=s.battery*2,forward=f,right=r,yaw=h.spin,legs={}}
        for i,q in ipairs(L.points) do
            local z=groundZ[i]
            local arm=q[1]-.17
            drive.legs[i]={gap=z and (s.z-z-72)/100+a*arm-b*q[2] or nil,vz=vz+h.va*arm-h.vr*q[2]}
        end
        local forces,u=L.solve(s,drive,d)
        if not forces then
            if not floor or s.z-floor>60 then
                h.on=true;h.landing=true;h.height=0;h.ramp=.0001
                u={delta=0,z=-9.81,f=0,r=0,angular=0,p=0,roll=0}
            else
                s.vz=0
                if not h.message then s.z=floor end
                return j>1
            end
        end
        Bank.flow(s,u.delta-d*(s.drain or 0))
        local rot=clamp(h.spin+d*u.angular,-1.55,1.55)
        local delta=d*rot
        h.spin=rot
        h.va=clamp(h.va+d*u.p,-1.25,1.25)
        h.vr=clamp(h.vr-d*u.roll,-1.25,1.25)
        s.pitch=clamp(math.deg(a+d*h.va),-24,24)
        s.roll=clamp(math.deg(b+d*h.vr),-24,24)
        s.vz=(vz+d*u.z)*100
        s.z=s.z+s.vz*d
        if floor and s.z<floor then
            s.z=floor;s.vz=max(0,s.vz)
        end
        f,r=f+u.f*d,r+u.r*d
        local angle=math.rad(yaw)
        x=x+(f*math.cos(angle)-r*math.sin(angle))*100*d
        y=y+(f*math.sin(angle)+r*math.cos(angle))*100*d
        travel=travel+math.sqrt(f*f+r*r)*100*d
        yaw=(yaw+math.deg(delta))%360
        s.v=(f*math.cos(delta)+r*math.sin(delta))*100
        s.slip=(r*math.cos(delta)-f*math.sin(delta))*100
    end
    local hit,side=false,0
    if travel>.01 then hit,side=blocked(s,yaw,s.v<0 and -travel or travel,{x=x,y=y,z=s.z,yaw=yaw}) end
    if hit then
        stopDoor(s,side,x,y,yaw,s.v<0 and -travel or travel)
        impact(s,side,s.v>=0,abs(s.v),dt);s.v=0;s.slip=0;h.spin=0
    else
        s.x,s.y,s.yaw=x,y,yaw
        s.km=(s.km or 0)+travel/100000
    end
    s.wheelAngle=ease(s.wheelAngle or 0,k.turn or 0,6,dt)
    s.flex=0
    s.rpm=running and math.floor(850+load*2000+min(2000,speed*18)) or 0
    s.shaftHp=0
    s.batteryDrive=electric or s.source==1
    s.motorFlow=running and (s.batteryDrive and (s.drain or 0) or .006*(s.cost or 1)) or 0
    if running and not electric then s.fuel=max(0,s.fuel-.006*dt*(s.cost or 1)) end
    return true
end

-- Run the normal motor and thermal model once, with the brakes locked.
-- No wheel travel, ground resampling or flight commands from an empty seat.
function P.idle(s,dt)
    P.prepare(s)
    dt=clamp(dt,0,.1)
    if dt<=0 then return end
    s.v,s.slip,s.turn=0,0,0
    local yaw=s.yaw
    local n=math.ceil(dt*90)
    local k={ignition=true,gas=0,turn=s.wheelAngle or 0,brake=true,park=true}
    for i=1,n do
        integrate(s,k,dt/n)
        s.v,s.slip,s.yaw=0,0,yaw
    end
end
function P.step(s,k,dt,ground,blocked)
    P.prepare(s)
    dt=clamp(dt,0,.1)
    if dt==0 then return end
    L.idle(s,dt)
    if s.m3==14 and flight(s,k,dt,ground,blocked) then return end
    local n=math.ceil(dt*90)
    local x,y,yaw=s.x,s.y,s.yaw
    local travel=0
    for i=1,n do
        integrate(s,k,dt/n)
        local a=math.rad(s.yaw)
        x=x+(s.v*math.cos(a)-s.slip*math.sin(a))*dt/n
        y=y+(s.v*math.sin(a)+s.slip*math.cos(a))*dt/n
        travel=travel+s.v*dt/n
    end
    local z,pitch,roll,flex=ground({X=x,Y=y,Z=s.z},s.yaw)
    if z and (s.strayUntil or 0)>os.clock() then z=z+42*(s.strayLift or 0) end
    local hit,side
    if abs(travel)>.001 or abs(s.slip or 0)>.1 or s.yaw~=yaw then
        local target=s.yaw;s.yaw=yaw
        hit,side=blocked(s,target,travel,{x=x,y=y,z=s.z,yaw=target})
        s.yaw=target
    end
    if z then z=z+s.lift end
    if not z or abs(z-s.z)>82+math.max(0,s.lift) or hit then
        if hit or (z and z>s.z) then impact(s,side,travel>=0,abs(s.v),dt) end
        local target=s.yaw
        s.yaw=yaw
        if hit and z and abs(z-s.z)<=82+max(0,s.lift) then stopDoor(s,side,x,y,target,travel) end
        s.v=0;s.slip=0;s.vz=0;return
    end
    s.x,s.y=x,y
    for i=1,n do
        s.vz=(s.vz or 0)+((z-s.z)*285*s.spring-(s.vz or 0)*28*s.damping)*dt/n
        s.z=s.z+s.vz*dt/n
    end
    s.roadPitch=pitch or 0
    s.pitch=ease(s.pitch or 0,s.roadPitch+s.squat,11,dt)
    s.roll=ease(s.roll or 0,(roll or 0)+s.lean,11,dt)
    s.flex=flex
    s.km=s.km+abs(travel)/100000
    s.spin=((s.spin or 0)+math.deg(travel/58))%360
end
return P
