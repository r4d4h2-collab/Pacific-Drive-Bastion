local C,N,U,A,G,ids,ov=require("common"),require("net"),require("UEHelpers"),require("baystate"),require("baygear"),require("ids"),require("overlay")
local M={}
local valid=ids.alive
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

local job,request,reservation,revision,serial=nil,nil,nil,0,0
local state,server,commit,occupied,seenPeers,ownHint=nil,false,nil,false,{},nil
local message,untilTime,nextAim,trigger="",0,0,false
local function note(text)
    message=text;untilTime=os.clock()+1.5
end
local function hint(text)
    ov.bayCard=nil
    if ownHint and ov.bayHint==ownHint then ov.bayHint=nil end
    ownHint=text
    if text then ov.bayHint=text end
end
local function finish(success)
    local j=job;job=nil
    if not j then return end
    pcall(sound,"install_stop",j.point)
    pcall(function() if valid(j.fx) then j.fx:Deactivate() end end)
    if success then
        pcall(sound,j.put and "install_end" or "uninstall_end",j.point)
        if j.put then pcall(fx,"NS_InstallComplete",j.point,true) end
    end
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
function M.turboSeat(spec)
    local name=G.mesh(5,spec)
    local code=name and name:match("SM_CarPart_Engine_(%w+)_01_Wagon")
    return turboSeats[code] or turboSeats.Speed
end
local B01=require("b01control")
local Lids=require("b01hatch")
local Cargo=require("b01cargo")
local input=require("b01input")
local icons=require("b01icons")
local function point(i)
    if i==12 or i==13 then
        local d=state.b01 or {}
        if d[i==12 and "left" or "right"] then return A.point(state,233,i==12 and -166 or 166,109) end
    end
    if i==24 then
        local p=M.turboSeat(state.gear[5])
        return A.point(state,B01.point(i,p.X,p.Y,p.Z))
    end
    local slot=G.slots[i]
    return A.point(state,B01.point(i,slot[3],slot[4],slot[5]))
end
local function close(pc,i)
    if not state or not state.gear or not G.slots[i] or not valid(pc) or not valid(pc.Pawn) then return false end
    local a,b=pc.Pawn:K2_GetActorLocation(),point(i)
    return not valid(pc.Pawn:GetAttachParentActor()) and (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2<270^2
end
local function hands()
    local m=FindFirstOf("BP_InventoryManager_C")
    local h=valid(m) and m.Inventory_PlayerHand
    if not valid(h) then return end
    if h:GetNumItems()==0 then return h,"-" end
    if h:GetNumItems()~=1 then return end
    for k=0,h:GetNumSlots()-1 do
        local sl=h:GetSlot(k)
        if valid(sl) and sl:GetNumItems()==1 then
            local it=sl:GetItem(0)
            if valid(it) then return h,ids.spec(it),it end
        end
    end
end
local function changeHand(old,new)
    local h,spec,it=hands()
    if not h then return false end
    if new~="-" then
        if spec~=new or not valid(it) then return false end
        h:RemoveItem(it)
        return h:GetNumItems()==0
    end
    if spec~="-" then return false end
    local arch=ids.archetype(G.path(old))
    if not valid(arch) then return false end
    local item=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary"):CreateItemInstance(U.GetWorld(),arch,0)
    if not valid(item) then return false end
    ids.setProps(item,old)
    if G.emitters.kit(old) then
        local raw=tonumber(ids.spec(item):match(":h([^:]+)"))
        if not G.emitters.same(raw,G.emitters.raw(old)) then return false end
    end
    h:AddItem(item,true)
    return h:GetNumItems()==1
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
        return math.min(100,100*hp/mx),prop,mx
    end
end
local Fuel=require('b01fuel')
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
    Pour.point=nil;Pour.last=nil;Pour.id=nil;Pour.credit=0;Pour.fuel=nil
end
function Pour.flow(t,item,p,src)
    local id=item:GetAddress()
    if id~=Pour.id or Pour.fuel~=src or t-(Pour.last or t)>.28 then
        Pour.stop()
        Pour.id=id;Pour.last=t;Pour.point=p;Pour.fuel=src
        Pour.sound("car_insert",p)
    end
    Pour.credit=math.min(src and 2 or 5,Pour.credit+math.max(0,t-Pour.last)*(src and src.rate or 20))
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

local E=G.emitters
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

local function fillable(pc)
    return not occupied and state and state.gear and state.gear[26] and state.gear[26]~="-"
       and Lids.engineAccess(state) and math.abs(state.v or 0)<=1 and close(pc,26)
end
local function can(i,old,new)
    if not state or not state.gear or occupied or math.abs(state.v or 0)>1 or state.gear[i]~=old then return false end
    if i==30 and state.cure then return false end
    if not G.valid(i,new) or ((old=="-")==(new=="-")) then return false end
    if (i==5 or i>=24) and not Lids.engineAccess(state) then return false end
    if i==5 then for j=28,39 do if state.gear[j] and state.gear[j]~="-" then return false end end end
    if i==5 and (state.gear[24]~="-" or state.gear[25]~="-" or state.gear[26]~="-" or state.gear[27]~="-") then return false end
    if i>=24 and state.gear[5]=="-" then return false end
    return true
end
local Parts=require("b01parts")
local Bank,Charger=require("b01bank"),require("b01charge")
local charging,nextCharge,bankSaveAt
local Pick=require("b01pick")
local model
local Inspect=require("b01inspect")
local function send(pc)
    local extra=E.kit(state.gear[30]) and "|L4|"..E.pack(state.pods).."|"..E.pack(state.cure) or ""
    if N.peerSupports(pc,"b01-parts") then
        local fixed=Parts.pack(state)
        extra=extra.."|F1|"..(fixed=="" and "-" or fixed)
    end
    N.toGuest(pc,"g.bay.fit",N.worldToken().."|"..revision.."|"..G.pack(state.gear)..extra)
end
local function prepareKit(i,old,new)
    if i==30 then
        if E.kit(old) then return E.prepare(state,500,true) end
        if E.kit(new) then return E.lookup(state,E.raw(new),500) end
    end
    return {}
end
local function update(i,new,ticket)
    if i==30 then
        if E.kit(state.gear[i]) then E.release(state,ticket) end
        if E.kit(new) then
            E.fit(state,ticket)
            new=E.tag(new,state.h3*5)
        end
    end
    if i==26 then state.rWear=0 elseif i==27 then state.iWear=0 end
    if i==6 or i==14 or i==15 then Lids.reset(state,i) end
    state.gear[i]=new;revision=revision+1
    G.tune(state)
    commit()
    seenPeers={}
end
function M.sync(pc)
    local k=C.identity(pc)
    if k and seenPeers[k]~=revision then send(pc);seenPeers[k]=revision end
end
local synced,syncedPods,syncedCure,syncedFixed
N.on("g.bay.fit",function(_,data)
    if C.netMode()~="client" or not N.hostSupports("bay4") then return end
    local epoch,n,line=data:match("^([^|]+)|(%d+)|(.+)$")
    if not n or epoch~=N.worldToken() or tonumber(n)<revision then return end
    local head,bank=line:match("^(.-)|F1|([%d,%-]+)$")
    if N.hostSupports("b01-parts") and not head then return end
    local fixed=Parts.unpack(bank)
    if fixed==false then return end
    line=head or line
    local raw,a,b=line:match("^(.-)|L4|([%d.,%-]+)|([%d.,%-]+)$")
    local g=G.unpack(raw or line)
    if not g then return end
    syncedFixed=fixed
    synced=g;revision=tonumber(n)
    syncedPods,syncedCure=E.read(a),E.read(b)
    if state then state.fixed=syncedFixed;state.gear=g;state.pods=syncedPods;state.cure=syncedCure end
end)
local aim
local function reply(pc,n,verb)
    N.toGuest(pc,"g.bay.grant",N.worldToken().."|"..n.."|"..verb)
end
local function podPoint(i)
    local x,y,z=E.point(i)
    local a=math.rad(state.yaw)
    local sign=y>0 and 1 or -1
    local p=A.point(state,x,y,z)
    p.Z=p.Z+math.sin(math.rad(state.pitch or 0))*x-math.sin(math.rad(state.roll or 0))*y
    return p,-math.sin(a)*sign,math.cos(a)*sign
end
local function podAccess(pc,i)
    if not state or not state.gear or not E.kit(state.gear[30]) or occupied or math.abs(state.v or 0)>1 or
        state.lim and state.lim.on or not valid(pc) or not valid(pc.Pawn) or valid(pc.Pawn:GetAttachParentActor()) then return false end
    local a,b=pc.Pawn:K2_GetActorLocation(),podPoint(i)
    return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2<270^2
end
local function repairable(pc,i)
    return podAccess(pc,i) and not E.curing(state,i) and E.ensure(state)[i]<100
end
local function applyPod(i,kind,units)
    E.heal(state,i,units*R4.gain(kind),kind=="paste")
    revision=revision+1;seenPeers={}
    commit()
end
local function askPod(pc,n,data)
    local world,rev,idx,kind,count=data:match("^%d+|pod|([^|]+)|(%d+)|([1-4])|([%w]+)|([1-3])$")
    local i,units=tonumber(idx),tonumber(count)
    if world~=N.worldToken() or not i or tonumber(rev)~=revision or reservation or job or R4.job
        or (kind~="torch" and kind~="t2" and kind~="paste") or (kind=="paste" and units~=1)
        or not repairable(pc,i) or os.clock()<(R4.ready or 0) then
        send(pc);reply(pc,n,"no");return
    end
    units=math.min(units,math.ceil((100-state.pods[i])/R4.gain(kind)))
    reservation={n=n,pc=C.lease(pc),pod=i,kind=kind,units=units,untilTime=os.clock()+4,spec=state.gear[30]}
    reply(pc,n,"fix|"..units)
end
local function donePod(pc,n,x,data)
    local units=tonumber(data:match("^%d+|done|([1-3])$"))
    if not units or units>x.units or os.clock()>=x.untilTime or not repairable(pc,x.pod) or state.gear[30]~=x.spec then
        reply(pc,n,"no");return
    end
    applyPod(x.pod,x.kind,units)
    R4.ready=os.clock()+(x.kind=="paste" and .85 or math.max(0,units*.1-.08))
    send(pc);reply(pc,n,"saved")
end
local function paidPod(data)
    local world,n,verb,count=data:match("^([^|]+)|(%d+)|(%a+)|?(%d*)$")
    local req=request
    if not req or not req.pod or world~=N.worldToken() or req.n~=n then return end
    if verb=="no" or verb=="saved" then
        request=nil
        if verb=="saved" then
            R4.clientReady=os.clock()+(req.current.kind=="paste" and .85 or math.max(.025,(req.paid or 1)*.1-.06))
        end
        if verb=="no" then R4.stop(false);note("Проверь излучатель") end
        return
    end
    if verb~="fix" or req.applied then return end
    local pc=U.GetPlayerController()
    local hand=hands()
    local tool,kind
    if hand then tool,kind=R4.tool(hand) end
    local units=tonumber(count)
    local t=os.clock()
    local j=R4.job
    local ok=units and units>0 and units<=req.units and t<req.deadline and repairable(pc,req.pod)
        and not pc.bShowMouseCursor and pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")})
        and not pc:IsInputKeyDown({KeyName=FName("R")}) and R4.match(j,req.pod,kind,tool)
        and j==req.current and R4.aim(pc,podPoint)==req.pod
    local paid
    if ok then
        local good,amt=pcall(R4.pay,j,t,tool,hand,units)
        if good then paid=amt end
    end
    if paid then
        req.applied=true;req.paid=paid
        if kind=="paste" or j.count<=0 or state.pods[req.pod]+paid*R4.gain(kind)>=100 then R4.stop(true) end
        N.toHost("g.bay.work",n.."|done|"..paid)
    else
        request=nil;R4.stop(false)
        N.toHost("g.bay.work",n.."|cancel")
    end
end
local function workPod(pc,hand,l,r,edge,t)
    if not hand or not E.kit(state.gear[30]) then R4.stop(false);return end
    local item,kind,profile=R4.tool(hand)
    if not kind then R4.stop(false);return end
    local i,p=R4.aim(pc,podPoint)
    if not i or not podAccess(pc,i) then R4.stop(false);return end
    finish(false)
    local hp=E.ensure(state)[i]
    local why=E.curing(state,i) and "Паста застывает" or (kind~="view" and hp>=100 and "Ремонт не нужен") or nil
    if R4.job and (not l or r or why or not R4.match(R4.job,i,kind,item)) then R4.stop(false) end
    if not why and edge and l and not r and item and not R4.job and not request then
        why=R4.start(i,kind,item,profile,p,t,hp)
    end
    local j=R4.job
    if j and not request and (server or t>=(R4.clientReady or 0)) then
        local units=R4.units(j,t,hp)
        if units>0 then
            if server then
                local paid=R4.pay(j,t,item,hand,units)
                if paid then
                    applyPod(i,kind,paid)
                    hp=state.pods[i]
                    if kind=="paste" or hp>=100 or j.count<=0 then R4.stop(true) end
                else R4.stop(false);why="Проверь инструмент" end
            else
                serial=serial+1
                request={pod=i,n=tostring(serial),units=units,deadline=t+2,current=j}
                N.toHost("g.bay.work",table.concat({serial,"pod",N.worldToken(),revision,i,kind,units},"|"))
            end
        end
    end
    local title,action,frac=R4.label(i,hp,kind,why,t)
    hint((action and "[ЛКМ] " or "")..title)
    ov.bayCard={key=ownHint,time=t,title=title,action=action,progress=frac,hp=hp,outline={slot=45+i,pin={E.point(i)}}}
    return true
end

local function stopCharge(ok)
    local j=charging;charging=nil
    if not j then return end
    Charger.stop(j,ok)
    if j.dirty and server and commit then commit() end
end
local function credit(i,kind,n)
    local actual=Charger.apply(state,i,kind,n)
    if actual>0 then
        local now=os.clock()
        if kind=="kit" or Bank.get(state,i)>=49.99999 or not charging and not bankSaveAt or charging and now>=(charging.saveAt or 0) then
            commit()
            if charging then charging.dirty=false;charging.saveAt=now+.8
            else bankSaveAt=now+.75 end
        elseif charging then charging.dirty=true end
    end
    return actual
end
local function askCharge(pc,num,data)
    local epoch,rev,id,kind,count=data:match("^%d+|charge|([^|]+)|(%d+)|([1-4])|(%a+)|([1-3])$")
    local i,n=tonumber(id),tonumber(count)
    if not i or epoch~=N.worldToken() or tonumber(rev)~=revision or not N.peerSupports(pc,"b01-bank")
        or reservation or job or occupied or R4.job or Pour.point or charging or os.clock()<(nextCharge or 0)
        or not Charger.near(state,pc,i) then reply(pc,num,"no");return end
    n=Charger.limit(state,i,kind,n)
    if n==0 then reply(pc,num,"no");return end
    reservation={n=num,pc=C.lease(pc),cell=i,kind=kind,units=n,untilTime=os.clock()+4}
    reply(pc,num,"cell|"..n)
end
local function paidCharge(data)
    local epoch,num,op,count=data:match("^([^|]+)|(%d+)|(%a+)|?(%d*)$")
    local r=request
    if epoch~=N.worldToken() or num~=r.n then return end
    if op=="charged" or op=="no" then
        request=nil
        if op=="no" then stopCharge(false) end
        return
    end
    if op~="cell" or r.applied then return end
    local h,spec,it=hands()
    local pc=U.GetPlayerController()
    local n=tonumber(count)
    local j=r.current
    local paid
    if charging==j and valid(pc) and not pc.bShowMouseCursor and not occupied and h and n and n>=1 and n<=r.units
        and os.clock()<r.deadline and Charger.same(j,r.cell,Charger.kind(spec),it) and Charger.near(state,pc,r.cell)
        and pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")}) and not pc:IsInputKeyDown({KeyName=FName("R")}) then
        local slot,open=Fuel.aim(state,pc,nil,true)
        if open and slot==41+r.cell and Charger.limit(state,r.cell,j.kind,n)==n then
            local ok,value=pcall(Charger.pay,j,h,it,n,os.clock(),doses)
            if ok then paid=value end
        end
    end
    if paid then
        r.applied=true
        if j.kind=="kit" or j.count==0 then stopCharge(true) end
        N.toHost("g.bay.work",num.."|paid|"..paid)
    else
        request=nil;stopCharge(false)
        N.toHost("g.bay.work",num.."|cancel")
    end
end
N.on("g.bay.work",function(pc,data)
    if not server or not state or C.netMode()~="listen" or not N.peerSupports(pc,"bay4") or N.lifecycle(pc)~="active" then return end
    local n,op=data:match("^(%d+)|(%a+)")
    if not n or #n>14 then return end
    if op=="charge" then askCharge(pc,n,data);return end
    if charging then reply(pc,n,"no");return end
    if op=="pod" then askPod(pc,n,data);return end
    if op=="gas" then
        local epoch,ver,qty=data:match("^%d+|gas|([^|]+)|(%d+)|(%d+)$")
        local amount=tonumber(qty)
        if not amount or amount<1 or amount>20000 or epoch~=N.worldToken() or tonumber(ver)~=revision
           or not N.peerSupports(pc,"b01-fuel") or reservation or job or occupied or R4.job or Pour.point
           or os.clock()<(Pour.nextGas or 0) or not Fuel.near(state,pc) or state.fuel>=99.999 then
            reply(pc,n,"no");return
        end
        amount=math.min(amount,math.floor((100-state.fuel)*10000))
        if amount<=0 then reply(pc,n,"no");return end
        reservation={pc=C.lease(pc),n=n,gas=amount,untilTime=os.clock()+4}
        reply(pc,n,"gas|"..amount)
    elseif op=="pour" then
        local epoch,ver,qty=data:match("^%d+|pour|([^|]+)|(%d+)|(%d+)$")
        local amount=tonumber(qty)
        if not amount or amount<1 or amount>50000 or epoch~=N.worldToken() or tonumber(ver)~=revision or job or reservation
          or os.clock()<(Pour.ready or 0) or not fillable(pc) or (state.fluid or 100)>=100 then reply(pc,n,"no");return end
        amount=math.min(amount,math.floor((100-state.fluid)*10000+.5))
        if amount<1 then reply(pc,n,"no");return end
        reservation={pc=C.lease(pc),n=n,amount=amount/10000,untilTime=os.clock()+4}
        reply(pc,n,"fill|"..amount)
    elseif op=="ask" then
        local ver,i,new=data:match("^%d+|ask|(%d+)|(%d+)|([^|]+)$")
        i=tonumber(i)
        if not i or tonumber(ver)~=revision or reservation or job or R4.job or not close(pc,i) or not can(i,state.gear[i],new) then
            send(pc);reply(pc,n,"no");return
        end
        local ticket=prepareKit(i,state.gear[i],new)
        if not ticket then reply(pc,n,"no");return end
        reservation={n=n,pc=C.lease(pc),i=i,new=new,ticket=ticket,untilTime=os.clock()+12}
        reply(pc,n,ticket.raw and ("yes|"..string.format("%.9g",ticket.raw)) or "yes")
    elseif reservation and reservation.n==n and reservation.pc.key==C.identity(pc) then
        local x=reservation;reservation=nil
        if x.cell then
            local paid=tonumber(data:match("^%d+|paid|([1-3])$"))
            if paid and paid<=x.units and not occupied and os.clock()<x.untilTime
                and Parts.fixed(state,41+x.cell)>0 and credit(x.cell,x.kind,paid)>0 then
                nextCharge=os.clock()+(x.kind=="kit" and .85 or math.max(.01,paid*.1-.065))
                reply(pc,n,"charged")
            else reply(pc,n,"no") end
            return
        end
        if x.gas then
            local raw=tonumber(data:match("^%d+|paid|(%d+)$"))
            if raw and raw>0 and raw<=x.gas+6 and os.clock()<x.untilTime then
                Fuel.add(state,raw/10000);Pour.nextGas=os.clock()+raw/80000-.025
                commit();reply(pc,n,"filled")
            else reply(pc,n,"no") end
            return
        end
        if x.pod then donePod(pc,n,x,data);return end
        if x.amount then
            if op=="done" and fillable(pc) and os.clock()<x.untilTime then
                Pour.add(state,x.amount);commit();reply(pc,n,"filled")
                Pour.ready=os.clock()+x.amount/20
            else reply(pc,n,"no") end
            return
        end
        if op=="done" then update(x.i,x.new,x.ticket);reply(pc,n,"saved") else reply(pc,n,"no") end
    end
end)
N.on("g.bay.grant",function(_,data)
    if C.netMode()~="client" or not request then return end
    if request.cell then paidCharge(data);return end
    if request.pod then paidPod(data);return end
    if request.gas then
        local world,num,verb,qty=data:match("^([^|]+)|(%d+)|(%a+)|?(%d*)$")
        local r=request
        if world~=N.worldToken() or num~=r.n then return end
        if verb=="filled" or verb=="no" then request=nil;return end
        if verb~="gas" or r.applied then return end
        local h,spec,it=hands()
        local pc=U.GetPlayerController()
        local amt=tonumber(qty)
        local src=Fuel.source(spec)
        local id,open=Fuel.aim(state,pc,src)
        local paid
        if amt and amt>0 and amt<=r.qty and os.clock()<r.deadline and h and src and valid(it)
            and it:GetAddress()==r.id and valid(pc) and not pc.bShowMouseCursor and not occupied
            and pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")}) and not pc:IsInputKeyDown({KeyName=FName("R")})
            and id==41 and open and Fuel.near(state,pc) then
            local ok,n=pcall(Fuel.debit,it,src,amt/10000)
            if ok and n then paid=math.floor(n*10000+.5) end
        end
        r.applied=paid and paid>0
        if r.applied then Fuel.add(state,paid/10000) else request=nil end
        N.toHost("g.bay.work",num..(r.applied and ("|paid|"..paid) or "|cancel"))
        return
    end
    if request.pour then
        local world,num,verb,qty=data:match("^([^|]+)|(%d+)|(%a+)|?(%d*)$")
        local r=request
        if world~=N.worldToken() or num~=r.n then return end
        if verb=="filled" or verb=="no" then request=nil;return end
        if verb~="fill" or r.applied then return end
        local h,_,it=hands()
        local pc=U.GetPlayerController()
        local amount=tonumber(qty)
        local ok=amount and amount>0 and amount<=r.qty and os.clock()<r.deadline and h and Pour.isCan(it)
            and it:GetAddress()==r.id and valid(pc) and not pc.bShowMouseCursor and pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")})
            and not pc:IsInputKeyDown({KeyName=FName("R")}) and aim(pc,"Frost")==26
        if ok then
            local success,spent,remaining=pcall(Pour.debit,h,it,amount/10000)
            r.applied=success and spent~=nil
            if r.applied then Pour.add(state,spent);if remaining==0 then Pour.stop() end end
        end
        N.toHost("g.bay.work",num..(r.applied and "|done" or "|cancel"))
        if not r.applied then request=nil end
        return
    end
    local epoch,n,op,tag=data:match("^([^|]+)|(%d+)|(%a+)|?([%d.eE+%-]*)$")
    if epoch~=N.worldToken() or n~=request.n then return end
    local r=request
    if op=="yes" and not r.applied then
        local good=os.clock()<r.deadline and close(U.GetPlayerController(),r.i) and can(r.i,r.old,r.new)
        local ok,success=false,false
        local old=r.old
        if r.i==30 and E.kit(old) then
            local raw=tonumber(tag)
            good=good and raw and raw>=0 and raw<=500 and math.abs(E.raw(old)-raw)<.05
            if good then old=E.tag(old,raw) end
        elseif tag~="" then good=false end
        if good then ok,success=pcall(changeHand,old,r.new) end
        r.applied=ok and success
        N.toHost("g.bay.work",n..(r.applied and "|done" or "|cancel"))
        if not r.applied then request=nil;note("Проверь руки и подойди ближе") end
    elseif op=="saved" or op=="no" then
        request=nil;note(op=="saved" and "Деталь заменена" or "Слот занят или уже изменён")
        if op=="saved" then job=r;finish(true) end
    end
end)
aim=function(pc,held,inspect)
    local cam=pc.PlayerCameraManager
    if not valid(cam) then return end
    local o,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local a,b=math.rad(r.Pitch),math.rad(r.Yaw)
    local dx,dy,dz=math.cos(a)*math.cos(b),math.cos(a)*math.sin(b),math.sin(a)
    local match,score,aimPoint,bogie
    local leaf,dep=Lids.hit(state,o,dx,dy,dz)
    local exact=model and model.complete and model.picking and held=="-"
    if exact then
        local j,panel,axle,t=Pick.ray(model,state,o,dx,dy,dz)
        if j then
            if not inspect and not can(j,state.gear[j],held) then return end
            match,score,bogie=j,0,axle
            leaf=panel
            aimPoint={X=o.X+t*dx,Y=o.Y+t*dy,Z=o.Z+t*dz}
        end
    end
    local function consider(i,p,radius,axle)
        local x,y,z=p.X-o.X,p.Y-o.Y,p.Z-o.Z
        local d=dx*x+dy*y+dz*z
        local e=math.max(0,x*x+y*y+z*z-d*d)
        local cost=e+d*.85
        if d>4 and d<238 and e<radius^2 and (not score or cost<score) then
            match,score,aimPoint,bogie=i,cost,p,axle
        end
    end
    for i=5,39 do
        local current=state.gear[i]
        local eligible=(held=="Frost" and i==26 and current~="-") or (held=="-" and current~="-") or (held~="-" and current=="-" and G.valid(i,held))
        local visible=(i~=5 and i<24) or Lids.engineAccess(state)
        -- Use forgiving zones at handles, missing sockets and engine fittings only.
        if current and i~=31 and (not exact or i==5 or i>=24 or (leaf and leaf.slot==i and not match)) and ((inspect and current~="-" and visible) or
            (not inspect and eligible and (held=="Frost" and fillable(pc) or can(i,current,held)))) then
            local radius=i>=24 and 13 or i==5 and 23 or i>=20 and 50 or i>=18 and 24
                or (i==12 or i==13) and 57 or i==6 and 60 or 38
            if i==6 or i==14 or i==15 then
                if leaf and leaf.slot==i and (not match or dep<score/.85+12) then
                    match,score=i,0
                    aimPoint={X=o.X+dep*dx,Y=o.Y+dep*dy,Z=o.Z+dep*dz}
                end
            elseif i==22 or i==23 then
                -- Both wheels on a side share the same rear bogie service slot.
                for _,x in ipairs({-190,-314}) do consider(i,A.point(state,x,i==22 and -122 or 122,-14),radius,x) end
            else
                consider(i,point(i),radius)
                if i==16 or i==17 or i==6 or i==11 then
                    for _,side in ipairs({-1,1}) do
                        local x,y,z=B01.point(i)
                        consider(i,A.point(state,x,side*70,z),radius)
                    end
                end
            end
        end
    end
    if inspect and not match and state.gear[11]=="-" then
        local t=Cargo.opening(Lids,state,o,dx,dy,dz)
        if t then match=11;aimPoint={X=o.X+t*dx,Y=o.Y+t*dy,Z=o.Z+t*dz} end
    end
    if match then
        local hit={}
        local p=aimPoint
        if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),o,p,0,false,{pc.Pawn},0,hit,true,{},{},0) then
            local h=hit.ImpactPoint
            if (p.X-h.X)^2+(p.Y-h.Y)^2+(p.Z-h.Z)^2>38^2 then return end
        end
    end
    local scanPoint
    if match and aimPoint then
        local d=(aimPoint.X-o.X)*dx+(aimPoint.Y-o.Y)*dy+(aimPoint.Z-o.Z)*dz
        if d>1 and d<239 then
            scanPoint={X=o.X+dx*d,Y=o.Y+dy*d,Z=o.Z+dz*d}
        end
    end
    return match,leaf and match==leaf.slot and leaf or nil,bogie,scanPoint
end
function M.hasHint()return ownHint~=nil end
function M.damage()
    revision=revision+1
end
function M.locked()return reservation or job or request or R4.job or Pour.point or charging end
function M.hatch(t)
    local c=ov.bayCard
    if not c or not c.part or not c.part.hatch or c.key~=ov.bayHint or t-c.time>.12 or M.locked() then return end
    if c.part.hatch=="cargo" then return "cargo" end
    return "lid:"..c.part.hatch..":"..(c.part.opened and "0" or "1")
end
function M.reset()
    Inspect.reset();model=nil;charging=nil;nextCharge=nil;bankSaveAt=nil
    R4.job=nil;R4.ready=nil;R4.clientReady=nil;syncedPods=nil;syncedCure=nil;syncedFixed=nil
    state,job,request,reservation,synced=nil,nil,nil,nil,nil
    Pour.point=nil;Pour.stop();Pour.ready=0;Pour.nextGas=nil
    revision=0;seenPeers={};trigger=false;hint(nil);untilTime=0
end
local maximum=Parts.maximum
local function heldHealth(it)
    local b=FindObject("BFL_ItemPropertyUtilityFns_C","Default__BFL_ItemPropertyUtilityFns_C")
    if not valid(b) then return end
    local o={{},{},{},{},{},{},{},{},{},{}}
    b:GetHealth(it,U.GetWorld(),table.unpack(o))
    local value,mx=o[3].Health,o[4].MaxHealth
    if type(value)=="number" and type(mx)=="number" and mx>0 then return math.max(0,math.min(100,value*100/mx)) end
end
local function partCondition(spec,it)
    local raw=tonumber(spec:match(":h([^:]+)"))
    if it and raw then
        local ok,hp=pcall(heldHealth,it)
        if ok and hp then return hp end
    end
    local mx=maximum[G.path(spec):match("/(IA_%w[%w_]*)$")]
    if mx then return math.min(100,math.max(0,(raw or mx)*100/mx)) end
    return nil,raw
end
local function stopPour()
    if Pour.point then Pour.stop();if server and commit then commit() end end
end
local function batteryPort(i,pc,hand,item,kind,p,l,r,edge,t)
    if not kind or not valid(item) then stopCharge(false);return end
    if not server and not N.hostSupports("b01-bank") then stopCharge(false);return "Обновите мод хоста" end
    if not Charger.near(state,pc,i) then stopCharge(false);return "Подойди ближе" end
    if Bank.get(state,i)>=49.99999 then stopCharge(true);return "Полный заряд" end
    if not l or r or not Charger.same(charging,i,kind,item) then stopCharge(false) end
    if edge and l and not r and not request and not charging then
        local ok,j,err=pcall(Charger.begin,i,kind,item,p,t,repairComponent,doses)
        if not ok or not j then return err or "Проверь зарядку" end
        charging=j
    end
    local j=charging
    if not j then return l and "Отпусти ЛКМ" or "ЛКМ  Зарядить" end
    if request then return "Зарядка…",1 end
    local n=Charger.limit(state,i,kind,Charger.units(j,t))
    if n>0 then
        if server then
            local ok,paid=pcall(Charger.pay,j,hand,item,n,t,doses)
            if not ok or not paid then stopCharge(false);return "Проверь зарядку" end
            credit(i,kind,paid)
            local full=Bank.get(state,i)>=49.99999
            if full or kind=="kit" or j.count<=0 then
                stopCharge(true)
                return full and "Полный заряд" or "Заряжено"
            end
        else
            serial=serial+1
            request={cell=i,current=j,n=tostring(serial),units=n,deadline=t+2}
            N.toHost("g.bay.work",table.concat({serial,"charge",N.worldToken(),revision,i,kind,n},"|"))
        end
    end
    return "Зарядка…",math.min(1,math.max(0,(t-j.t)/j.delay))
end
local function port(pc,hand,spec,item,l,r,edge,t)
    local kind=Charger.kind(spec)
    local i,open,p=Fuel.aim(state,pc,Fuel.source(spec),kind)
    if not i or not open or i==41 then stopCharge(false) end
    if not i or not open then return end
    finish(false);R4.stop(false)
    local src=Fuel.source(spec)
    local battery=i~=41
    local h=Parts.pct(state,i)
    local title=battery and "Аккумулятор "..(i-41) or "Крышка бензобака"
    local status,progress
    if h==0 then stopCharge(false);status=battery and "Неисправен" or "Бак повреждён"
    elseif battery then
        stopPour()
        if server then Bank.sync(state) end
        status,progress=batteryPort(i-41,pc,hand,item,kind,p,l,r,edge,t)
        if not charging and pc:IsInputKeyDown({KeyName=FName("C")}) then status="Прочность "..h.."%" end
    elseif state.fuel>=99.999 then status="Бак полон"
    elseif src and valid(item) then
        local ok,left=pcall(Fuel.left,item,src)
        if not ok or not left then status="Нет подачи"
        elseif left<=.00005 then status=src.pump and "Нет топлива" or "Канистра пуста"
        elseif not server and not N.hostSupports("b01-fuel") then status="Обновите мод хоста"
        elseif not Fuel.near(state,pc) then status="Подойди ближе"
        elseif l and not r then
            Pour.flow(t,item,p,src)
            local amount=math.min(Pour.credit,100-state.fuel,left)
            if server and amount>0 and (Pour.credit>=.17 or amount==left or amount==100-state.fuel) then
                local success,spent,rest=pcall(Fuel.debit,item,src,amount)
                Pour.credit=0
                if not success or not spent then stopPour();note("Не удалось перелить топливо");return true end
                Fuel.add(state,spent)
                if rest<=.00005 or state.fuel>=100 then Pour.stop(state.fuel==100);commit()
                elseif t>=(Pour.saveAt or 0) then commit();Pour.saveAt=t+.8 end
            elseif not server and not request and (Pour.credit>=1 or amount==left or amount==100-state.fuel) then
                local qty=math.floor(amount*10000+.0001)
                if qty>0 then
                    serial=serial+1;Pour.credit=0
                    request={gas=true,n=tostring(serial),qty=qty,deadline=t+2,id=item:GetAddress()}
                    N.toHost("g.bay.work",serial.."|gas|"..N.worldToken().."|"..revision.."|"..qty)
                end
            end
        else status="ЛКМ  Заправить" end
    elseif spec and spec~="-" then status="Нужен бензин" end
    if not src or battery or status then stopPour() end
    local pct=battery and (2*Bank.get(state,i-41)) or state.fuel
    if battery and h>0 then
        title=title.."   "..string.format("%.1f / 50",pct*.5):gsub("%.",",")
    end
    if not pct then pct=0 end
    hint(title.."  "..math.ceil(pct).."%"..(status and ("   "..status) or ""))
    ov.bayCard={key=ownHint,time=t,title=title,part={meter=true,slot=i,level=pct,subtitle=status,charging=progress}}
    return true
end
function M.run(a,host,save,busy,t,truck)
    model=truck
    state,server,commit,occupied=a,host,save,busy
    if host then
        if not a.gear then a.gear=G.defaults() end
        if not a.power then G.tune(a) end
        if bankSaveAt and t>=bankSaveAt then bankSaveAt=nil;commit() end
        if reservation and (reservation.untilTime<t or not C.resolve(reservation.pc)) then reservation=nil end
    else a.fixed=syncedFixed;a.gear=synced;a.pods=syncedPods;a.cure=syncedCure end
    if t<nextAim then return end
    nextAim=t+.035
    if request and t>request.deadline+7 then stopCharge(false);request=nil;note("Нет ответа хоста") end
    local pc=U.GetPlayerController()
    if busy or not a.gear or not valid(pc) or not valid(pc.Pawn) or pc.bShowMouseCursor or math.abs(a.v or 0)>1 then stopCharge(false);stopPour();R4.stop(false);finish(false);hint(nil);return end
    local p=pc.Pawn:K2_GetActorLocation()
    if (p.X-a.x)^2+(p.Y-a.y)^2+(p.Z-a.z)^2>690^2 then stopCharge(false);stopPour();R4.stop(false);finish(false);hint(nil);return end
    local l=pc:IsInputKeyDown({KeyName=FName("LeftMouseButton")})
    local r=pc:IsInputKeyDown({KeyName=FName("R")})
    local edge=not trigger and (l or r)
    trigger=l or r
    if (request and not request.pour and not request.pod and not request.gas and not request.cell) or reservation then stopCharge(false);finish(false);hint("Согласование с хостом…");return end
    if t<untilTime then hint(message);return end
    local h,spec,item=hands()
    if port(pc,h,spec,item,l,r,edge,t) then return end
    if request and request.cell then return end
    if Pour.fuel then stopPour() end
    if workPod(pc,h,l,r,edge,t) then return end
    if Pour.isCan(item) and aim(pc,"Frost")==26 then
        finish(false)
        local left=health(item)
        local fluid=a.fluid or 100
        if not left or left<=0 or fluid>=100 then
            Pour.stop();hint(fluid>=100 and "Радиатор полон" or "Канистра пуста");return
        end
        if l and not r then
            Pour.flow(t,item,point(26))
            if host and Pour.credit>=1 then
                left=Pour.localFill(a,h,item,left)
                if not left then note("Не удалось перелить антифриз");return end
                if left==0 or a.fluid==100 or t>=(Pour.saveAt or 0) then commit();Pour.saveAt=t+1 end
            elseif not host and not request and Pour.credit>=4.99 then
                local qty=math.floor(math.min(left,5)*10000+.00001)
                if qty>0 then
                    serial=serial+1;Pour.credit=0
                    request={pour=true,n=tostring(serial),qty=qty,deadline=t+2,id=item:GetAddress()}
                    N.toHost("g.bay.work",serial.."|pour|"..N.worldToken().."|"..revision.."|"..qty)
                end
            end
        elseif Pour.point then Pour.stop();if host then commit() end end
        local title=Pour.label(a.fluid or 100,left)
        hint("[ЛКМ] "..title)
        ov.bayCard={key=ownHint,time=t,title=title,action="ToolPrimaryUse",progress=(a.fluid or 100)/100,hp=left,outline={slot=26}}
        return
    end
    if Pour.point then Pour.stop();if host then commit() end end
    if request then return end
    local i,leaf,axle,scanPoint
    if h and spec then i,leaf,axle,scanPoint=aim(pc,spec) end
    local actionable=i and close(pc,i) or false
    if not i then i,leaf,axle,scanPoint=aim(pc,"-",true) end
    if not i then stopCharge(false);stopPour();R4.stop(false);finish(false);hint(nil);return end
    local put=actionable and spec~="-"
    local old=a.gear[i]
    local rear=i==11 and close(pc,11)
    if i==11 and old=="-" and not put then
        finish(false)
        if not rear then hint(nil);return end
        hint("["..input.use.."] Открыть грузовой отсек")
        ov.bayCard={key=ownHint,time=t,title="Грузовой отсек",part={slot=11,id="B01Cargo",
            icon=icons.IA_Attach_Body_Door_Steel_Basic,empty=true,value="12 × 12",hatch="cargo",door="Открыть",use=input.use}}
        return
    end
    local down=actionable and ((put and l and not r) or (not put and r and not l))
    if job and (job.i~=i or not down or job.old~=old or job.new~=spec) then finish(false) end
    if edge and down and close(pc,i) then
        job={i=i,old=old,new=spec,put=put,t=t,point=point(i)}
        pcall(sound,"install",job.point)
        local good,effect=pcall(fx,"NS_EmptyInstall_Loop",job.point,false)
        if good then job.fx=effect end
    end
    local frac=job and math.min(1,(t-job.t)/(put and 1.5 or 1.2)) or 0
    local desc=(put and spec or old)
    local hp,raw=partCondition(desc,put and item or nil)
    local id=G.path(desc):match("/(IA_%w[%w_]*)$")
    local name=leaf and leaf.label or G.info(desc).name
    local slot=leaf and G.info(desc).name or G.slots[i][6]
    local lid=rear and "cargo" or leaf and old~="-" and (host or N.hostSupports("b01-lids")) and leaf.id
    local use=lid or ((i==12 or i==13) and input.atDoor(pc,a))
    local opening=use and ((a.b01 or {})[use] and "Закрыть" or "Открыть")
    local door=use=="left" and ("Сесть   /   удерж. "..opening:lower()) or opening
    local action=actionable and (put and "ToolPrimaryUse" or "SwapEquipment") or nil
    local verb=actionable and (put and "Установить" or "Снять") or ""
    local inspect=not job and not put and pc:IsInputKeyDown({KeyName=FName("C")})
    if rear and not (inspect or job or put) then name="Грузовой отсек" end
    local value=hp and (math.ceil(hp).."%") or raw and (math.floor(raw).." ед.") or ""
    if rear and not (inspect or job or put) then value="12 × 12" end
    local maximumHP=maximum[id]
    local detail=inspect and (slot.."    "..(hp and maximumHP and
        (math.ceil(hp*.01*maximumHP-.00001).." / "..maximumHP.." ед.") or value)
        ..(actionable and (put and "    Монтаж 1,5 с" or "    Демонтаж 1,2 с") or "")) or nil
    hint((door and ("["..input.use.."] "..door.."   ") or "")..(actionable and (put and "[ЛКМ] " or "[R] ") or "")
        ..name.."  "..value..(job and ("  /  "..math.floor(100*frac).."%") or ""))
    local pin
    if i>=24 then
        local row=G.slots[i]
        local z=i==24 and M.turboSeat(a.gear[5])
        pin={B01.point(i,z and z.X or row[3],z and z.Y or row[4],z and z.Z or row[5])}
    end
    local scan
    if scanPoint and not put and not job and old~="-" and G.info(old) and close(pc,i) then
        scan={path=G.path(old),point=scanPoint,key=table.concat({i,lid or "",axle or 0},"/")}
    end
    ov.bayCard={key=ownHint,time=t,title=name,action=action,progress=job and frac or nil,hp=hp,scan=scan,
        part={id=id,icon=icons[id],value=value,door=door,hatch=lid,doorSide=use,opened=use and (a.b01 or {})[use],
              use=input.use,verb=verb,detail=detail,slot=i,axle=axle,pin=pin,empty=put,
              inspect=inspect and Inspect.read(a,i,id,t) or nil}}
    if frac<1 then return end
    if not can(i,old,spec) or not close(pc,i) then finish(false);return end
    if host then
        local ticket,err=prepareKit(i,old,spec)
        if not ticket then finish(false);note(err);return end
        local success=changeHand(ticket.raw and E.tag(old,ticket.raw) or old,spec)
        if success then update(i,spec,ticket) end
        finish(success);note(success and (put and "Установлено" or "Снято") or "Перенос не удался")
    else
        serial=serial+1;request=job;request.n=tostring(serial);request.deadline=t+4
        finish(false);request.fx=nil
        N.toHost("g.bay.work",serial.."|ask|"..revision.."|"..i.."|"..spec)
    end
end
return M
