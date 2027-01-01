-- Match the two garage inventory tools. The anchor cable has no battery charge.
local ids,U=require("ids"),require("UEHelpers")
local Bank,Parts=require("b01bank"),require("b01parts")
local T={}
local kinds={
    IA_Tool_Target_BatteryCharger_Consumable="kit",
    IA_Tool_Target_BatteryCharger_Basic="plasma"
}
-- WB.Tuning.Tools.BatteryCharger.{Kit,Reusable}.ChargeAmt
local config={
    kit={gain=30,delay=1,class="BP_Tool_Target_Consumable_ChargeBattery_Base_C",event="sfx_tool_kit_charge_"},
    plasma={gain=1.2,delay=.4,class="BP_Tool_Target_BatteryCharger_Basic_C",event="sfx_tool_batteryjuicer_"}
}
local valid=ids.alive
function T.kind(spec)return type(spec)=="string" and kinds[spec:match("/(IA_[%w_]+)")] or nil end
function T.near(s,pc,i)
    if not s or not s.gear or not i or i<1 or i>4 or Parts.fixed(s,41+i)<=0 or math.abs(s.v or 0)>1 then return false end
    if s.gear[15]~="-" and not require("b01swing").open(s.b01,"battery") then return false end
    if not valid(pc) or not valid(pc.Pawn) or valid(pc.Pawn:GetAttachParentActor()) then return false end
    local p=pc.Pawn:K2_GetActorLocation()
    local h=math.rad(s.yaw)
    local x,y=p.X-s.x,p.Y-s.y
    local u,v=x*math.cos(h)+y*math.sin(h),y*math.cos(h)-x*math.sin(h)
    return v>85 and (u-(-32+(i-1)*36))^2+(v-130)^2+(p.Z-s.z)^2<270^2
end
function T.limit(s,i,kind,n)
    local spec=config[kind]
    if not spec or not n or n<1 or n%1~=0 or n>(kind=="kit" and 1 or 3) then return 0 end
    local gap=50-Bank.get(s,i)
    if gap<.00001 then return 0 end
    return math.min(n,math.ceil(gap/spec.gain-.000001))
end
function T.apply(s,i,kind,n)
    return Bank.add(s,i,n*config[kind].gain)
end
local function sound(j,event)
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if valid(ak) then
        ak:PostEventAtLocationByName(config[j.kind].event..event,j.point,
            {Pitch=0,Yaw=0,Roll=0},U.GetWorldContextObject())
    end
end
function T.stop(j,success)
    if not j or j.ended then return end
    j.ended=true
    pcall(sound,j,success and "stop" or "cancel")
    if success and j.kind=="kit" then
        pcall(sound,j,"full")
        pcall(function()
            local lib=StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary")
            local fx=StaticFindObject("/Game/VFX/Gameplay/Items/BatteryCharger/NS_BatterChargerPop.NS_BatterChargerPop")
            if valid(lib) and valid(fx) then
                lib:SpawnSystemAtLocation(U.GetWorldContextObject(),fx,j.point,{Pitch=0,Yaw=0,Roll=0},
                    {X=.75,Y=.75,Z=.75},true,true,0,false)
            end
        end)
    end
end
function T.begin(i,kind,it,p,t,component,doses)
    local q=config[kind]
    local c,err,actor=component(it,q.class)
    if err then return nil,"Смести прицел на АКБ" end
    local left=doses(it)
    if not left or left<=0 then return nil,"Зарядка разряжена" end
    local j={i=i,kind=kind,id=it:GetAddress(),point=p,t=t,due=t+q.delay,count=left,
             comp=c,actor=actor,delay=q.delay}
    pcall(sound,j,"start")
    return j
end
function T.same(j,i,kind,it)
    return j and not j.ended and j.kind==kind and i==j.i and valid(it) and it:GetAddress()==j.id
       and (not j.actor or valid(j.actor) and not valid(j.actor.TargetedActor))
end
function T.units(j,t)
    if t<j.due then return 0 end
    return math.min(j.count,j.kind=="kit" and 1 or math.min(3,1+math.floor((t-j.due)*10)))
end
-- Some item manifestations do not expose BP_DurabilityComponent. Apply the
-- native integer property in that case, just as when restoring an item.
local function fallback(it,hand,left,n)
    if n==left then
        hand:RemoveItem(it)
        return hand:GetNumItems()==0 and n or nil
    end
    local prop
    it.Archetype.Properties:ForEach(function(_,v)
        local p=v:get()
        if valid(p) and p:GetFName():ToString()=="IP_Durability" then prop=p end
    end)
    local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
    if valid(lib) and prop then lib:SetItemProperty(prop,it,FName("Durability"),left-n) end
end
function T.pay(j,hand,it,n,t,doses)
    if not valid(hand) or hand:GetNumItems()~=1 or not T.same(j,j.i,j.kind,it)
        or T.kind(ids.path(it.Archetype))~=j.kind or n<1 or n>j.count or doses(it)~=j.count then return end
    local paid
    if valid(j.comp) then
        local out,empty={},{}
        j.comp["Reduce Durability"](j.comp,n,out,empty)
        paid=out["Amount Emptied"]
        if empty.Empty==true and hand:GetNumItems()==0 then paid=j.count end
    elseif not j.actor then
        paid=fallback(it,hand,j.count,n)
    else return end
    if (not paid or paid<=0) and valid(it) and hand:GetNumItems()==1 then
        local left=doses(it)
        if left then paid=j.count-left end
    end
    if not paid or paid%1~=0 or paid<1 or paid>n then return end
    j.count=j.count-paid;j.due=math.max(j.due+paid*.1,t+.025)
    return paid
end
return T
