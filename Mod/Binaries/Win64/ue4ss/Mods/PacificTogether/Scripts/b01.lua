local U,C,X,D,S=require("UEHelpers"),require("common"),require("b01mesh"),require("b01control"),require("b01screen")
local B={};local abs,min,max=math.abs,math.min,math.max
local valid,V,R,col=X.valid,X.vec,X.rot,X.col
local Lids=require("b01hatch")
local Audio=require("b01audio")
local Panel=require("b01panel")
local Cargo=require("b01cargo")
local Swing=require("b01swing")
local Scan=require("b01scan")
local events={lights="sfx_car_lever_headlights_",lamp="sfx_car_light_int_",
    wipers="sfx_car_lever_windshield_",field="sfx_car_item_bracerShield_"}
local function sound(ctx,event)
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if valid(ak) then ak:PostEventAtLocationByName(event,ctx.actor:K2_GetActorLocation(),R(),U.GetWorldContextObject()) end
end
local function radio(k)
    -- PacificTogether has one radio bus per session. Use the existing component, never send a car control packet.
    local cm=FindFirstOf("BP_CarManager_C")
    if not valid(cm) then return end
    local main=require("car").theCar(true)
    if not valid(main) then return end
    for _,r in ipairs(FindAllOf("BP_CarPart_Internal_Radio_C") or {}) do
        if valid(r) then
            local parent=r:GetAttachParentActor()
            if valid(parent) and parent:GetAddress()==main:GetAddress() and valid(r.BP_RadioComponent) then
                local rc=r.BP_RadioComponent
                if k=="radio" then rc:TogglePlayback()
                elseif k=="next" then rc:ChangeChannel(1)
                elseif k=="prev" then rc:ChangeChannel(-1)
                elseif k=="volup" then rc:VolUp()
                elseif k=="voldown" then rc:VolDown() end
                return cm.CarState_RadioOnOff==true
            end
        end
    end
end
function B.command(s,k,t)
    if D.command(s,k,t,radio) then
        local d=D.init(s)
        if k=="radio" or k=="prev" or k=="next" then d.listen=d.radio end
        return true
    end
end
-- The stock walls have shared radii, not per-player geometry. Apply only a bounded offset when
-- the live front meets the truck. Never write a timer, quest flag, collapse flag or saved value.
local storm
local function release()
    local st=storm and C.resolve(storm.lease)
    if st then
        for _,k in ipairs({"Vol_Rad_Main","Vol_Rad_Weak"}) do
            local e=storm[k]
            if e and abs(st[k]-e.last)<.05 then st[k]=e.base end
        end
    end
    storm=nil
end
local function field(s,r,t)
    if r<=0 or (s.map or ""):find("Garage",1,true) then if storm then release() end;return end
    if storm and t<storm.next then D.init(s).pushing=storm.push;return end
    local st=storm and C.resolve(storm.lease)
    if not st then
        storm={next=t+.5}
        local world=U.GetWorld():GetFullName()
        for _,o in ipairs(FindAllOf("BP_ZoneStorm_Base_C") or {}) do
            if valid(o) and o:GetWorld():GetFullName()==world and not o.Collapsed then
                st=o;storm.lease=C.lease(o);break
            end
        end
    end
    if not st then return end
    if st.Collapsed then storm=nil;return end
    local c=st.GobblerCenterLocation
    if not c or type(c.X)~="number" or type(c.Y)~="number" then c=st:K2_GetActorLocation() end
    local dist=math.sqrt((s.x-c.X)^2+(s.y-c.Y)^2)
    if dist~=dist or dist>1e7 then return end
    storm.next=t+.1;storm.push=false
    for _,k in ipairs({"Vol_Rad_Main","Vol_Rad_Weak"}) do
        local value=st[k];local old=storm[k]
        if type(value)=="number" and value>100 and value<1e7 then
            local base=old and abs(value-old.last)<.05 and old.base or value
            local span=r*100
            local offset=max(0,span-abs(dist-base))
            if offset>0 or old then st[k]=base+offset end
            storm[k]=offset>0 and {base=base,last=st[k]} or nil
            if offset>0 then storm.push=true end
        end
    end
    D.init(s).pushing=storm.push
end
function B.tick(s,t,dt,garage)
    local d=D.init(s)
    if d.listen and t>=(d.radioAt or 0) then
        d.radioAt=t+.5
        pcall(function()local cm=FindFirstOf("BP_CarManager_C");d.radio=valid(cm) and cm.CarState_RadioOnOff==true and s.battery>0 end)
    end
    local r=D.update(s,t,dt)
    local ok,err=pcall(field,s,garage and 0 or r,t)
    if not ok and not d.warned then d.warned=true;C.log("PT|B01 field %s",tostring(err)) end
end
function B.cleanup(body,travel)
    if travel then storm=nil;pcall(Audio.travel);return end
    if storm then pcall(release);storm=nil end
    if body and body.truck then pcall(Scan.clear,body.truck);S.release(body.truck);pcall(Audio.stop,body.truck) end
end
local I=require("b01input")
local function wrap(a)return (a+180)%360-180 end
local function bound(x,l,h)return min(h,max(l,x))end
-- Called from the driver's camera loop. The host chooses one duration for this attempt.
-- A full bar commits once, even if the driver holds the key past ignition.
function B.cancelStart(body,send)
    local ctx=body and body.truck
    if not ctx then return end
    local h=ctx.hold
    if h and not h.done and not h.legacy then send("key:cancel:"..h.id) end
    ctx.hold,ctx.startUI,ctx.startError,ctx.flash=nil,nil,nil,nil
end
local function ignition(body,d,send,t,focus,press,down,legacy)
    local ctx=body.truck
    local h=ctx.hold
    ctx.startUI=nil
    if h and h.done and d.key then
        ctx.flash=t+.16;h=nil;ctx.hold=nil
    end
    if h and not h.done and (not down(h.bind) or (h.bind==I.use and not focus) or t-h.last>.35) then
        B.cancelStart(body,send);h=nil
    end
    if press and not h then
        ctx.startError,ctx.flash=nil,nil
        if d.key then
            send(legacy and "dash:key" or "key:off")
        else
            ctx.startNumber=(ctx.startNumber or 0)%63+1
            h={bind=press,id=ctx.startNumber,legacy=legacy,created=t,last=t,frac=0}
            ctx.hold=h
            if legacy then h.cs=math.random(50,150);h.begin=t
            else send("key:down:"..h.id) end
        end
    end
    if h then
        h.last=t
        local ack=d.startToken==h.id
        if ack and not h.cs then h.cs=d.startCS;h.begin=t end
        if (not h.cs and t-h.created>1) or (h.cs and not h.legacy and not ack and not h.done)
            or (h.done and t-h.done>1) then
            B.cancelStart(body,send)
            ctx.startError=t+.9;h=nil
        elseif h.cs and not h.done then
            h.frac=bound((t-h.begin)*100/h.cs,0,1)
            if h.frac>=1 then
                h.done=t
                send(h.legacy and "dash:key" or "key:run:"..h.id)
            end
        end
    end
    if h then
        ctx.startUI={value=h.frac,on=h.done~=nil}
        return "["..h.bind.."] Запуск двигателя"
    end
    if not focus then return end
    local failed=ctx.startError and ctx.startError>t
    if failed and not d.key then return "Запуск невозможен" end
    ctx.startUI={value=d.key and 1 or 0,on=d.key==true,steady=d.key and t>=(ctx.flash or 0)}
    return "["..I.use.."] "..(d.key and "Заглушить" or "Удерживать для запуска")
end
function B.camera(body,pc,send,t,state,legacy)
    local ctx=body.truck
    if not ctx then return false end
    local v=pc:GetControlRotation()
    local function held(k)return pc:IsInputKeyDown({KeyName=FName(k)}) end
    local function axis(k)return held(k) and 1 or 0 end
    local function edge(k)
        local now=held(k);local rise=now and ctx.keys[k]==false;ctx.keys[k]=now
        return rise and not pc.bShowMouseCursor
    end
    if not ctx.viewing then
        I.refresh();ctx.keys={};ctx.prevY=v.Yaw;ctx.prevP=v.Pitch;ctx.yaw=D.eye.yaw;ctx.pitch=D.eye.pitch
        ctx.viewing=true;ctx.chase=false;ctx.zoom=false;ctx.page=false
        pcall(function()ctx.oldFov=body.cam.FieldOfView end)
    end
    local dt=min(.08,t-(ctx.viewTime or t));ctx.viewTime=t
    if edge("F4") then ctx.chase=not ctx.chase;ctx.zoom=false end
    if not pc.bShowMouseCursor and not ctx.chase and not ctx.zoom then
        ctx.yaw=bound(ctx.yaw+wrap(v.Yaw-ctx.prevY)+dt*63*(axis("Right")-axis("Left")),-102,84)
        ctx.pitch=bound(ctx.pitch+wrap(v.Pitch-ctx.prevP)+dt*52*(axis("Up")-axis("Down")),-57,35)
        if edge("MiddleMouseButton") then ctx.yaw,ctx.pitch=D.eye.yaw,D.eye.pitch end
    end
    ctx.prevY,ctx.prevP=v.Yaw,v.Pitch
    local target,hint
    if ctx.zoom=="monitor" then target,hint="monitor","Б-01 • назад"
    elseif ctx.zoom then target,hint="map","АРК • назад"
    elseif not ctx.chase and ctx.yaw< -58 then target,hint="exit","Выйти из кабины"
    elseif not ctx.chase then target,hint=D.focus(ctx.yaw,ctx.pitch) end
    local k=I.pick(edge,target)
    local use=edge(I.use)
    local focus=target=="key" and not pc.bShowMouseCursor
    local press=use and focus and I.use or (k=="key" and "I" or nil)
    if k=="key" then k=nil end
    if use and target and not focus then k=target end
    local start=ignition(body,state and state.b01 or {},send,t,focus,press,function(key)
        return not pc.bShowMouseCursor and held(key)
    end,legacy)
    if k=="exit" then send("exit");k=nil end
    if k=="map" then ctx.zoom=not ctx.zoom;ctx.page=false
    elseif k=="monitor" then ctx.zoom=not ctx.zoom and "monitor" or false
    elseif k=="page" then ctx.page=not ctx.page
    elseif k then send("dash:"..k) end
    ctx.prompt=start or (hint and "["..I.use.."] "..hint or nil)
    local fov=ctx.chase and (ctx.oldFov or 90) or ctx.zoom=="monitor" and 73 or ctx.zoom and 53 or 100
    if ctx.fov~=fov then pcall(function()body.cam:SetFieldOfView(fov)end);ctx.fov=fov end
    if ctx.chase then return false end
    if ctx.zoom=="monitor" then body.cam:K2_SetRelativeLocationAndRotation(V(185.2,33.1,138),R(24,-4.55),false,{},true)
    elseif ctx.zoom then body.cam:K2_SetRelativeLocationAndRotation(V(174,-3,145),R(4.2,-8),false,{},true)
    else body.cam:K2_SetRelativeLocationAndRotation(V(D.eye.x,D.eye.y,D.eye.z),R(ctx.yaw,ctx.pitch),false,{},true) end
    body.inCab=true
    return true
end
function B.unseat(body)
    local ctx=body and body.truck
    if not ctx then return end
    ctx.hold,ctx.startUI,ctx.startError,ctx.flash=nil,nil,nil,nil
    S.release(ctx);ctx.viewing=nil;ctx.prompt=nil;body.inCab=false
end
-- Simple moving solids, all coordinates in chassis space (cm). Keep visibility/camera
-- traces clear for the suspension, light probes and part interactions.
local hull={
    {-169,0,126,248,123,147}, -- equipment shelter
    {171,0,97,92,111,118},    -- cab
    {338,0,49,75,105,70},     -- engine compartment
    {-1,0,-12,432,106,23},    -- frame / bumpers
}
for _,x in ipairs({323,-190,-314}) do
    for _,side in ipairs({-1,1}) do hull[#hull+1]={x,side*109,-14,54,23,56} end
end
local function collision(ctx)
    ctx.solids={}
    for _,p in ipairs(hull) do
        local c=X.component(ctx,"Engine.BoxComponent",V(p[1],p[2],p[3]))
        c:SetBoxExtent(V(p[4],p[5],p[6]),false)
        c:SetCollisionObjectType(1)
        c:SetCollisionResponseToAllChannels(0)
        for _,id in ipairs({2,5,6}) do c:SetCollisionResponseToChannel(id,2) end
        c:SetCollisionEnabled(3)
        ctx.solids[#ctx.solids+1]=c
    end
    Swing.attach(ctx,X)
end
function B.live(shell,on)
    local ctx=shell and shell.truck
    if not ctx or ctx.live==on then return end
    local actor=C.resolve(shell.lease)
    if not valid(actor) then return end
    if not on then pcall(Scan.hide,ctx);pcall(Audio.stop,ctx);S.release(ctx) end
    actor:SetActorEnableCollision(on)
    actor:SetActorHiddenInGame(not on)
    ctx.live=on
end
function B.attach(shell,actor,root,state)
    local ctx={actor=actor,parent=root,angles={},lights={},last={}}
    local ok,err=pcall(X.start,ctx,state.gear)
    if not ok then X.destroy(ctx);error(err) end
    local okHull,why=pcall(collision,ctx)
    if not okHull then C.log("PT|B01 collision %s",tostring(why)) end
    shell.truck=ctx;shell.chassis=root
end
local function lamps(ctx,d,s)
    local warm=col(1,.83,.5)
    -- Chassis +X is forward. Glass ends at X=428.45, road is at Z=-72.
    -- Keep the outer lamps on when adding the long, narrower inner pair.
    for i,side in ipairs({-1,1}) do
        local light=d.lights and D.intact(s,17+i)
        X.light(ctx,"lamp"..i,V(430.35,side*101,71.5),R(-side*2.7,-4.5),4400,
            col(1,.87,.66),light and 40 or 0,25.5)
        X.light(ctx,"high"..i,V(430.35,side*78,71.5),R(-side*.8,-1.6),8500,
            col(1,.91,.77),light and d.beam and 86 or 0,10)
    end
    X.light(ctx,"cab",V(198,0,202),R(),233,warm,d.lamp and 380 or 0)
    local glow=ctx.instruments.glow or 0
    X.light(ctx,"panel",V(217,-54,140),R(),69,col(1,.54,.19),6.8*glow)
    X.light(ctx,"button",V(217,1,115),R(),14,col(.1,1,.48),d.field and 3.2 or 0)
end
B.lamps=lamps
local wheels={"FL","FR","ML","MR","RL","RR"}
-- Both hinges are at the front. Positive yaw swings the trailing edge to the left.
local doors={{"left","Door_L",61},{"right","Door_R",-61}}
-- The centre of the stowed ring is 84 cm aft of the roof hinge. Negative
-- UE pitch lifts it. Never rotate the fixed bearings or the roof with it.
local function deployRing(ctx,d,dt)
    local target=bound(d.power or 0,0,1)
    local v=ctx.angles.LIM_Ring or 0
    -- Follow field power exactly on the host. Interpolate network samples and
    -- let the spring return the ring even when a fuse instantly cuts the field.
    local step=max(0,dt)*(target>v and .5 or 1/1.5)
    local jam
    v,jam=Swing.step(ctx,d,"ring",v,v+bound(target-v,-step,step),dt)
    if jam and not d.received and d.field then d.field=false;d.power=0;d.pushing=false;release() end
    ctx.angles.LIM_Ring=v
    local angle=-90*v*v*(3-2*v)
    if angle>-.04 then angle=0 elseif angle< -89.96 then angle=-90 end
    X.pose(ctx,"LIM_Ring",0,angle,0)
    if ctx.complete and (angle==0 or angle==-90) and ctx.lastRing~=angle then
        if ctx.lastRing~=nil or angle~=0 then
            local ok,r=pcall(function()return ctx.mesh.LIM_Ring:K2_GetComponentRotation().Pitch end)
            if ok then C.log("PT|B01 roof target=%.0f worldPitch=%.1f",angle,r) end
        end
        ctx.lastRing=angle
    end
end
local function move(ctx,s,a,d,t,dt)
    deployRing(ctx,d,dt)
    Lids.move(ctx,d,dt,X,sound)
    local k=1-math.exp(-dt*15)
    for name,value in pairs(D.angles(a)) do
        local prev=ctx.angles[name] or value
        local now=prev+k*(value-prev)
        ctx.angles[name]=now;X.pose(ctx,name,0,0,now,name=="Steering_wheel" and D.columnLift or 0)
    end
    X.pose(ctx,"Column",0,0,0,D.columnLift)
    for i,n in ipairs(wheels) do
        local f=i<3
        local low=ctx.active and (ctx.active["Wheel_"..n] or ""):sub(-5)=="_Flat"
        X.pose(ctx,"Wheel_"..n,f and (s.wheelAngle or 0)*32 or 0,low and 0 or -(s.spin or 0),0,
            (s.flex or 0)*(i%2==1 and 1 or -1)*(f and 1 or -1)-(a.lift or 0))
    end
    local target=d.drive and 12 or 0
    local shift=ctx.angles.Shifter or target
    shift=shift+bound(target-shift,-dt*75,dt*75)
    ctx.angles.Shifter=shift
    X.pose(ctx,"Shifter",0,shift,0)
    local step=bound(dt/D.swing,0,1)
    for _,q in ipairs(doors) do
        local name=q[2]
        local prev=ctx.angles[name] or 0
        local v=ctx.mesh[name] and bound(prev+(d[q[1]] and step or -step),0,1) or 0
        v=Swing.step(ctx,d,q[1],prev,v,dt)
        ctx.angles[name]=v
        X.pose(ctx,name,q[3]*v*v*(3-2*v),0,0)
        if ctx.complete and ctx.mesh[name] and not ctx.muteDoors then
            if prev<1 and v==1 then pcall(sound,ctx,"sfx_car_door_side_opened_fully")
            elseif prev==1 and v<1 then pcall(sound,ctx,"sfx_car_door_side_close_start") end
        end
    end
    for name,flag in pairs({Beam="beam",Lights="lights",Wipers="wipers",Wash="wash"}) do
        X.pose(ctx,"Toggle_"..name,0,d[flag] and -74 or 0,0)
    end
    local wash=d.wipers or d.wash
    if wash or (ctx.w or 0)>0 then
        ctx.w=(ctx.w or 0)+dt*(d.wash and 1.65 or .95)
        if ctx.w>=1 then ctx.w=wash and ctx.w%1 or 0 end
        local r=41*(1-math.cos(ctx.w*2*math.pi))
        for i=0,1 do X.pose(ctx,"Wiper_"..i,0,0,r) end
    end
    if ctx.prev then
        for key,prefix in pairs(events) do
            if (not not ctx.prev[key])~=(not not d[key]) then pcall(sound,ctx,prefix..(d[key] and "on" or "off")) end
        end
        if ctx.prev.horn~=d.horn then pcall(sound,ctx,"sfx_car_horn_physical_"..(d.horn and "press" or "release")) end
    end
    ctx.prev=ctx.prev or {}
    for key in pairs(events) do ctx.prev[key]=d[key] end
    ctx.prev.horn=d.horn
end
function B.draw(shell,s,a,t,localDriver)
    local ctx=shell.truck
    local dt=math.min(.1,t-(ctx.time or t));ctx.time=t
    local d=D.init(a)
    if t>=(ctx.fit or 0) then X.fit(ctx,s.gear);ctx.fit=t+.20 end
    X.pump(ctx)
    Swing.begin(ctx,s,d,t)
    move(ctx,s,a,d,t,dt)
    do
        local pc=U.GetPlayerController()
        if ctx.cargoUntil and t>=ctx.cargoUntil and not (valid(pc) and pc.bShowMouseCursor) then ctx.cargoUntil=nil end
        Cargo.move(ctx,dt,ctx.cargoUntil~=nil or t<(ctx.peerCargo or 0),d)
    end
    if not ctx.audioFail then
        local ok,err=pcall(Audio.update,ctx,a,d,t,localDriver,s.engine)
        if not ok then
            ctx.audioFail=true;pcall(Audio.stop,ctx);C.log("PT|B01 audio update %s",tostring(err))
        end
    end
    if not ctx.panelFail then
        local ok,err=pcall(Panel.step,ctx,a,d,t,dt)
        if not ok then ctx.panelFail=true;C.log("PT|B01 instruments %s",tostring(err)) end
    end
    if not ctx.lightFail and (t>=(ctx.lightAt or 0) or ctx.lastLights~=d.lights or ctx.lastBeam~=d.beam) then
        ctx.lastLights,ctx.lastBeam=d.lights,d.beam
        ctx.lightAt=t+.12
        local ok,err=pcall(lamps,ctx,d,{gear=s.gear,battery=a.battery})
        if not ok then ctx.lightFail=true;C.log("PT|B01 lights %s",tostring(err)) end
    end
    if ctx.complete and not ctx.attempt then
        ctx.attempt=true
        local ok,err=pcall(S.build,ctx,U.GetPlayerController())
        ctx.uiReady=ok
        C.log("PT|B01 model ready, screens %s",ok and "ok" or tostring(err))
        C.log("PT|B01 instruments v4 ready=%s",tostring(not ctx.panelFail and ctx.finishes[20]~=nil))
    end
    if ctx.uiReady then
        local ok,err=pcall(S.update,ctx,a,d,t,localDriver,s)
        if not ok then ctx.uiReady=false;S.release(ctx);C.log("PT|B01 display %s",tostring(err)) end
    end
    return ctx.uiReady and shell.inCab
end
function B.hint(shell,a,action)
    local ctx=shell and shell.truck
    if not ctx then return action end
    if ctx.startUI and ctx.prompt then return ctx.prompt end
    if ctx.chase then return "[F4] В кабину   •   "..D.gear(a) end
    -- nil clears both the key cap and the text when looking away.
    return ctx.prompt
end
return B
