-- The B-01 uses the government's science truck layout and the normal transfer screen.
-- Nothing on the ground, no world pickup, no roll-on-open loot and no reference to Inventory_Trunk.
local C={}
local layoutPath="/Game/Gameplay/Inventory/Containers/CL_Lootable_TruckBed_Gov.CL_Lootable_TruckBed_Gov"
local classPath="/Game/Gameplay/Inventory/GenericItemProperties/Components/BP_InventoryContainerComponent_ExternalInventory.BP_InventoryContainerComponent_ExternalInventory_C"
local libPath="/Script/PenDriverInventory.Default__InventoryBlueprintLibrary"

function C.attach(actor,ids)
    local live=ids.alive
    assert(live(actor),"no truck")
    local layout=assert(ids.asset(layoutPath),"science truck layout")
    assert(layout.ContainerWidth==12 and layout.ContainerHeight==12,"unexpected truck grid")
    local cls=assert(ids.asset(classPath),"inventory component")
    local lib=StaticFindObject(libPath)
    assert(live(lib),"inventory library")
    -- Same argument order as BP_Lootable_Base.Initialize Container. The component
    -- keeps a strong engine reference while the truck is parked, driving or hidden.
    local c=lib:CreateContainerWithLayout(actor,layout.Title,layout)
    assert(live(c) and live(c.Layout) and c.Layout:GetAddress()==layout:GetAddress(),"truck container")
    assert(c:GetNumItems()==0,"unexpected truck contents")
    local part=actor:AddComponentByClass(cls,true,{Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1},
        Rotation={X=0,Y=0,Z=0,W=1}},false)
    assert(live(part),"truck container owner")
    local ok,err=pcall(function()
        part.Container=c
        assert(live(part.Container) and part.Container:GetAddress()==c:GetAddress(),"container binding")
    end)
    if not ok then part:DestroyComponent();error(err) end
    return part,c
end

-- A removed shutter leaves the opening accessible. Ignore the bumper, roof and side walls.
function C.opening(lids,a,o,dx,dy,dz)
    local x,y,z,u,v,w=lids.localRay(a,o,dx,dy,dz)
    if u<=.04 or x>=-425 then return end
    local depth=(-425-x)/u
    if depth>1 and depth<238 and math.abs(y+v*depth)<=100 and z+w*depth>=70 and z+w*depth<=187 then
        return depth
    end
end

function C.sound(p,helpers)
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if ak and ak:IsValid() then
        ak:PostEventAtLocationByName("sfx_provider_cosmetic_truck_shut_open",p,{Pitch=0,Yaw=0,Roll=0},helpers.GetWorldContextObject())
    end
end

-- The shutter's pivot is above its top slat. Gather the slats up to that rail, never through the roof.
function C.move(ctx,dt,opened,d)
    local old=ctx.shutter or 0
    if not d and not opened and old==0 then return end
    local f=math.max(0,math.min(1,old+(opened and 3.2 or -4)*dt))
    if d then f=require("b01swing").step(ctx,d,"shutter",old,f,dt) end
    local door=ctx.mesh.Roller_door
    if door and (old~=f or ctx.lastShutter~=door) then
        door:SetRelativeScale3D({X=1,Y=1,Z=1-.86*f*f*(3-2*f)})
        ctx.lastShutter=door
    end
    ctx.shutter=f
end
return C
