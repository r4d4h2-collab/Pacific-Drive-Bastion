-- A real ScannableObject, with the game's own GetLogData/CanBeScanned and noun.
-- PlayerEyeTraceMulti uses ScanTrace (ECC_GameTraceChannel11 = 24). These
-- shapes affect only that query. The player controller owns targeting and input.
local U,C,Q=require("UEHelpers"),require("common"),require("straycore")
local Book=require("straybook")
local M={}
local path="/Game/Gameplay/Props/Scannables/BP_Scannable_Base.BP_Scannable_Base"
local channel=24
local active,pending
local hooks={}
local hookAt,warningAt=0,0
local function live(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill)end
local function warn(s)
    if os.clock()>=warningAt then C.log("PT|scanner %s",tostring(s));warningAt=os.clock()+6 end
end
local function vec(x,y,z)return {X=x,Y=y,Z=z}end
local function rot(y)return {Yaw=y,Pitch=0,Roll=0}end
local I={Rotation={X=0,Y=0,Z=0,W=1},Translation=vec(0,0,0),Scale3D=vec(1,1,1)}
local function same(a,b)
    return live(a) and live(b) and C.identity(a)==C.identity(b)
end
local function sample(ctx)
    if not ctx then return end
    local ok,value=pcall(function()return ctx:get()end)
    if ok then return value end
    return ctx
end
local function note(arg,kind)
    local target=active
    if not target then return end
    local obj=sample(arg)
    local a=C.resolve(target.actor)
    if not live(a) or not live(obj) then return end
    if not same(a,obj) and not same(a.LogbookData,obj) then return end
    if not pending or pending.id~=target.id or pending.k~=target.k then
        pending={k=target.k,id=target.id,at=os.clock()}
        Book.changed()
    end
    if kind=="success" and not pending.success then
        pending.success=true
        C.log("PT|scanner completed kind="..target.k.." id="..tostring(target.id))
    end
    if kind=="photo" then pending.photo=true end
    if kind=="review" then pending.review=true end
end
local function postScan(_,arg,result)
    local ok,err=pcall(function()
        local value=sample(result)
        if value==true or value==1 then note(arg,"success") end
    end)
    if not ok then warn(err) end
end
local function postPicture(_,arg)
    local ok,err=pcall(note,arg,"photo")
    if not ok then warn(err) end
end
local function stopped(_,arg,result)
    local ok,err=pcall(function()
        local code=tonumber(sample(result))
        -- EN_ScanResult: success / canceled / lost / already in log book.
        if code==0 then note(arg,"success") elseif code==3 then note(arg,"review") end
    end)
    if not ok then warn(err) end
end
local function ensureHooks(t)
    if t<hookAt then return end
    hookAt=t+3
    if not hooks.scan then hooks.scan=pcall(RegisterHook,"/Script/PenDriverPro.BaseProgressionManager:ScanObject",function()end,postScan) end
    if not hooks.photo then hooks.photo=pcall(RegisterHook,"/Script/PenDriverInventory.LogBook:ScreenshotLogBookPicture",function()end,postPicture) end
    if not hooks.stop then hooks.stop=pcall(RegisterHook,"/Game/Systems/Controller/BP_PlayerController_MainCharacter.BP_PlayerController_MainCharacter_C:OnPlayerStopScanning_Event",stopped) end
    if not hooks.scan and not hooks.stop and not hooks.photo then warn("controller callbacks unavailable") end
end
function M.reset()
    active=nil;pending=nil;hookAt=0
end
function M.drop(shell)
    if active and active.actor==shell.actor then active=nil end
end
local function field(radius,inner)
    -- Thin, nonblocking targets on the visible perimeter. Do not blanket the
    -- entire road with a blocking box when standing inside a large field.
    local count=12
    local mid=radius*(1+math.cos(math.pi/count))*.5
    local width=radius*math.sin(math.pi/count)+9
    local depth=radius-mid+14
    for i=0,count-1 do
        local a=2*math.pi*i/count
        inner[#inner+1]={mid*math.cos(a),mid*math.sin(a),30,depth,width,31,1,math.deg(a)}
    end
    return inner
end
local function regions(k,flags,side,h)
    -- Local center and half extents, in cm. Keep the road open to other
    -- scan targets; the mirage's glowing gateway is at the far end of the road.
    if k==1 then return {{0,0,92,32,40,94}} end
    if k==2 then
        if flags&16~=0 then return {{6,0,124,27,42,63},{42,0,67,26,32,25}} end
        return {{5,0,92,27,45,94}}
    end
    if k==3 then return field(1240,{{0,0,119,96,39,125},{0,0,198,390,390,157,1}}) end
    if k==4 then return {{0,0,12,37,33,23}} end
    if k==5 then return field(1450,{{0,0,84,409,409,88}}) end
    if k==6 then
        local z=h and h[11] or 0
        local near=h and h[1] or 0
        return {{1924,684*side,251+z,48,302,259},{0,248,52+near,17,20,53},{0,-248,52+near,17,20,53}}
    end
    if k==7 then return field(1340,{{0,0,167,1110,1110,190,1}}) end
    if k==8 then return field(615,{{0,0,240,133,369,250},{0,0,225,385,385,232,1}}) end
    if k==9 then return {{0,0,14,287,100,89}} end
    if k==10 then return field(1480,{{0,0,185,341,341,186}}) end
end
local function attach(actor,d)
    local box=actor:AddComponentByClass(StaticFindObject("/Script/Engine.BoxComponent"),false,I,false)
    assert(live(box),"scan bounds unavailable")
    box:SetCollisionEnabled(0)
    box:SetGenerateOverlapEvents(false)
    box:K2_AttachToComponent(actor:K2_GetRootComponent(),FName("None"),2,2,2,false)
    box:SetBoxExtent(vec(d[4],d[5],d[6]),false)
    box:K2_SetRelativeLocationAndRotation(vec(d[1],d[2],d[3]),rot(d[8] or 0),false,{},true)
    box:SetCollisionResponseToAllChannels(0)
    box:SetCollisionResponseToChannel(channel,d[7] or 2)
    box:SetCollisionEnabled(1)
end
local function class()
    local name=path.."_C"
    local cls=Book.loadObject(name)
    if not live(cls) then
        pcall(LoadAsset,path)
        cls=StaticFindObject(name)
    end
    return cls
end
local function create(k,id,p,flags,side,h)
    ensureHooks(os.clock())
    local data=assert(Book.data(k),"logbook asset unavailable, anomaly "..tostring(k))
    local cls=class()
    assert(live(cls),"BP_Scannable_Base_C unavailable")
    local a=U.GetWorld():SpawnActor(cls,vec(p.x,p.y,p.z),rot(p.yaw))
    assert(live(a),"cannot spawn scanner target")
    local ok,lease=pcall(function()
        local mesh=a.StaticMesh
        if not live(mesh) then mesh=a:GetComponentByClass(StaticFindObject("/Script/Engine.StaticMeshComponent")) end
        assert(live(mesh),"placeholder mesh missing")
        mesh:SetCollisionEnabled(0)
        mesh:SetGenerateOverlapEvents(false)
        mesh:SetVisibility(false,false)
        mesh:SetHiddenInGame(true,false)
        mesh:SetCastShadow(false)
        local root=a:K2_GetRootComponent()
        root:SetMobility(2)
        a.LogbookData=data
        a.ScanNoun=FText("Аномалия")
        assert(same(a.LogbookData,data),"scan data not bound")
        for _,d in ipairs(regions(k,flags,side,h)) do attach(a,d) end
        return assert(C.lease(a))
    end)
    if not ok then pcall(function()a:K2_DestroyActor()end);error(lease) end
    active={actor=lease,k=k,id=id}
    C.log("PT|scanner target ready kind="..k.." id="..tostring(id))
    return a,lease
end
function M.spawn(k,id,p,flags,side,h)
    if k==0 then return end
    local ok,a,lease=pcall(create,k,id,p,flags,side,h)
    if ok then return a,lease end
    warn(a)
    -- A missing blueprint must not interrupt the encounter or auto-discover it.
end
function M.take(t,mask)
    if active then ensureHooks(t) end
    local r=pending
    if not r then return end
    if t-r.at>3 then pending=nil;return end
    if mask & (1<<(r.k-1))==0 then return end
    pending=nil
    return r
end
-- Confirm a guest's explicit completion only for the current encounter. The
-- position is the view already checked against that guest's pawn by strayzone.
function M.verify(event,eye,clear,id,k)
    if not event or not eye or event.id~=id or event.kind~=k or event.after or event.flags&128~=0 then return false end
    local origin=k==6 and event.anchor or event.pos
    if Q.dist(eye,origin)>15000 then return false end
    for _,r in ipairs(regions(k,event.flags,event.road)) do
        local point=Q.offset(origin,r[1],r[2],r[3])
        local radius=math.sqrt(r[4]^2+r[5]^2+r[6]^2)+(k==6 and 340 or 0)
        local dist=Q.dist(eye,point)
        local angle=math.min(88,16+math.deg(math.asin(math.min(1,radius/math.max(1,dist)))))
        if dist<radius+40 or Q.sees({clear=clear},eye,point,angle,18000) then return true end
    end
    return false
end
return M
