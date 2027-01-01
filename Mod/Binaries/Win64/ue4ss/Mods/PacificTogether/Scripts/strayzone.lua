-- PacificTogether / expedition encounters. Local visuals never become replicated
-- actors, inventory items, real portal triggers, players, or solid road geometry.
local U,C,N=require("UEHelpers"),require("common"),require("net")
local O,B=require("overlay"),require("bay2")
local Q,D,V,F=require("straycore"),require("straydrive"),require("strayview"),require("strayfeed")
local Book=require("straybook")
local Photo=require("strayphoto")
local Scan=require("strayscan")
local Route=require("strayroute")
local outgoing
local M={}
local ok=D.ok
local sim,slot,map,mode,epoch,loading
local frame
local seq,rx,views,guestSeen,phase,last,readyAt,sendAt=0,0,{},0,0,0,0,0
local dirty,savePending,retry,errAt=false,nil,0,-30
local function report(msg)
    if os.clock()-errAt>5 then C.log("PT|veil %s",tostring(msg));errAt=os.clock()end
end
local function path(id)
    return string.format("../../Saved/SaveGames/odsave%d.pt-field.dat",id)
end
local function fileRead(id)
    local file=io.open(path(id),"r") or io.open(path(id)..".bak","r")
    if not file then return 0,0 end
    local d=file:read(64) or "";file:close()
    local bits,num=d:match("^FIELD1 (%d+) (%d+)%s*$")
    return math.min(1023,tonumber(bits) or 0),math.min(999,tonumber(num) or 0)
end
local function fileWrite(s,id)
    local name=path(id)
    local f=assert(io.open(name..".tmp","w"))
    assert(f:write(string.format("FIELD1 %d %d\n",s.journal,s.blocks)));assert(f:close())
    local old=io.open(name,"r")
    if old then old:close();os.remove(name..".bak");assert(os.rename(name,name..".bak"))end
    if not os.rename(name..".tmp",name) then
        if old then os.rename(name..".bak",name) end
        error("journal rename failed")
    end
    dirty=false
end
local function validSlot(id)return id and id>=0 and id<100000 and id%1==0 end
local function save(s)
    if not validSlot(slot) or mode=="client" then return end
    dirty=true
    local success,err=pcall(fileWrite,s,slot)
    if not success then report(err) end
end
local function reset(travel)
    V.reset(travel);D.reset(travel);V.jam(false,travel)
    O.strayText=nil;O.strayJam=nil
    views,frame,sim={},nil,nil
    Book.reset();Photo.reset();Scan.reset();Route.reset();outgoing=nil
    last,phase,guestSeen,sendAt=0,0,0,0
    readyAt=os.clock()+5
end
local function start(id,fresh)
    sim=Q.new(os.time()+math.floor(os.clock()*97))
    if validSlot(id) then slot=id end
    if slot then Route.open(slot,fresh) end
    if slot and not fresh then sim.journal,sim.blocks=fileRead(slot) end
    if slot and fresh then save(sim) end
end
RegisterLoadMapPreHook(function()
    if dirty and sim then save(sim) end
    loading=true;map=nil;epoch=nil;mode=nil;seq=0;rx=0
    reset(true)
end)
RegisterLoadMapPostHook(function()loading=false;readyAt=os.clock()+6 end)
local base="/Script/PenDriverPro.BaseSaveGameManager:"
for _,key in ipairs({"LoadGame","UserLoadGame","UserNewGame"}) do
    local fresh=key=="UserNewGame"
    pcall(RegisterHook,base..key,function(_,n)
        local id=tonumber(n:get())
        if C.netMode()~="client" and validSlot(id) then
            slot=id
            Route.open(id,fresh)
            Book.reset(5);Photo.reset();Scan.reset();outgoing=nil
            if fresh then
                local success,err=pcall(fileWrite,{journal=0,blocks=0},id)
                if not success then report(err) end
            end
            if sim then sim.journal,sim.blocks=fileRead(id)end
        end
    end)
end
pcall(RegisterHook,base.."SaveGame",function(_,n)savePending=tonumber(n:get()) end,function(_,ret)
    local id=savePending;savePending=nil
    if validSlot(id) and ret:get() and sim and mode~="client" then slot=id;save(sim);Route.savedAs(id) end
end)
local function key(pc,name)return pc:IsInputKeyDown({KeyName=FName(name)})end
local function flashlight(pawn)
    local o={}
    pawn:GetActiveHandItem(false,o)
    local h=o["Hand Item"]
    if not ok(h) or not ok(h.Instance) or not ok(h.Instance.Archetype) then return false end
    local name=h.Instance.Archetype:GetFName():ToString():lower()
    return (name:find("flashlight",1,true) or name:find("lantern",1,true)) and h.IsOn==true or false
end
local function camera(pc)
    local cam=pc.PlayerCameraManager
    if not ok(cam) then return end
    local l,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local t=Q.point(l.X,l.Y,l.Z,r.Yaw)
    t.pitch=r.Pitch;t.actor=pc.Pawn
    t.parent=t.actor:GetAttachParentActor()
    t.seat=ok(t.parent)
    local success,light=pcall(flashlight,t.actor)
    t.light=success and light
    t.interact=not pc.bShowMouseCursor and key(pc,"E")
    t.use=not pc.bShowMouseCursor and key(pc,"LeftMouseButton")
    t.id="host"
    return t
end
local function participant(pc)
    return ok(pc) and ok(pc.Pawn) and N.lifecycle(pc)=="active" and N.peerSupports(pc,"veil1")
end
N.on("g.veil.eye",function(pc,msg)
    if mode~="listen" or not epoch or not participant(pc) then return end
    local id=C.identity(pc)
    if not id then return end
    local old=views[id]
    if old and os.clock()-old.at<.035 then return end
    local t,num=F.readCam(epoch,old and old.seq or 0,msg)
    if not t then return end
    local a=pc.Pawn:K2_GetActorLocation()
    if Q.dist(t,Q.point(a.X,a.Y,a.Z))>1300 then return end
    views[id]={p=t,seq=num,at=os.clock(),owner=C.lease(pc)}
end)
N.on("g.veil.state",function(_,msg)
    if mode~="client" or not epoch or not N.hostSupports("veil1") or N.lifecycle()~="active" then return end
    local t,num=F.read(epoch,rx,msg)
    if not t then return end
    rx,frame,guestSeen=num,t,os.clock()
end)
N.on("g.veil.route",function(_,msg)
    if mode=="client" and not loading and epoch and epoch==N.worldToken()
        and N.hostSupports("veil-route1") and N.lifecycle()=="active" then
        Route.accept(epoch,msg)
    end
end)
local function gather(t,me,cars,garage)
    local env={players={me},cars=cars,floor=D.floor,clear=D.clear,warp=D.warp,safe=D.safe,save=save}
    if cars[1] and tonumber(cars[1].cm.PlayerCarState) and cars[1].cm.PlayerCarState~=0 then me.seat=true end
    local peers={}
    if mode=="listen" then
        for _,pc in ipairs(N.guests()) do
            local id=C.identity(pc)
            if id and participant(pc) then
                local rec=views[id]
                local p
                if rec and t-rec.at<.55 and C.resolve(rec.owner) then
                    p=rec.p
                    p.actor=pc.Pawn;p.parent=p.actor:GetAttachParentActor()
                    p.seat=ok(p.parent) or (cars[2] and ok(cars[2].pilot) and C.identity(cars[2].pilot)==id)
                    p.guest=true;p.id=id
                    env.players[#env.players+1]=p
                else env.blind=true end
                peers[#peers+1]={pc=pc,p=p or {id=id,x=0,y=0,z=0}}
            elseif N.lifecycle(pc)=="active" then env.incompatible=true
            else env.blind=true end
        end
        for k,rec in pairs(views) do if t-rec.at>5 and not C.resolve(rec.owner) then views[k]=nil end end
    end
    return env,peers
end
-- Only the controller that performed the scan has the actual native event.
-- A client reports the encounter ID, never a path or a journal bit mask.
N.on("g.veil.scan",function(pc,msg)
    if mode~="listen" or not sim or not epoch or loading or not participant(pc)
        or not N.peerSupports(pc,"veil-scan1") or type(msg)~="string" or #msg>64 then return end
    local token,id,k=msg:match("^([^|]+)|(%d+)|(%d+)$")
    if token~=epoch or token~=N.worldToken() then return end
    id,k=tonumber(id),tonumber(k)
    local t=os.clock()
    local key=C.identity(pc)
    local view=views[key]
    if not view or t-view.at>.75 or not C.resolve(view.owner) then return end
    local e=sim.event
    if not e or e.received and e.received[key] then return end
    if not Scan.verify(e,view.p,D.clear,id,k) then return end
    e.received=e.received or {};e.received[key]=true
    Photo.grant(t,pc,k,id)
    local bit=1<<(k-1)
    if sim.journal&bit==0 then sim.journal=sim.journal|bit;save(sim) end
    Route.note(k)
    sendAt=0
end)
local function reportScan(t,receipt)
    if mode~="client" or not epoch or not N.hostSupports("veil-scan1") then return end
    if receipt then outgoing={r=receipt,next=t,count=0} end
    if not outgoing or t<outgoing.next then return end
    local r=outgoing.r
    if t-r.at>3 or not frame.event or frame.event.id~=r.id or frame.event.kind~=r.k then
        outgoing=nil;return
    end
    N.toHost("g.veil.scan",string.format("%s|%d|%d",epoch,r.id,r.k))
    outgoing.count=outgoing.count+1;outgoing.next=t+.45
    if outgoing.count>=3 or frame.journal&(1<<(r.k-1))~=0 then outgoing=nil end
end
local function show(t)
    if not frame then return end
    -- Only the host restores the local discovery mask from the current save.
    -- Clients consume host bits in memory, never writing to their own slots.
    local registered=Book.sync(t,frame.journal)
    if mode~="client" and sim and (registered & ~sim.journal)~=0 then
        sim.journal=sim.journal | registered
        frame.journal=sim.journal
        save(sim)
    end
    O.strayText=F.hud(frame);O.strayUntil=t+.45
    if frame.flags&2~=0 and B.strayPilot() then O.strayJam=t+.35 else O.strayJam=nil end
    V.jam(frame.flags&1~=0,false)
    V.sync(frame.event,D.floor)
    local receipt=Scan.take(t,registered)
    reportScan(t,receipt)
    Route.update(t,registered & frame.journal,sim and sim.event,map~="garage" and receipt or nil)
    Photo.tick(t,frame,registered,receipt)
end
local function discover(world)
    local level=U.GetGameplayStatics():GetCurrentLevelName(world,true):ToString()
    if level=="" or level=="None" or level:find("Menu") or level:find("Transition") or level:find("Intro") or level:find("Loading") then return end
    if level:find("Garage") then return "garage" end
    local instance=C.first("DrivingGameInstance")
    if ok(instance) and instance:IsInGarage() then return "garage" end
    return level
end
local function tick()
    local t=os.clock()
    if loading or t<retry then return end
    local m=C.netMode()
    local w=U.GetWorld()
    local pc=U.GetPlayerController()
    if not ok(w) or not ok(pc) or not ok(pc.Pawn) or m=="none" then
        if frame then reset(false) end
        return
    end
    Route.menu(t)
    if frame then Book.menu(t) end
    if U.GetGameplayStatics():IsGamePaused(w) then last=t;return end
    local token=N.worldToken()
    if m~=mode or token~=epoch then
        reset(false);mode=m;epoch=token;rx=0;seq=0;map=nil
    end
    if t<readyAt then return end
    if not map then map=discover(w);if not map then readyAt=t+1;return end end
    local garage=map=="garage"
    local dt=last>0 and math.min(.16,math.max(.001,t-last)) or .10;last=t
    if mode=="client" then
        if N.lifecycle()~="active" or not N.hostSupports("veil1") or not token or t-guestSeen>1.5 then
            if frame then V.reset(false);V.jam(false,false);frame=nil;O.strayText=nil;O.strayJam=nil;Book.reset();Photo.reset();Scan.reset();Route.hide();outgoing=nil end
        end
        local eye
        if N.lifecycle()=="active" and N.hostSupports("veil1") and token and not garage then
            eye=camera(pc)
            if eye then seq=seq+1;N.toHost("g.veil.eye",F.camera(token,seq,eye)) end
        end
        D.pilot(frame and t-guestSeen<.4 and frame.event,dt)
        show(t);return
    end
    if not sim then
        local mgr=C.first("BP_SaveGameManager_C")
        local id=ok(mgr) and tonumber(mgr:GetCurrentSlot()) or nil
        if not validSlot(id) and not validSlot(slot) then readyAt=t+1;return end
        start(id,false)
    end
    local me=camera(pc)
    if not me then return end
    local cars=not garage and D.cars(mode=="listen") or {}
    local env,peers=gather(t,me,cars,garage)
    if not garage and cars[1] and not env.incompatible then
        Q.tick(sim,env,dt)
        for _,c in ipairs(cars)do D.apply(c,dt) end
    else
        D.reset(false)
        if sim.event then sim.event=nil;sim.next=sim.time+7 end
        if env.incompatible then sim.msg="АРДА   /   Обновите мод аномалий у всех игроков";sim.msgEnd=sim.time+.5 end
    end
    frame=F.frame(sim,env,me)
    if #peers>0 and token and t>=sendAt then
        seq=seq+1;sendAt=t+(sim.event and .09 or .6)
        for _,guest in ipairs(peers) do
            local payload=F.frame(sim,env,guest.p)
            N.toGuest(guest.pc,"g.veil.state",F.pack(epoch,seq,payload))
            Route.push(guest.pc,epoch,seq,t,sim.journal)
        end
    end
    show(t)
end
local lastDraw=0
LoopInGameThreadWithDelay(33,function()
    if loading or not frame or not frame.event then return end
    local t=os.clock();local dt=math.min(.1,t-lastDraw);lastDraw=t
    local success,err=pcall(V.animate,dt)
    if not success then report(err);V.reset(false) end
end)
LoopInGameThreadWithDelay(95,function()
    local good,err=pcall(tick)
    if not good then
        report(err);retry=os.clock()+2
        pcall(reset,false)
    end
end)
C.log("PT|veil 1.4 native scanner and route records ready")
return M
