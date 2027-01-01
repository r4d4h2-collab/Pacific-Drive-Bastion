-- Single source of truth for fuel amounts. Units match the native :f value.
local U,ids=require("UEHelpers"),require("ids")
local Parts,Lids=require("b01parts"),require("b01hatch")
local F={}
local sources={
    IA_Tool_Target_FuelCan={rate=3.9},
    IA_Tool_Target_FuelCan_5Gal={rate=5.85},
    IA_Tool_Target_Resource_GasPumpHandle={rate=7.8,pump=true},
    IA_Tool_Target_Resource_Truck_GasPumpHandle={rate=7.8,pump=true},
    IA_Tool_Target_Garage_GasGarageHandle={rate=7.8,pump=true,infinite=true},
}
function F.source(spec)
    return type(spec)=="string" and sources[spec:match("/(IA_[%w_]+)")] or nil
end
local function read(it)
    local b=ids.bfl()
    if not ids.alive(b) then return end
    local v={}
    b:GetFuelableInfo(it,U.GetWorld(),v,{},{},{},{},{})
    local n=v.Fuel
    if type(n)=="number" and n>=0 and n<=100000 then return n end
end
function F.left(it,source)
    if not source or not ids.alive(it) or not ids.alive(it.Archetype) then return end
    if source.infinite then return 100 end
    return read(it)
end
function F.debit(it,src,qty)
    if not src or not qty or qty<=0 or qty>2 or not ids.alive(it) or not ids.alive(it.Archetype) then return end
    if F.source(ids.path(it.Archetype))~=src then return end
    local n=F.left(it,src)
    if not n or n+.00001<qty then return end
    if src.infinite then return qty,n end
    local prop
    it.Archetype.Properties:ForEach(function(_,v)
        local p=v:get()
        if ids.alive(p) and p:GetFName():ToString()=="IP_Fuelable" then prop=p end
    end)
    local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
    if not prop or not ids.alive(lib) then return end
    local to=math.max(0,n-qty)
    if to<.00005 then to=0 end
    -- Do not consume the can. Only its native float property changes.
    lib:SetItemProperty(prop,it,FName("Fuel"),(string.unpack("<i4",string.pack("<f",to))))
    local after=read(it)
    if after and n>after and math.abs(after-to)<.00051 then return n-after,after end
end
function F.add(s,amount)
    s.fuel=math.min(100,s.fuel+amount)
    if s.fuel>=99.999 then s.fuel=100 end
    s.fuelChanged=true
end
function F.near(s,pc)
    if not s or not s.gear or not ids.alive(pc) or not ids.alive(pc.Pawn) or math.abs(s.v or 0)>1 then return false end
    if s.gear[14]~="-" and not require("b01swing").open(s.b01,"fuelF") then return false end
    if Parts.fixed(s,41)<=0 or ids.alive(pc.Pawn:GetAttachParentActor()) then return false end
    local p=pc.Pawn:K2_GetActorLocation()
    local h=math.rad(s.yaw)
    local x,y=p.X-s.x,p.Y-s.y
    local u,v=x*math.cos(h)+y*math.sin(h),y*math.cos(h)-x*math.sin(h)
    return v< -85 and (u-47)^2+(v+128)^2+(p.Z-s.z-1)^2<270^2
end
function F.aim(s,pc,refuel,charger)
    if not s or not s.gear or not ids.alive(pc) or not ids.alive(pc.PlayerCameraManager) then return end
    local cam=pc.PlayerCameraManager
    local o,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local a,b=math.rad(r.Pitch),math.rad(r.Yaw)
    local dx,dy,dz=math.cos(a)*math.cos(b),math.cos(a)*math.sin(b),math.sin(a)
    local id,open,t=Lids.port(s,o,dx,dy,dz)
    if not id then return end
    if open and not (refuel and id==41 or charger and id>=42) then
        local lid,dist=Lids.hit(s,o,dx,dy,dz)
        if lid and s.gear[lid.slot]~="-" and dist<t-6 then return end
    end
    local p={X=o.X+t*dx,Y=o.Y+t*dy,Z=o.Z+t*dz}
    local hit={}
    if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),o,p,0,false,{pc.Pawn},0,hit,true,{},{},0) then
        local q=hit.ImpactPoint
        if (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2>24^2 then return end
    end
    return id,open,p
end
return F
