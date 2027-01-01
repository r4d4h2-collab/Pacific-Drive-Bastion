-- B-01 cooperative truck. Never register as BP_PlayerCarNew: car/loot have one inventory manager.
local U,C,N,A=require("UEHelpers"),require("common"),require("net"),require("baystate")
local car,ov=require("car"),require("overlay")
local B,D=require("b01"),require("b01control")
local M={}
local Post=require("post07")
local PL,Shop=Post.logic,Post.shop
local site,ownedNew,postAt,autoAt
local function hostPost(state,id)
    if not id or not state then return end
    PL.load(state,id,ownedNew)
    ownedNew=false
end
local W,G,L=require("baywork"),require("baygear"),require("loot")
local P=require("bayphysics")
local cluster
do
    local ok,mod=pcall(require,"zecluster")
    if ok then cluster=mod;cluster.connect(C,N) else C.log("PT|cluster unavailable") end
end
local cargoAt=0
local Cargo=require("b01cargo")
local Scan=require("b01scan")
local s,slot,level,garage,placed,driver,body,seat,remote,desired
local resume,keys,rx,sendAt,last,seq,seen,saveAt,spawnAt,readyAt=nil,{},0,0,0,0,0,0,0,0
local function ok(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function V(x,y,z)return {X=x,Y=y,Z=z}end
local function R(y,p,r)return {Pitch=p or 0,Yaw=y,Roll=r or 0}end
local function pos(a)return V(a.x,a.y,a.z) end
local function distance(a,b)return ((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)^.5 end
local function near(p,a,d)return ok(p) and distance(p:K2_GetActorLocation(),A.point(a,204,-148,53))<d end
local function who(pc)
    local i=require("session").guestInfo(pc)
    return i and (i.sid or i.pid or i.login)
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
                local loc={X=i<3 and 284 or -250,Y=i%2==1 and -115 or 115,Z=-48}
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

local lights=fieldLights(ok,U)
local function save()
    if s and placed then
        if P.flush(s) then W.damage() end
        local success,box=pcall(L.bayContents)
        if success and box then s.cargo=box end
    end
    if slot and s and A.store(slot,s) then
        if not PL.store(s,slot) then C.log("PT|post07 could not save %d",slot) end
    elseif slot and s then
        C.log("PT|bay2 write failed for %d",slot)
        ov.bayHint="[!] Не удалось сохранить вторую машину"
    end
end
local function cargo(a,isHost,moving,t)
    local truck=body and C.resolve(body.lease)
    if not truck then return end
    if t<cargoAt and not moving and not M.hiding then return end
    if moving and t<cargoAt and M.hiding then return end
    M.hiding=moving;cargoAt=t+.2
    local success,result=pcall(L.bayBox,truck,moving,isHost,a.cargo,function(data)
        if s==a and placed and data~=a.cargo then a.cargo=data;save() end
    end)
    if not success or result==false then
        C.log("PT|bay2 cargo %s",tostring(result));cargoAt=t+5
    end
end
local function trace(a,b,ignore)
    local hit={}
    if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),a,b,0,false,ignore or {},0,hit,true,{},{},0) then return hit.ImpactPoint end
end
local function floorAt(p,ignore)
    local q=trace(V(p.X,p.Y,p.Z+55),V(p.X,p.Y,p.Z-300),ignore)
    return q and q.Z
end
local function ground(p,yaw,field)
    local a={x=p.X,y=p.Y,z=p.Z,yaw=yaw}
    local ignore=seat and C.resolve(seat.char) and {C.resolve(seat.char)} or {}
    if field then
        local readings={}
        for i,q in ipairs({{284,-133},{284,133},{-250,-133},{-250,133}}) do
            local c=A.point(a,q[1],q[2],0)
            local hit=trace(V(c.X,c.Y,c.Z+5),V(c.X,c.Y,c.Z-373),ignore)
            readings[i]=hit and hit.Z
        end
        return readings
    end
    local function sample(x,y)return floorAt(A.point(a,x,y,0),ignore) end
    local fl,fr=sample(323,-108),sample(323,108)
    local ml,mr=sample(-190,-108),sample(-190,108)
    local rl,rr=sample(-314,-108),sample(-314,108)
    local function bogie(m,r)return (m and r) and (m+r)*.5 or m or r end
    local bl,br=bogie(ml,rl),bogie(mr,rr)
    if not (fl and fr and bl and br) then return end
    local f,b=(fl+fr)/2,(bl+br)/2
    local cross=(fl+bl-fr-br)/2
    if math.abs(f-b)>270 or math.abs(cross)>115 then return end
    local flex=math.max(-18,math.min(18,(fl-fr-bl+br)*.25))
    return b+(f-b)*252/575+72,math.deg(math.atan(f-b,575)),math.deg(math.atan(cross,216)),flex
end
local function radiation(a)
    local h=FindFirstOf("BP_HazardManager_C")
    if not ok(h) then return 0 end
    local strong,spot,n,weak,safe={},{},{},{},{}
    h["Determine Ambient Radiation at Location"](h,pos(a),strong,spot,n,weak,safe)
    return n.NormalizedRadiation,(tonumber(strong.StormDamage_Strong) or 0)>0
end
local Impact=require("b01impact")
local Outline=require("b01outline")
local Bank=require("b01bank")
local function blocked(a,yaw,travel,target)
    local hit=Impact.sweep(a,target,travel,trace,A.point,body and body.truck)
    return hit~=nil,hit
end
local function build(a)
    -- A camera root keeps the visual truck out of both loot and world-prop replication.
    local actor=U.GetWorld():SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),pos(a),R(a.yaw))
    if not ok(actor) then return end
    local success,result=pcall(function()
        local root=actor:K2_GetRootComponent()
        root:SetMobility(2)
        local cam=actor:GetComponentByClass(StaticFindObject("/Script/Engine.CameraComponent"))
        assert(ok(cam),"camera")
        local shell={lease=C.lease(actor),cam=cam}
        actor:SetActorEnableCollision(false)
        B.attach(shell,actor,root,a)
        B.live(shell,true)
        return shell
    end)
    if not success then actor:K2_DestroyActor();error(result) end
    return result
end
local function restore(blend)
    if not seat then return end
    local old=seat;seat=nil;B.unseat(body)
    local p,pc=C.resolve(old.char),C.resolve(old.pc)
    if old.localView and pc and p then pcall(function() pc:SetViewTargetWithBlend(p,blend and .28 or 0,4,2,blend==true) end) end
    if p then
        pcall(function() require("survivor").sit(p,false) end)
        pcall(function()
            -- Step behind the open door and outside the arc swept by its rear edge.
            local out=A.point(old.pose,142,-214,45)
            local groundZ=floorAt(out,{p})
            if groundZ then out.Z=groundZ+100 else out=old.original end
            p:K2_SetActorLocationAndRotation(out,R(old.pose.yaw),false,{},true)
        end)
        pcall(function()p:SetActorEnableCollision(true) end)
        pcall(function()p.CharacterMovement:SetMovementMode(1,0) end)
    end
end
local H={active=false,last=-10,door={},blocked=0}
local I=require("b01input")
local Lids=require("b01hatch")
local info={
    placed="«Бастион» рядом. Подойди к левой двери",
    wait="Сборка «Бастиона»…",
    busy="«Бастион» занят или движется",
    outside="Выйди из машины и встань на площадке",
    space="Нужно больше места. Попробуй на свободной дороге",
    blocked="Закончи работу с деталями или багажником",
    loading="Дождись загрузки сохранения",
    version="Для вызова «Бастиона» нужен обновлённый мод у хоста",
    jam="Дверь упёрлась в препятствие. Освободи проход",
    waitHost="Вызов «Бастиона»…"
}
local function note(code)
    if not info[code] then return end
    H.message=(code=="jam" and "" or "[F6] ")..info[code];H.untilTime=os.clock()+3.6
    ov.bayHint=H.message
end
local function resetLocal()
    H.motion=nil;H.active=false;H.summoned=nil;H.last=-10;H.door={};H.message=nil;H.notice=nil;H.blocked=0;H.nav=nil
end
local function notice(t,text)
    if H.message and t>=H.untilTime then H.message=nil end
    local nextHint=H.message or text
    if nextHint then
        ov.bayHint=nextHint
    elseif ov.bayHint==H.notice then ov.bayHint=nil end
    H.notice=nextHint
end
local function onFoot(pc,localUser)
    if not ok(pc) or not ok(pc.Pawn) or ok(pc.Pawn:GetAttachParentActor()) then return false end
    if localUser then
        if pc.bShowMouseCursor then return false end
        local cm=FindFirstOf("BP_CarManager_C")
        if ok(cm) and type(cm.PlayerCarState)=="number" and cm.PlayerCarState~=0 then return false end
    end
    return true
end
local function localPC()return U.GetPlayerController()end
local function others()
    local a={localPC()}
    if C.netMode()=="listen" then for _,p in ipairs(N.guests()) do a[#a+1]=p end end
    return a
end
local function summon(pc,self)
    local now=os.clock()
    if now-H.last<1.6 then return end
    H.last=now
    if driver or seat or H.motion or (s and (math.abs(s.v or 0)>1 or P.fieldActive(s))) then return "busy" end
    if not onFoot(pc,self) then return "outside" end
    local name=I.scene()
    if not name or (level and name~=level) then return "loading" end
    if placed and body and body.truck and not body.truck.complete then return "wait" end
    if placed and (W.locked() or (s and s.cargo and not L.bayContents())) then return "blocked" end
    local main=car.theCar(true)
    if not ok(main) then return "loading" end
    if not s then
        local mgr=FindFirstOf("BP_SaveGameManager_C")
        if not ok(mgr) then return "loading" end
        local id=tonumber(mgr:GetCurrentSlot())
        if not id or id<0 or id%1~=0 then return "loading" end
        slot=id;s=A.load(slot)
    end
    if not slot or slot<0 then return "loading" end
    local a=I.search(pc,main,others(),trace)
    if not a then return "space" end
    if placed then save() end
    level=name;garage=level:find("Garage",1,true)~=nil
    if garage then
        if not site then site=Post.locate(trace) end
        hostPost(s,slot)
        s.p07=math.max(0,s.p07 or 0)
        if site then s.b01Park=V(site.x,site.y,site.z+72) end
    end
    if s.b01 then B.cleanup(body,false) end
    D.park(s);local d=D.init(s);d.left=false;d.right=false;d.field=false;d.power=0
    s.x,s.y,s.z,s.yaw=a.x,a.y,a.z,a.yaw
    s.pitch,s.roll,s.v,s.vz,s.turn,s.wheelAngle,s.flex,s.slip,s.roadPitch=0,0,0,0,0,0,0,0,0
    s.map=name;s.away=not garage;s.nextRad=nil
    P.clearField(s)
    P.restoreForRecall(s);W.damage()
    placed=true;resume=nil;keys={};readyAt=0;sendAt=0;cargoAt=0;spawnAt=0
    H.active=true;H.door={};H.summoned=true
    save()
    C.log("PT|B01 summoned in %s",level)
    return "placed"
end
local driveCommand
local function localInput(data)
    local pc=localPC()
    if not ok(pc) then return end
    if data=="cargo" then
        local truck=body and C.resolve(body.lease)
        if not truck or not body.truck or W.locked() or not I.usable(pc) then return end
        local okCall,opened,why=pcall(L.openBay,truck,pc)
        if okCall and opened then
            body.truck.cargoUntil=os.clock()+.33
            pcall(Cargo.sound,pc.Pawn:K2_GetActorLocation(),U)
            H.nav=nil
        else
            if not okCall then C.log("PT|B01 cargo UI %s",tostring(opened));why="Не удалось открыть грузовой отсек" end
            if why then H.message=why;H.untilTime=os.clock()+1.75 end
        end
        return
    end
    if C.netMode()=="client" then N.toHost("g.bay.cmd",data)
    else driveCommand(pc,data,true) end
end
local function pilotHint(t,a)
    local action=math.abs(a.v or 0)<70 and "Выйти" or "Остановись для выхода"
    if (a.map or ""):find("Garage",1,true) and math.abs(a.v or 0)<10 then action=action.."   [B] Сервис" end
    notice(t,B.hint(body,a,action))
end
local function approach(pc,a,t,busy)
    if not ok(pc) or not ok(pc.Pawn) then return end
    local lid=W.hatch and W.hatch(t)
    if lid=="cargo" and math.abs(a.v or 0)>1 then lid=nil end
    local postHint=Post.hint(pc,t,busy or W.locked(),localInput,a)
    local hint
    if postHint then H.door.pending=nil;H.door.down=true;H.nav=nil
    else hint=I.approach(H.door,pc,a,t,busy,localInput,lid) end
    if H.summoned and body and body.truck then
        if body.truck.complete then H.summoned=nil;H.message=nil;H.nav=t+25
        else H.message="[F6] "..info.wait;H.untilTime=t+.45 end
    end
    if H.nav and not busy and not hint and t<H.nav and not pc.bShowMouseCursor then
        local p=pc.Pawn:K2_GetActorLocation()
        local q=A.point(a,204,-148,53)
        local degrees=(math.deg(math.atan(q.Y-p.Y,q.X-p.X))-pc:GetControlRotation().Yaw+180)%360-180
        local dir=math.abs(degrees)<24 and "впереди" or math.abs(degrees)>153 and "сзади" or
            ((math.abs(degrees)>105 and "сзади " or "")..(degrees>0 and "справа" or "слева"))
        hint=string.format("«Бастион»  •  дверь %s  •  %.1f м",dir,distance(q,p)/100):gsub("%.",",")
    elseif busy or hint then H.nav=nil end
    if postHint then hint=postHint end
    if not W.locked() and (postHint or not W.hasHint() or H.message) then notice(t,hint) end
end

local function draw(state,pc,localView)
    local actor=body and C.resolve(body.lease)
    if not actor then
        restore()
        if os.clock()<spawnAt then return end
        spawnAt=os.clock()+4
        body=build(state);actor=body and C.resolve(body.lease)
        if not actor then return end
    end
    actor:K2_SetActorLocationAndRotation(pos(state),R(state.yaw,state.pitch,state.roll),false,{},true)
    B.live(body,true)
    local fx=state.limFx or (state.lim and state.lim.on and state.lim.fx) or 0
    if fx>0 or body.prevFx then
        lights(actor,actor:K2_GetRootComponent(),fx)
        body.prevFx=fx>0
    end
    local p=pc and pc.Pawn
    if seat and (not ok(p) or C.resolve(seat.char)~=p and C.identity(p)~=seat.char.key) then restore((state.b01 or {}).left==true) end
    if ok(p) and not seat then
        seat={char=C.lease(p),pc=C.lease(pc),original=p:K2_GetActorLocation(),pose=state,localView=localView}
        p.CharacterMovement:DisableMovement();p:SetActorEnableCollision(false)
        pcall(function()require("survivor").sit(p,true)end)
        if localView then pc:SetViewTargetWithBlend(actor,.30,4,2,true) end
    end
    if seat then
        seat.pose=state
        p:K2_SetActorLocationAndRotation(A.point(state,D.driver.x,D.driver.y,D.driver.z),R(state.yaw),false,{},true)
        if localView and not B.camera(body,pc,localInput,os.clock(),state,C.netMode()=="client" and not N.hostSupports("b01-start")) then
            local origin=A.point(state,0,0,358)
            local behind=A.point(state,-1230,0,530)
            local hit=trace(origin,behind,{p,actor})
            local d=hit and math.max(0,math.min(1,(distance(origin,hit)-36)/1242)) or 1
            body.inCab=d<.51
            if body.inCab then
                body.cam:K2_SetRelativeLocationAndRotation(V(D.eye.x,D.eye.y,D.eye.z),R(D.eye.yaw,D.eye.pitch),false,{},true)
            else
                body.cam:K2_SetRelativeLocationAndRotation(V(-1230*d,0,358+172*d),R(0,-16),false,{},true)
            end
        end
    end
    local mine=seat and seat.localView and localView
    ov.b01HUD={time=os.clock(),x=state.x,y=state.y,z=state.z,driver=mine or false,
        ignition=mine and body.truck and body.truck.startUI or nil}
    if mine and ov.refreshIgnition then pcall(ov.refreshIgnition) end
end
local function cockpit(state,a,on,t)
    if not body or not body.truck or not C.resolve(body.lease) then return false end
    local ok,result=pcall(B.draw,body,state,a,t,a.mine==true)
    if ok then Outline.tick(body.truck,ov,t) end
    if ok and not on then Scan.tick(body.truck,ov,t) else Scan.hide(body.truck) end
    if not ok then
        if not body.bailed then C.log("PT|B01 build error %s",tostring(result));body.bailed=true end
        return false
    end
    return result
end
local function clear(travel)
    Post.clear(travel);site=nil;postAt=nil;autoAt=nil
    H.active=false
    resetLocal()
    B.cleanup(body,false);D.stop(s)
    if cluster then cluster.detach() end
    W.reset();cargoAt=0
    if body then pcall(L.closeBay) end
    ov.b01HUD=nil;ov.bayHint=nil;ov.bayDash=nil
    restore()
    local actor=body and C.resolve(body.lease)
    if actor then actor:K2_DestroyActor() end
    body,placed,driver,remote,desired,level,garage=nil,nil,nil,nil,nil,nil,nil
    keys={};seq,seen,spawnAt,readyAt,rx,last,sendAt=0,0,0,0,0,0,0
end
local function selectSlot(n,fresh)
    if not n or n<0 then return end
    clear();slot=n;resume=nil;s=fresh and A.fresh() or A.load(n)
    ownedNew=fresh
end
local base="/Script/PenDriverPro.BaseSaveGameManager:"
for _,fn in ipairs({"LoadGame","UserLoadGame","UserNewGame"}) do
    local fresh=fn=="UserNewGame"
    pcall(RegisterHook,base..fn,function(_,n)
        if C.netMode()~="client" then selectSlot(tonumber(n:get()),fresh) end
    end)
end
local pending
pcall(RegisterHook,base.."SaveGame",function(_,n)pending=tonumber(n:get())end,function(_,result)
    local id=pending;pending=nil
    if s and id and id>=0 and result:get() and C.netMode()~="client" then
        slot=id
        if placed or s.map~="-" then save() end
    end
end)
RegisterLoadMapPreHook(function()
    if cluster then cluster.travel() end
    pcall(function() Mod:SetSharedVariable("ZE_CoolGuest",0);Mod:SetSharedVariable("ZE_RemoteFit","") end)
    if s and placed then
        if garage then s.away=driver~=nil or resume~=nil end
        if driver then resume=driver.name end
        placed=nil
        save()
    end
    -- Old world objects are already going away; never call into them here.
    B.cleanup(nil,true);seat,body=nil,nil;clear(true)
end)
local function setDriver(pc,self,viaDoor)
    D.leave(s)
    H.door={}
    if not viaDoor then H.motion=nil;s.b01.left=false end
    driver=pc and {pc=C.lease(pc),pawn=C.lease(pc.Pawn),mine=self or false,name=self and "__local" or who(pc)} or nil
    if self then H.active=true end
    resume=nil;keys={};rx=os.clock();sendAt=0
    if P.flush(s) then W.damage() end
    s.v=0;s.turn=0;s.away=not garage or pc~=nil
    s.slip=0
    save()
end
local function enabled(pc)
    return N.peerSupports(pc,"bay4") and N.peerSupports(pc,"b01-v1") and N.peerSupports(pc,"gauges2") and N.lifecycle(pc)=="active" and ok(pc.Pawn)
end
-- Only the host reserves a seat. Wait for the actual hinge, even across a pause
-- or a slow frame. A manual hold never starts this sequence.
local function finishDoor(cancel)
    local m=H.motion
    if not m then return end
    -- The boarding animation closes only a door it opened itself.
    if s and s.b01 then s.b01.left=(cancel or m.enter and m.door) and m.wasOpen or false end
    H.motion=nil;H.door={};sendAt=0
end
local function startDoor(pc,self,enter)
    local d=D.init(s)
    local door=not s.gear or s.gear[12]~="-"
    H.motion={pc=C.lease(pc),pawn=C.lease(pc.Pawn),mine=self,enter=enter,
        wasOpen=d.left==true,door=door,elapsed=0}
    H.door={};d.left=door;sendAt=0
    if not enter then s.v=0;s.turn=0;keys={} end
end
local function advanceDoor(dt,peers)
    local m=H.motion
    if not m then return end
    m.elapsed=m.elapsed+dt
    if m.seatedChanged then
        if m.elapsed>=.38 then finishDoor(false) end
        return
    end
    local pc=C.resolve(m.pc)
    if not pc or not ok(pc.Pawn) or not C.resolve(m.pawn) or C.identity(pc.Pawn)~=m.pawn.key then
        finishDoor(true);return
    end
    if not m.mine then
        local connected=false
        for _,peer in ipairs(peers) do if C.identity(peer)==m.pc.key then connected=true;break end end
        if not connected then finishDoor(true);return end
    end
    if m.enter then
        if driver or W.locked() or not onFoot(pc,m.mine) or not near(pc.Pawn,s,245)
            or math.abs(s.v or 0)>1 or P.fieldActive(s) then finishDoor(true);return end
    elseif not driver or driver.pc.key~=m.pc.key then finishDoor(true);return end
    local ctx=body and body.truck
    if not ctx or not ctx.complete or not C.resolve(body.lease) then finishDoor(true);return end
    if m.door and (ctx.angles.Door_L or 0)<1 then
        if s.b01.jam and s.b01.jam.left or m.elapsed>1.5 then
            if m.mine then note("jam")
            elseif N.worldToken() then N.toGuest(pc,"g.b01.notice",N.worldToken().."|jam") end
            finishDoor(true)
        end
        return
    end
    if m.elapsed<.10 then return end
    m.seatedChanged=true;m.elapsed=0
    if m.enter then setDriver(pc,m.mine,true) else setDriver(nil,false,true) end
end
driveCommand=function(pc,data,self)
    if type(data)~="string" or #data>24 or not ok(pc) or not ok(pc.Pawn) then return end
    if not self and (C.netMode()~="listen" or not enabled(pc)) then return end
    if data=="summon" then
        local code=summon(pc,self)
        if self then note(code)
        elseif code and N.worldToken() then N.toGuest(pc,"g.b01.notice",N.worldToken().."|"..code) end
        return
    end
    if not placed or not s then return end
    if data=="shutter" then
        if not self and not driver and body and body.truck and N.peerSupports(pc,"b01-swing")
            and math.abs(s.v or 0)<=1 and distance(pc.Pawn:K2_GetActorLocation(),A.point(s,-424,0,124))<290 then
            body.truck.peerCargo=os.clock()+.85
        end
        return
    end
    if data:sub(1,5)=="post:" then
        if garage and site and not driver and not H.motion and not W.locked() and onFoot(pc,self)
            and Shop.command(site,s,slot,pc,data:sub(6),self,os.clock()) then
            postAt=0;sendAt=0;save()
            C.log("PT|post07 %s slot %d",data,slot)
        end
        return
    end
    local motion=H.motion
    if motion and (not motion.seatedChanged or data=="enter" or data=="exit" or data=="doorL" or data=="doorR") then return end
    local p=pc.Pawn
    if data:sub(1,4)=="lid:" then
        if driver or motion or W.locked() or not onFoot(pc,self) or (not self and not N.peerSupports(pc,"b01-lids")) then return end
        if Lids.command(s,data,p:K2_GetActorLocation(),os.clock()) then sendAt=0 end
        return
    end
    if data=="enter" or data=="doorL" or data=="doorR" then
        if driver or W.locked() or not onFoot(pc,self) or math.abs(s.v or 0)>1 then return end
        local right=data=="doorR"
        if distance(p:K2_GetActorLocation(),A.point(s,204,right and 148 or -148,53))>=245 then return end
        if data=="enter" then
            if body and body.truck and body.truck.complete then startDoor(pc,self,true)
            elseif self then note("wait") end
        else
            if s.gear and s.gear[right and 13 or 12]=="-" then return end
            local d=D.init(s);local key=right and "right" or "left"
            if os.clock()<(d.nextDoor or 0) then return end
            d.nextDoor=os.clock()+.33;d[key]=not d[key]
        end
        sendAt=0
    elseif driver and C.identity(pc)==driver.pc.key and (driver.mine==self) then
        if data:sub(1,4)=="key:" then
            if not self and not N.peerSupports(pc,"b01-start") then return end
            if data=="key:off" then
                if s.b01.key and B.command(s,"key",os.clock()) then sendAt=0 end
            elseif D.starter(s,data,os.clock()) then sendAt=0 end
            return
        end
        if data:sub(1,5)=="dash:" then
            if data=="dash:key" and (self or N.peerSupports(pc,"b01-start")) then return end
            B.command(s,data:sub(6),os.clock());return
        end
        if data:sub(1,4)=="mod:" then
            if data~="mod:End" or (D.init(s).drive and s.b01.key) or P.fieldActive(s) then P.command(s,data:sub(5)) end
            return
        end
        if data=="exit" then
            if P.fieldActive(s) then s.lim.landing=true elseif math.abs(s.v or 0)<70 then startDoor(pc,self,false) end
        elseif data=="service" and not P.fieldActive(s) and garage and math.abs(s.v or 0)<10 then
            local bay={};A.park(bay)
            if (not site or s.p07==3) and distance(pos(s),s.b01Park or pos(bay))<430 then
                s.fuel=100
                if s.fixed then s.fixed=nil;W.damage() end
                Bank.full(s);sendAt=0
                save()
            end
        else
            local gas,turn,brake=data:match("^([012])([012])([01])$")
            if gas then keys={gas=tonumber(gas)-1,turn=tonumber(turn)-1,brake=brake=="1"};rx=os.clock() end
        end
    end
end
N.on("g.bay.cmd",function(pc,data)driveCommand(pc,data,false)end)
N.on("g.b01.notice",function(_,msg)
    if C.netMode()~="client" or type(msg)~="string" or #msg>180 then return end
    local epoch,k=msg:match("^([^|]+)|(%a+)$")
    if epoch and epoch==N.worldToken() and info[k] then
        if k=="placed" then H.summoned=true end
        note(k)
    end
end)
local function snapshot(pc)
    local primary=0
    local mainFx=0
    pcall(function()mainFx=tonumber(Mod:GetSharedVariable("ZE_LimFx")) or 0 end)
    local bayFx=s.lim and s.lim.on and s.lim.fx or 0
    local extraFx=(mainFx>0 or bayFx>0) and (","..P.fieldState(s)..","..bayFx..","..mainFx) or ""
    if cluster and cluster.readings and N.peerSupports(pc,"gauges2") then
        local hpNow,flowMilli,cell=cluster.readings(s)
        if extraFx=="" then extraFx=",0,0,0,0,0,0,0,0" end
        extraFx=extraFx..string.format(",%d,%d,%d",hpNow,flowMilli,cell)
    end
    if N.peerSupports(pc,"b01-bank") then extraFx=extraFx..Bank.wire(s) end
    if N.peerSupports(pc,"b01-swing") then extraFx=extraFx..require("b01swing").wire(D.init(s)) end
    local fit={}
    pcall(function()
        for id in (Mod:GetSharedVariable("ZE_Fit") or ""):gmatch(" (%d+):") do fit[#fit+1]=tonumber(id) end
    end)
    for j=1,12 do fit[j]=fit[j] or 0 end
    fit[13]=s.source or 0;fit[14]=s.lift or 0;fit[15]=math.floor(s.brakeT or 22);fit[16]=s.jammed and 1 or 0;fit[17]=s.tripped and 1 or 0
    pcall(function() primary=tonumber(Mod:GetSharedVariable("ZE_CoolHost")) or 0 end)
    return table.concat({N.worldToken(),seq,driver and driver.pc.key==C.identity(pc) and 1 or ((driver or H.motion) and 2 or 0),A.encode(s),string.format("%.1f",s.v or 0),string.format("%.1f",s.pitch or 0),s.turn or 0,
        string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%d,%d,%.2f,%.1f,%.1f,%.1f,%.1f,%d",s.roll or 0,s.flex or 0,s.battery or 100,s.boost or 0,s.wheelAngle or 0,s.trans or 1,s.rpm or 0,s.spin or 0,s.rad or 0,s.temp or 22,s.air or 22,s.fluid or 100,primary)..","..table.concat(fit,",")..extraFx..D.encode(s,N.peerSupports(pc,"b01-keys"),N.peerSupports(pc,"b01-lids"),N.peerSupports(pc,"b01-start"))},"|")
end
local function incoming(_,msg)
    if C.netMode()~="client" or not N.hostSupports("bay4") or not N.hostSupports("b01-v1") or type(msg)~="string" or #msg>1500 then return end
    local epoch,n,mine,line,v,p,t,extra=msg:match("^([^|]+)|(%d+)|([012])|([^|]+)|([%d%.%-]+)|([%d%.%-]+)|([%d%-]+)|([%d%.%-,]+)$")
    if not epoch or epoch~=N.worldToken() or tonumber(n)<=seen then return end
    local a=A.decode(line)
    if not a or not tonumber(v) or not tonumber(p) or not tonumber(t) then return end
    a.v,a.pitch,a.turn,a.mine=tonumber(v),tonumber(p),tonumber(t),mine=="1"
    local i=0
    local fields={"roll","flex","battery","boost","wheelAngle","trans","rpm","spin","rad","temp","air","fluid","primary","fit1","fit2","fit3","fit4","fit5","fit6","fit7","fit8","fit9","fit10","fit11","fit12","source","lift","brakeT","jam","trip","limOn","limHeight","limNet","limHot","limLost","limFast","limFx","mainFx","hpNow","flowMilli","cell"}
    local bank=N.hostSupports("b01-bank")
    if bank then
        for j=1,4 do fields[#fields+1]="bank"..j end
    end
    local hinged=N.hostSupports("b01-swing")
    if hinged then for j=1,8 do fields[#fields+1]="swing"..j end end
    for _,field in ipairs({"b01bits","b01mode","b01power"}) do fields[#fields+1]=field end
    for token in extra:gmatch("[^,]+") do
        i=i+1
        local x=tonumber(token)
        if not fields[i] or not x or math.abs(x)>(fields[i]=="b01bits" and 2147483647 or 10000) then return end
        a[fields[i]]=x
    end
    if a.b01bits and a.b01bits>262143 and not N.hostSupports("b01-start") then return end
    if a.b01bits and a.b01bits%262144>16383 and not N.hostSupports("b01-lids") then return end
    if i==#fields and D.decode(a) and a.battery>=0 and a.battery<=100 and a.rpm>=0 and a.rpm<=9000 and a.trans>=1 and a.trans<=6 then
        if not N.hostSupports("gauges2") or a.hpNow%1~=0 or a.flowMilli%1~=0 or
            a.hpNow< -1 or a.hpNow>9999 or a.flowMilli< -1 or a.flowMilli>9999 or
            (a.cell~=0 and a.cell~=1) then return end
        a.shaftHp=a.hpNow>=0 and a.hpNow or nil
        a.motorFlow=a.flowMilli>=0 and a.flowMilli/1000 or nil
        a.batteryDrive=a.cell==1
        if bank then
            a.cells={}
            for j=1,4 do
                local val=a["bank"..j]
                if val<0 or val>5000 or val%1~=0 then return end
                a.cells[j]=val*.01
            end
        end
    else return end
    if hinged and not require("b01swing").receive(a) then return end
    local fit={"M1"}
    for j=1,12 do fit[#fit+1]=tostring(a["fit"..j] or 0)..":100" end
    pcall(function() Mod:SetSharedVariable("ZE_RemoteFit",table.concat(fit," ")) end)
    pcall(function() Mod:SetSharedVariable("ZE_CoolGuest",a.primary or 0) end)
    pcall(function()Mod:SetSharedVariable("ZE_LimGuest",a.mainFx or 0)end)
    a.occupied=mine~="0"
    desired=a;seen=tonumber(n);rx=os.clock()
end
N.on("g.bay.state",incoming)
-- The roof is 4.14 m high. Try clear positions out from the old bay if a lintel blocks it.
local function clearBay(a)
    for _,x in ipairs({-411,-250,0,210,407}) do
        for _,y in ipairs({-122,0,122}) do
            if trace(A.point(a,x,y,5),A.point(a,x,y,x>285 and 140 or x>122 and 230 or 345)) then return false end
        end
    end
    return true
end
local function initHost(main)
    if not s then
        local mgr=FindFirstOf("BP_SaveGameManager_C")
        if not ok(mgr) then return end
        local id=tonumber(mgr:GetCurrentSlot())
        if not id or id<0 then return end
        slot=id;s=A.load(slot)
    end
    if not level then
        level=U.GetGameplayStatics():GetCurrentLevelName(U.GetWorld(),true):ToString()
        if level=="" or level=="None" or level:find("Transition",1,true) then level=nil;return end
        garage=level=="RB_Garage" or level:find("Garage",1,true)~=nil
        if garage then resume=nil end
    end
    if placed then return true end
    if not garage and not s.away then return end
    if not garage and not s.p07 then hostPost(s,slot) end
    if garage then
        site=site or Post.locate(trace)
        if not site then
            -- Do not put an oversized vehicle under either low lintel.
            if not H.noPost then C.log("PT|post07 no free apron, leaving F6 available");H.noPost=true end
            return
        end
        hostPost(s,slot)
        local before=s.p07
        if PL.find(s,slot) then W.damage() end
        PL.park(site,s)
        s.b01Park=pos(s)
        s.pitch=0
        s.p07First=before==nil
    else
        local p=main:K2_GetActorLocation()
        if s.map~=level or distance(pos(s),p)>4000 then
            local a={x=p.X,y=p.Y,z=p.Z,yaw=main:K2_GetActorRotation().Yaw}
            local found=false
            for _,offset in ipairs({{-934,0},{0,515},{0,-515},{934,0},{-1050,435},{-1050,-435}}) do
                local q=A.point(a,offset[1],offset[2],0)
                local z,pitch=ground(q,a.yaw)
                if z and math.abs(z-p.Z)<120 and clearBay({x=q.X,y=q.Y,z=z,yaw=a.yaw}) then s.x,s.y,s.z,s.yaw,s.pitch=q.X,q.Y,z,a.yaw,pitch;found=true;break end
            end
            if not found then return end
        end
    end
    if not garage and s.gear and (s.gear[30] or ""):find("Engine_SLim4",1,true) then
        local z=ground(pos(s),s.yaw)
        if z and s.z-z>25 and s.z-z<220 then s.z=z end
    end
    P.clearField(s);s.roadPitch=0;s.nextRad=nil;s.roll=0;s.vz=0;s.slip=0;s.map=level;s.v=0;s.turn=0;placed=true;save()
    if garage then
        H.nav=os.clock()+60
        if s.p07First then C.log("PT|post07 initial encounter saved, slot %d",slot);s.p07First=nil end
    end
    return true
end
local function host(t,dt)
    if t<readyAt then return end
    local peers={}
    if C.netMode()=="listen" then for _,pc in ipairs(N.guests()) do if enabled(pc) then peers[#peers+1]=pc end end end
    if cluster then pcall(cluster.send,N,t,peers) end
    if #peers==0 and not H.active then
        finishDoor(true)
        if s and s.b01 then B.cleanup(body,false);D.stop(s) end
        ov.b01HUD=nil;B.live(body,false)
        if driver then
            if P.fieldActive(s) then
                local z=ground(pos(s),s.yaw)
                if z then s.z=z elseif s.lim.safe then s.x,s.y,s.z=s.lim.safe.x,s.lim.safe.y,s.lim.safe.z end
                P.clearField(s);s.vz=0;s.pitch=0;s.roll=0
            end
            resume=driver.name;driver=nil;s.v=0;keys={};save();restore()
        end
        readyAt=t+.5;return
    end
    if not placed then
        local main=car.theCar(true)
        if not ok(main) or not initHost(main) then readyAt=t+.75;return end
    end
    if garage and site then
        if s.p07==-1 then
            local function found(pc)
                if not ok(pc) or not ok(pc.Pawn) then return false end
                local p=pc.Pawn:K2_GetActorLocation()
                return PL.near(s,p)
            end
            local here=found(localPC())
            if not here then for _,pc in ipairs(peers) do if found(pc) then here=true;break end end end
            if here then
                s.p07=0;save();postAt=0
                H.message="Найден Б-01   •   Для ремонта поста подойди к зарядным шкафам"
                H.untilTime=t+4
                C.log("PT|post07 truck found once, slot %d",slot)
            end
        end
        local changed,active=Shop.tick(site,s,dt,driver~=nil or H.motion~=nil)
        if changed or (active and t>=(site.flushAt or 0)) then
            postAt=0;sendAt=0;save();site.flushAt=t+1
        end
        Post.pump(site,s.p07,s)
        if #peers>0 and t>=(postAt or 0) and N.worldToken() then
            postAt=t+(active and .32 or 1.25)
            site.rev=(site.rev or 0)+1
            local msg=PL.packet(site,s.p07,N.worldToken(),site.rev)
            for _,pc in ipairs(peers) do N.toGuest(pc,"g.post07",msg) end
        end
    end
    local pilot=driver and C.resolve(driver.pc)
    if driver and (not pilot or not ok(pilot.Pawn) or (not driver.mine and not enabled(pilot)) or not C.resolve(driver.pawn) or C.identity(pilot.Pawn)~=driver.pawn.key
        or ok(pilot.Pawn:GetAttachParentActor()) or (not driver.mine and t-rx>6)) then
        setDriver(nil);pilot=nil
    end
    advanceDoor(dt,peers)
    pilot=driver and C.resolve(driver.pc)
    if resume and not driver and not H.motion then
        for _,pc in ipairs(peers) do
            if who(pc)==resume then
                if ok(pc.Pawn:GetAttachParentActor()) then
                    resume=nil
                    if garage then s.away=false;save() end
                else setDriver(pc);pilot=pc end
                break
            end
        end
    end
    local mine=driver and driver.mine or false
    local crossing=H.motion and not H.motion.seatedChanged
    if mine and not crossing then
        rx=t;keys=I.controls(pilot)
        P.poll(s,pilot,function(key)localInput("mod:"..key)end)
    end
    local charge=s.battery or 100
    P.radiation(s,dt,t,radiation)
    local lastField=D.init(s).power
    B.tick(s,t,dt,garage)
    if Shop.quirks(s,t,garage,radiation) then sendAt=0;save() end
    local levelNow=s.b01.power
    local raisingOrLowering=levelNow>0 and levelNow<1
    -- Finish the sweep on peers even when the driver has stepped outside.
    if lastField~=levelNow and not raisingOrLowering then sendAt=0 end
    if s.podsDirty and (not s.cure or t>=(s.nextPodSave or 0)) then
        s.nextPodSave=t+.35;s.podsDirty=nil
        save()
    end
    local idling=not driver and not P.fieldActive(s) and s.b01.key
    if not driver and not P.fieldActive(s) then
        if idling then
            P.idle(s,dt)
            if s.damaged then W.damage();s.damaged=nil;save() end
            if t>=saveAt then if P.flush(s) then W.damage() end;save();saveAt=t+5 end
        else
            s.rawBoost,s.boost,s.rpm,s.shaftHp,s.motorFlow=0,0,0,0,0
            P.cool(s,false,0,0,0,dt)
        end
    end
    if not driver and ((s.battery~=charge and (s.battery==100 or t>=saveAt)) or (s.temp>22.1 and t>=saveAt)) then save();saveAt=t+5 end
    if driver or P.fieldActive(s) then
        local k=driver and not crossing and t-rx<.45 and keys or {brake=true,park=true}
        s.turn=k.turn or 0
        A.step(s,D.input(s,k),dt,ground,blocked)
        if s.doorSound then
            require("b01swing").roadSound(body and body.truck,s.doorSound)
            s.doorSound=nil
        end
        if s.damaged then W.damage();s.damaged=nil;save() end
        if t>=saveAt then if P.flush(s) then W.damage() end;save();saveAt=t+5 end
    end
    s.b01.running=s.b01.key and (s.rpm or 0)>0 or false
    local busy=driver~=nil or H.motion~=nil
    W.run(s,true,save,busy,t,body and body.truck)
    cargo(s,true,busy,t)
    for _,pc in ipairs(peers) do W.sync(pc) end
    s.mine=mine
    draw(s,pilot,mine)
    pcall(cockpit,s,s,pilot~=nil,t)
    if mine then pilotHint(t,s)
    else approach(localPC(),s,t,busy) end
    if s.fuelChanged or s.bankChanged then sendAt=0;s.fuelChanged=nil;s.bankChanged=nil end
    local moving=body and body.truck and body.truck.swing
    if moving and moving.changed then
        moving.changed=nil
        sendAt=math.min(sendAt,moving.nextSend or 0)
    end
    if t>=sendAt then
        if moving then moving.nextSend=t+.065 end
        seq=seq+1;sendAt=t+((pilot or H.motion or raisingOrLowering) and .065 or .7)
        for _,pc in ipairs(peers) do N.toGuest(pc,"g.bay.state",snapshot(pc)) end
    end
end
local function down(pc,k)return pc:IsInputKeyDown({KeyName=FName(k)}) end
local function client(t,dt)
    if not desired or t-rx>3 or N.lifecycle()~="active" then
        pcall(function()Mod:SetSharedVariable("ZE_LimGuest",0)end)
        if seat then restore() end
        if body and body.truck then B.unseat(body);B.live(body,false) end
        ov.b01HUD=nil;ov.bayHint=nil;ov.bayDash=nil
        return
    end
    local pc=U.GetPlayerController()
    if not ok(pc) or not ok(pc.Pawn) then ov.b01HUD=nil;restore();B.live(body,false);return end
    local a=desired
    if not remote or distance(pos(remote),pos(a))>1100 then remote={} end
    local k=1-math.exp(-dt/.065)
    for _,field in ipairs({"x","y","z","pitch","km","roll","flex","wheelAngle"})do
        remote[field]=remote[field] and remote[field]+(a[field]-remote[field])*k or a[field]
    end
    remote.yaw=remote.yaw and remote.yaw+((a.yaw-remote.yaw+180)%360-180)*k or a.yaw
    remote.v,remote.turn,remote.fluid=a.v,a.turn,a.fluid or 100
    remote.spin=remote.spin and (remote.spin+((a.spin-remote.spin+180)%360-180)*k)%360 or a.spin
    remote.fuel,remote.battery,remote.cells=a.fuel,a.battery,a.cells
    remote.b01=a.b01
    W.run(remote,false,nil,a.occupied,t,body and body.truck)
    if a.map and a.map:find("Garage",1,true) then Post.client(remote) end
    cargo(remote,false,a.occupied,t)
    remote.limFx=a.limFx or 0
    draw(remote,a.mine and pc or nil,true)
    if a.mine or a.occupied then
        if remote.gear then P.applyGear(remote) end
        remote.jammed=a.jam==1;remote.tripped=a.trip==1;remote.source=a.source or 0;remote.gearSet=a.trans;remote.lift=a.lift or 0;remote.brakeT=a.brakeT or 22
        P.remoteField(remote,a)
    end
    local panelOk,inCab=pcall(cockpit,remote,a,a.occupied,t)
    if body and body.truck and body.truck.cargoUntil and t>=(body.truck.notifyCargo or 0)
        and N.hostSupports("b01-swing") then
        body.truck.notifyCargo=t+.35;N.toHost("g.bay.cmd","shutter")
    end
    if a.mine then
        P.poll(remote,pc,function(key)N.toHost("g.bay.cmd","mod:"..key)end)
        local action=(a.limOn or 0)>0 and "Посадка" or math.abs(a.v)<70 and "Выйти" or "Для выхода остановись"
        if a.map:find("Garage",1,true) and math.abs(a.v)<10 then action=action.."   [B] Обслужить в боксе" end
        ov.bayHint=string.format("[E] %s   •   %d км/ч   •   Бак %d%%   •   %.1f км",action,math.floor(math.abs(a.v)*.036),math.ceil(a.fuel),a.km)
        ov.bayHint=ov.bayHint..string.format("  •  АКБ %d%%  •  %s  %d об/мин",math.ceil(a.battery),a.v<0 and "R" or "D"..a.trans,a.rpm)
        if a.boost>.01 then ov.bayHint=ov.bayHint..string.format("  •  Наддув %.0f%%",a.boost*100) end
        ov.bayDash={time=os.clock(),key=ov.bayHint,action=math.abs(a.v)<70 and ("[E] "..action) or "Для выхода остановитесь",
            v=a.v,trans=a.trans,rpm=a.rpm,km=a.km,boost=a.boost,fuel=a.fuel,battery=a.battery,temp=a.temp,air=a.air,fluid=a.fluid,modules=remote.m1 and P.status(remote) or ""}
        if panelOk and inCab then
            ov.bayHint=B.hint(body,a,action);ov.bayDash=nil
        end
        if t>=sendAt then
            sendAt=t+.06
            N.toHost("g.bay.cmd",I.packed(pc))
        end
    else
        ov.bayDash=nil
        approach(pc,remote,t,a.occupied)
    end
end
C.onKey("F6",function()
    local pc=localPC()
    if not ok(pc) or pc.bShowMouseCursor or not I.scene() then return end
    local mode=C.netMode()
    if mode=="client" then
        if not N.hostSupports("b01-keys") or N.lifecycle()~="active" then note("version");return end
        if desired and desired.occupied then note("busy");return end
        if os.clock()<H.blocked then return end
        H.blocked=os.clock()+1.6;note("waitHost")
    elseif mode~="standalone" and mode~="listen" then return end
    localInput("summon")
end)
C.onKey("B",function()
    local pc=localPC()
    if not ok(pc) or pc.bShowMouseCursor then return end
    if C.netMode()=="client" and desired and desired.mine or driver and driver.mine then localInput("service") end
end)
local retry=0
function M.strayCar()
    if placed and not garage and s and s.away and s.gear then
        return s, driver and C.resolve(driver.pc), W.locked() and true or false
    end
end
function M.straySave(partsChanged,force)
    if not placed or not s then return end
    if partsChanged then W.damage() end
    if force or os.clock()>=(M.strayNext or 0) then save();M.strayNext=os.clock()+2 end
end
function M.strayPilot()return driver and driver.mine or desired and desired.mine end
local function tick()
    local t=os.clock()
    if t<retry then return end
    local dt=math.min(.1,math.max(0,t-last));last=t
    local mode=C.netMode()
    if H.message and t>=H.untilTime then
        if ov.bayHint==H.message then ov.bayHint=nil end
        H.message=nil
    end
    if (mode=="standalone" or mode=="listen") and not H.active and t>=(autoAt or 0) then
        autoAt=t+1.8
        local name=I.scene()
        if name and name:find("Garage",1,true) then
            local pc=localPC()
            if ok(pc) and ok(pc.Pawn) and ok(car.theCar(true)) then H.active=true end
        end
    end
    if mode=="listen" or (mode=="standalone" and H.active) then
        if placed and U.GetGameplayStatics():IsGamePaused(U.GetWorld()) then
            if driver and driver.mine then B.cancelStart(body,localInput) end
            ov.b01HUD=nil;return
        end
        host(t,dt)
    elseif mode=="client" then client(t,dt)
    elseif body or seat or desired then
        if placed and s then save() end
        clear();ov.b01HUD=nil;ov.bayHint=nil;ov.bayDash=nil
    end
end
LoopInGameThreadWithDelay(16,function()
    local success,err=pcall(tick)
    if not success then
        finishDoor(false)
        retry=os.clock()+2;restore();ov.b01HUD=nil;ov.bayHint=nil;ov.bayDash=nil
        if driver then driver=nil;keys={};s.v=0;D.leave(s) end
        C.log("PT|bay2 %s",tostring(err))
    end
end)
do
    local flag=io.open("ue4ss/Mods/PacificTogether/Scripts/B01_TEST.flag","r")
    if flag then flag:close();require("b01check");Post.check() end
end
return M
