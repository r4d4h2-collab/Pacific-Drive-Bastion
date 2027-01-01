-- Only the host applies resource changes, movement and component damage.
local C,U,Car,B,Q=require("common"),require("UEHelpers"),require("car"),require("bay2"),require("straycore")
local M={}
local max,min,abs=math.max,math.min,math.abs
local function ok(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
M.ok=ok
local function v(q)return {X=q.x,Y=q.y,Z=q.z}end
local function p(a,yaw)return Q.point(a.X,a.Y,a.Z,yaw) end
local function trace(a,b,ignored)
    local hit={}
    if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),v(a),v(b),0,false,ignored or {},0,hit,true,{},{},0) then
        local q=hit.ImpactPoint
        if q and q.Z then return p(q,a.yaw) end
        return a
    end
end
function M.floor(q)
    return trace(Q.offset(q,0,0,445),Q.offset(q,0,0,-645))
end
function M.clear(a,b,who)
    local ignore={}
    if who and ok(who.actor) then ignore[1]=who.actor end
    if who and ok(who.parent) then ignore[#ignore+1]=who.parent end
    local hit=trace(a,b,ignore)
    return not hit or Q.dist(hit,b)<17
end
local function ground(q,exclude)
    local h=trace(Q.offset(q,0,0,75),Q.offset(q,0,0,-225),exclude)
    return h and q.z-h.z
end
function M.safe(q,c,env)
    if c.busy or c.speed>2000 then return false end
    for _,other in ipairs(env.cars) do if Q.dist(other,q)<825 then return false end end
    for _,who in ipairs(env.players) do if Q.dist(who,q)<820 then return false end end
    -- Wheel support, roof clearance, both flanks and the cabin at the return point.
    for _,r in ipairs({-107,0,107}) do
        for _,f in ipairs({-236,-100,52,198,283}) do
            local spot=Q.offset(q,f,r,0)
            local h=ground(spot)
            if not h or h<29 or h>135 then return false end
            if trace(Q.offset(spot,0,0,-14),Q.offset(spot,0,0,166)) then return false end
        end
        for _,h in ipairs({-11,48,108}) do
            if trace(Q.offset(q,-282,r,h),Q.offset(q,315,r,h)) then return false end
        end
    end
    return true
end
function M.warp(c,q)
    if c.follow then return true end
    if c.id==2 then
        local s=c.state
        s.x,s.y,s.z,s.yaw=q.x,q.y,q.z+8,q.yaw
        s.v,s.slip,s.vz=0,0,0
        B.straySave(false,true)
        return true
    end
    -- TeleportTo rejects blocking collision. Do not force a move on failure.
    if not ok(c.actor) or not ok(c.body) then return false end
    local to={X=q.x,Y=q.y,Z=q.z+12}
    local good=c.actor:K2_TeleportTo(to,{Pitch=0,Yaw=q.yaw,Roll=0})
    if not good then return false end
    local z={X=0,Y=0,Z=0}
    pcall(function()c.body:SetPhysicsLinearVelocity(z,false,FName("None"));c.body:SetPhysicsAngularVelocityInDegrees(z,false,FName("None"))end)
    return true
end
local function sampleMain()
    local a,cm=Car.theCar(true),Car.carManager()
    if not ok(a) or not ok(cm) or not ok(a.Chassis) then return end
    local rot=a:K2_GetActorRotation()
    local pos=p(a:K2_GetActorLocation(),rot.Yaw)
    local velocity=a.Chassis:GetPhysicsLinearVelocity(FName("None"))
    if Car.ga and Car.ga.host then
        pos.follow=true
        local sample=Car.ga.motion()
        if sample and sample.v then velocity=sample.v end
    end
    pos.id=1;pos.body=a.Chassis;pos.actor=a;pos.cm=cm
    pos.speed=math.sqrt(velocity.X^2+velocity.Y^2)
    pos.power=tonumber(cm.AggregateBatteryCurrent) or 0
    pos.passenger=Car.strayPassenger()
    pos.safe=abs(velocity.Z)<190 and abs(rot.Pitch)<16 and abs(rot.Roll)<16
    if pos.safe and pos.speed>40 then
        local dz=ground(pos,{a})
        pos.safe=dz and dz>26 and dz<126 or false
    else pos.safe=false end
    local engine=Car.manifestation(cm,"Essentials.Engine")
    pos.electric=ok(engine) and engine:GetFullName():find("Electric",1,true)~=nil
    return pos
end
function M.cars(net)
    local a=sampleMain()
    if not a then return {} end
    local t={a}
    if net then
        local s,pilot,busy=B.strayCar()
        if s then
            local b=Q.point(s.x,s.y,s.z,s.yaw)
            b.id=2;b.speed=abs(s.v or 0);b.power=(s.battery or 0)*.3;b.pilot=pilot
            b.passenger=true;b.busy=busy;b.state=s;b.electric=s.engine=="Electric"
            b.safe=ok(pilot) and not busy and abs(s.pitch or 0)<16 and abs(s.roll or 0)<16 and abs(s.vz or 0)<190
                and not (s.lim and s.lim.on)
            t[2]=b
        end
    end
    return t
end
local function metal(path)
    return path:find("Body_",1,true) and (path:find("Door_",1,true) or path:find("Panel_",1,true) or path:find("Bumper_",1,true))
        and not (path:find("Glass",1,true) or path:find("Lead",1,true) or path:find("Crude",1,true)
            or path:find("Plastic",1,true) or path:find("Acid",1,true) or path:find("Anticorr",1,true))
end
local function equipment(c)
    local box=Car.equipped()
    if not ok(box) then return end
    local left=c.fuelLoss
    local touched=false
    box.Slots:ForEach(function(_,ref)
        local slot=ref:get()
        local it=Car.itemOf(slot)
        if not it or not ok(it.Archetype) then return end
        local path=it.Archetype:GetFullName()
        local rust=c.rust>0 and metal(path)
        if not rust and left<=0 then return end
        local obj=Car.manifestation(c.cm,Car.slotName(slot))
        if not obj then return end
        local parts=Car.propComps(obj)
        local hp,fuel=Car.readPart(parts)
        if rust and hp and hp>1 and ok(parts.h) then parts.h:SetHealth(max(1,hp-c.rust)) end
        if left>0 and fuel and fuel>0 and ok(parts.f) and
            (path:find("Tank") or path:find("Engine") or path:find("Fuel")) then
            local amt=min(left,fuel)
            parts.f["Set Fuel"](parts.f,fuel-amt)
            left=left-amt;touched=true
        end
    end)
    if touched then c.cm:UpdateAggregateFuel() end
end
local maxima={ IA_Attach_Body_Panel_Steel_Resist_Radiation=60,IA_Attach_Body_Panel_Steel_Resist_Electric=60,IA_Attach_Body_Panel_Steel_Resist_Acid=60,IA_Attach_Body_Panel_Steel_Resist_Physical=65,IA_Attach_Body_Panel_Steel_Double=55,IA_Attach_Body_Panel_Steel_Basic=40,IA_Attach_Body_Panel_Junk=30,IA_Attach_Body_Panel_Titanium_Resist_Radiation=90,IA_Attach_Body_Panel_Titanium_Resist_Electric=90,IA_Attach_Body_Panel_Titanium_Resist_Acid=90,IA_Attach_Body_Panel_Titanium_Resist_Physical=90,IA_Attach_Body_Panel_Titanium_Double=120,IA_Attach_Body_Panel_Titanium_Basic=60,IA_Attach_Body_Door_Steel_Resist_Radiation=60,IA_Attach_Body_Door_Steel_Resist_Electric=60,IA_Attach_Body_Door_Steel_Resist_Acid=60,IA_Attach_Body_Door_Steel_Resist_Physical=65,IA_Attach_Body_Door_Steel_Double=55,IA_Attach_Body_Door_Steel_Basic=40,IA_Attach_Body_Door_Junk=30,IA_Attach_Body_Door_Titanium_Resist_Radiation=90,IA_Attach_Body_Door_Titanium_Resist_Electric=90,IA_Attach_Body_Door_Titanium_Resist_Physical=90,IA_Attach_Body_Door_Titanium_Resist_Acid=90,IA_Attach_Body_Door_Titanium_Double=120,IA_Attach_Body_Door_Titanium_Basic=60,IA_Attach_Body_Bumper_Resist_Radiation=60,IA_Attach_Body_Bumper_Resist_Electric=60,IA_Attach_Body_Bumper_Resist_Acid=60,IA_Attach_Body_Bumper_Junk=45,IA_Attach_Body_Bumper_Basic=50,IA_Attach_Body_Bumper_Resist_Physical=75,IA_Attach_Body_Bumper_Basic2=60,IA_Attach_Body_Bumper_Absorb=90,IA_Attach_Body_Bumper_Magnet=50
}
local function affectBay(c,dt)
    local s=c.state
    s.strayUntil=os.clock()+.35;s.strayLift=c.lighten
    local changed=false
    if c.drain>0 then s.battery=max(0,s.battery-c.drain/.3);changed=true end
    if c.fuelLoss>0 then s.fuel=max(0,s.fuel-c.fuelLoss);changed=true end
    if c.fx~=0 or c.fy~=0 then
        local t=math.rad(c.yaw)
        if not c.busy and c.pilot then
            s.v=(s.v or 0)+c.fx*math.cos(t)+c.fy*math.sin(t)
            s.slip=(s.slip or 0)-c.fx*math.sin(t)+c.fy*math.cos(t)
        end
    end
    if c.rust>0 and not c.busy then
        for i=6,17 do
            local spec=s.gear[i]
            if spec and metal(spec) then
                local hp=tonumber(spec:match(":h([^:]+)")) or maxima[spec:match("/(IA_Attach_Body_%w[%w_]*)")]
                if hp and hp>1 then
                    local tag=string.format(":h%.3f",max(1,hp-c.rust))
                    s.gear[i]=spec:find(":h",1,true) and spec:gsub(":h[^:]+",tag) or spec..tag
                    changed=true
                end
            end
        end
    end
    if changed then B.straySave(c.rust>0,false) end
end
local blackout,mass,loopId
local function resetMass()
    if not mass then return end
    local b=C.resolve(mass.body)
    if ok(b) then b:SetMassScale(FName("None"),mass.old) end
    mass=nil
end
local function restoreLights()
    if not blackout then return end
    local car,cm=C.resolve(blackout.a),C.resolve(blackout.cm)
    if ok(car) and ok(cm) and cm.CarLightsOn==false then car:ToggleHeadlights() end
    blackout=nil
end
function M.reset(travel)
    if not travel then pcall(resetMass);pcall(restoreLights) end
    blackout,mass,loopId=nil,nil,nil
end
local function massScale(c)
    if c.lighten<=0 then resetMass();return end
    if mass and C.resolve(mass.body)~=c.body and mass.body.key~=C.identity(c.body) then resetMass() end
    if not mass then
        local old=tonumber(c.body:GetMassScale(FName("None")))
        if old and old>.001 then mass={old=old,body=C.lease(c.body)} end
    end
    if mass then c.body:SetMassScale(FName("None"),mass.old*(1-c.lighten)) end
end
local function physical(c,dt)
    if c.lighten>0 or mass then pcall(massScale,c) end
    if c.fx~=0 or c.fy~=0 or c.lighten>0 then
        -- Also reduce apparent weight, including vehicles whose physics asset fixes mass.
        local vz=c.lighten*980*dt
        c.body:AddImpulse({X=c.fx,Y=c.fy,Z=vz},FName("None"),true)
    end
end
function M.apply(c,dt)
    if c.id==2 then affectBay(c,dt);return end
    if c.drain>0 and c.power>0 then c.cm["Drain All Batteries"](c.cm,min(c.power,c.drain),{},{}) end
    if c.fuelLoss>0 or c.rust>0 then equipment(c) end
    if c.jam then
        if c.cm.CarLightsOn==true then
            blackout={a=C.lease(c.actor),cm=C.lease(c.cm)}
            c.actor:ToggleHeadlights()
        end
    else restoreLights() end
    if c.follow then pcall(resetMass) else physical(c,dt) end
end
-- Optional guest-authoritative physics. Inventory stays on the host.
function M.pilot(e,dt)
    if not (Car.ga and Car.ga.mine and e and (e.kind==10 or e.kind==5 or e.kind==8)) then
        if mass then pcall(resetMass) end
        return
    end
    local a=Car.theCar(false)
    if not ok(a) or not ok(a.Chassis) then return end
    local c=p(a:K2_GetActorLocation(),a:K2_GetActorRotation().Yaw)
    c.body=a.Chassis;c.actor=a;c.id=1;c.lighten=0;c.fx=0;c.fy=0
    if e.kind==8 and e.flags==128 and e.id~=loopId then
        loopId=e.id
        local d=Q.dist(e.pos,c)
        local u=c.body:GetPhysicsLinearVelocity(FName("None"))
        c.speed=math.sqrt(u.X*u.X+u.Y*u.Y)
        if d>2000 and d<6200 and M.safe(e.pos,c,{cars={c},players={}}) then M.warp(c,e.pos) end
    elseif e.phase>1 then Q.forces(c,e.kind,e.pos,dt) end
    physical(c,dt)
end
return M
