-- Register the focused attachment for the game's own ScanObject action.
-- Only the controller may complete the scan. No manual unlocks or synthetic logbook entries.
local U,C=require("UEHelpers"),require("common")
local S={}
local channel=24 -- ScanTrace, ECC_GameTraceChannel11
local base="/Game/Gameplay/Inventory/BaseItems/Car/BP_BaseAttachmentManifestation.BP_BaseAttachmentManifestation_C"
local identity={Translation={X=0,Y=0,Z=0},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
local flat={Pitch=0,Yaw=0,Roll=0}
local function live(o)
    return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill)
end
local function dispose(target)
    local a=target and C.resolve(target.actor)
    if a then a:K2_DestroyActor() end
end
function S.hide(ctx)
    local active=ctx and ctx.scanActive
    if not active then return end
    ctx.scanActive=nil
    local b=C.resolve(active.box)
    if b then b:SetCollisionEnabled(0) end
end
function S.clear(ctx)
    if not ctx or not ctx.scanPool then return end
    S.hide(ctx)
    for _,v in pairs(ctx.scanPool) do pcall(dispose,v) end
    ctx.scanPool=nil
end

local function create(path,pos)
    local ids=require("ids")
    local cls=assert(ids.asset(base),"base manifestation")
    local ia=assert(ids.archetype(path),"part archetype")
    local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
    assert(live(lib),"inventory library")
    local w=U.GetWorld()
    local inst=lib:CreateItemInstance(w,ia,0)
    assert(live(inst),"scan instance")
    -- This base class only has a scene root. It is not a world item, a pick-up or a second equipment slot.
    local a=w:SpawnActor(cls,pos,flat)
    assert(live(a),"scan target")
    local ok,result=pcall(function()
        local root=a:K2_GetRootComponent()
        root:SetMobility(2)
        a.Instance=inst
        local data=a:GetLogData()
        assert(live(data) and data:GetAddress()==inst:GetAddress(),"scan binding")
        local b=a:AddComponentByClass(StaticFindObject("/Script/Engine.BoxComponent"),false,identity,false)
        assert(live(b),"scan bounds")
        b:SetCollisionEnabled(0)
        b:SetGenerateOverlapEvents(false)
        b:SetMobility(2)
        b:K2_AttachToComponent(root,FName("None"),2,2,2,false)
        b:K2_SetRelativeLocationAndRotation({X=0,Y=0,Z=0},flat,false,{},true)
        b:SetBoxExtent({X=8,Y=8,Z=8},false)
        b:SetCollisionResponseToAllChannels(0)
        b:SetCollisionResponseToChannel(channel,2)
        return {actor=assert(C.lease(a)),box=assert(C.lease(b)),path=path}
    end)
    if not ok then a:K2_DestroyActor();error(result) end
    return result
end

local function bind(ctx,req)
    ctx.scanPool=ctx.scanPool or {}
    local key=req.key
    local target=ctx.scanPool[key]
    if not target or target.path~=req.path or not C.resolve(target.actor) or not C.resolve(target.box) then
        S.hide(ctx)
        if target then dispose(target);ctx.scanPool[key]=nil end
        target=create(req.path,req.point)
        ctx.scanPool[key]=target
    end
    if ctx.scanActive~=target then S.hide(ctx) end
    local a,b=C.resolve(target.actor),C.resolve(target.box)
    if not a or not b then S.hide(ctx);return end
    local p,old=req.point,target.pos
    if not old or (p.X-old.X)^2+(p.Y-old.Y)^2+(p.Z-old.Z)^2>.04 then
        a:K2_SetActorLocationAndRotation(p,flat,false,{},true)
        target.pos=p
    end
    if ctx.scanActive~=target then
        ctx.scanActive=target
        b:SetCollisionEnabled(1)
    end
end
function S.tick(ctx,ov,t)
    if not ctx then return end
    local card=ov.bayCard
    local req=card and card.scan
    if not req or not ctx.complete or ctx.live==false or card.key~=ov.bayHint or t-card.time>.115 then
        S.hide(ctx);return
    end
    if ctx.scanStamp==card then return end
    ctx.scanStamp=card
    if ctx.scanFail==req.path and t<ctx.retryScan then S.hide(ctx);return end
    local ok,err=pcall(bind,ctx,req)
    if not ok then
        pcall(S.hide,ctx)
        ctx.scanFail=req.path;ctx.retryScan=t+4
        C.log("PT|B01 scan failed %s %s",req.path,tostring(err))
    end
end
return S
