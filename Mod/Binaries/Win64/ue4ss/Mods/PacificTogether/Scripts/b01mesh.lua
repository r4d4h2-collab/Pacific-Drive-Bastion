-- Compiled, original GLB data. No collision primitives or vehicle managers registered by the render model.
local I=require("b01index")
local Panel=require("b01panel")
local Pick=require("b01pick")
local X={}
local U,C=require("UEHelpers"),require("common")
local function valid(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function vec(x,y,z)return {X=x,Y=y,Z=z}end
local function rot(y,p,r)return {Yaw=y or 0,Pitch=p or 0,Roll=r or 0}end
local function col(r,g,b,a)return {R=r,G=g,B=b,A=a or 1}end
local function asset(path)
    local o=StaticFindObject(path)
    if not valid(o) then pcall(LoadAsset,path);o=StaticFindObject(path) end
    if valid(o) then return o end
end
X.valid=valid;X.vec=vec;X.rot=rot;X.col=col;X.asset=asset
local function component(ctx,class,xyz,rotation)
    local c=ctx.actor:AddComponentByClass(StaticFindObject("/Script/"..class),true,
        {Translation=vec(0,0,0),Scale3D=vec(1,1,1),Rotation={X=0,Y=0,Z=0,W=1}},false)
    assert(valid(c),class);ctx.parts[#ctx.parts+1]=c
    c:SetVisibility(false,false);c:SetMobility(2)
    if not class:find("LightComponent") then
        c:SetGenerateOverlapEvents(false);c:SetCollisionEnabled(0)
    end
    c:K2_AttachToComponent(ctx.parent,FName("None"),2,2,2,false)
    c:K2_SetRelativeLocationAndRotation(xyz,rotation or rot(),false,{},true)
    return c
end
X.component=component
local dir="ue4ss/Mods/PacificTogether/Scripts/"
local binary
local function data()
    if binary then return binary end
    local f=assert(io.open(dir.."B01_road.bin","rb"))
    local b=f:read("*a");f:close()
    assert(#b==17607942 and b:sub(1,6)=="B01m07","B01 mesh data")
    binary=b;return b
end
-- Material assets are held by registered components. The decoded PNG is never streamed from a URL.
local function texture(ctx,cabin)
    local file=cabin and "B01_console.png" or "B01_enamel.png"
    local t=ctx.textures[file]
    if valid(t) then return t end
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    t=lib:ImportFileAsTexture2D(U.GetWorldContextObject(),dir..file)
    assert(valid(t),file)
    ctx.textures[file]=t
    return t
end
local function luminous(ctx,c,i,kind)
    local m=assert(asset("/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque"))
    local mid=c:CreateDynamicMaterialInstance(i,m,FName("B01_Luminous_"..kind))
    assert(valid(mid))
    mid:SetTextureParameterValue(FName("SlateUI"),texture(ctx,kind==1 or kind>=18))
    mid:SetVectorParameterValue(FName("TintColorAndOpacity"),col(1,1,1))
    mid:SetScalarParameterValue(FName("OpacityFromTexture"),0)
    return mid
end
-- Shared instances, referenced from registered components. No edits to car assets.
local refs={
 [3]="/Game/Characters/PlayerCar/Art/Materials/MI_PlayerCar_Chrome.MI_PlayerCar_Chrome",
 [4]="/Game/Gameplay/Inventory/Items/Car/Wheels/Wheel_Basic_01/MI_Wheel_Basic_01_Tire_Rubber.MI_Wheel_Basic_01_Tire_Rubber",
 [5]="/Game/Characters/PlayerCar/Art/Materials/MI_PlayerCar_Plastic_Black.MI_PlayerCar_Plastic_Black"
}
-- Interior and exterior share one imported texture each. Cloth, worn metal
-- and enamel use separate lit surfaces and only the dials/legends/needles glow.
local surfaces={
    [2]={"Enamel",false,.53,.39},
    [6]={"Cab",true,.65,.31},
    [7]={"Brass",true,.39,.62},
    [8]={"Cloth",true,.91,.16},
    [9]={"Metal",false,.44,.49},
    [10]={"Rubber",false,.82,.22},
}
local function finish(ctx,c,i,kind)
    if Panel.emits(kind) then return luminous(ctx,c,i,kind) end
    if refs[kind] then return assert(asset(refs[kind]),"wagon material "..kind) end
    local desc=assert(surfaces[kind])
    local base=assert(asset("/Game/Env/OutofDate/OldGasStation/Story/MI_GasStation_01_SheetDoc_01.MI_GasStation_01_SheetDoc_01"),"lit paint parent")
    local t=texture(ctx,desc[2])
    local m=c:CreateDynamicMaterialInstance(i,base,FName("B01_"..desc[1]))
    assert(valid(m),"lit paint instance")
    m:SetTextureParameterValue(FName("Diffuse 1"),t)
    m:SetScalarParameterValue(FName("MRO 1 Roughenss"),desc[3])
    m:SetScalarParameterValue(FName("MRO 1 Spec"),desc[4])
    local read,check=pcall(function()return m:K2_GetTextureParameterValue(FName("Diffuse 1"))end)
    if read then assert(valid(check) and check:GetAddress()==t:GetAddress(),"B01 atlas binding") end
    C.log("PT|B01 %s 2048 applied, readback=%s",desc[1],tostring(read))
    return m
end
local function material(ctx,c,i,kind)
    if kind==0 then return ctx.paint end
    local m=ctx.finishes[kind]
    if m==nil then
        local ok,result=pcall(finish,ctx,c,i,kind)
        m=ok and result or false
        ctx.finishes[kind]=m
        if kind==1 then ctx.atlas=m end
        if not ok then C.log("PT|B01 surface %d fallback %s",kind,tostring(result)) end
    end
    return m or ctx.paint
end
local slots={Engine_V8=5,Hood=6,Wing_L=7,Wing_R=8,Mudguard_L=9,Mudguard_R=10,Roller_door=11,
    Door_L=12,Door_R=13,TankCover_L_F=14,TankCover_L_R=14,BatteryCover_R=15,
    Bumper_F=16,Bumper_R=17,Light_L=18,Light_R=19,Wheel_FL=20,Wheel_FR=21,Wheel_ML=22,Wheel_MR=23,Wheel_RL=22,Wheel_RR=23}
local function style(item)
    if not item then return "Steel" end
    if item:find("Junk") then return "Scrap" end
    if item:find("Resist_Physical") then return "Armor" end
    if item:find("Resist_Electric") then return "Electric" end
    if item:find("Resist_Radiation") then return "Lead" end
    if item:find("Resist_Acid") then return "Acid" end
    if item:find("Titanium") then return "Olympium" end
    return "Steel"
end
local function part(ctx,name,wanted)
    local idx=I[wanted:gsub("_Flat$","")];local c=ctx.cache[wanted]
    if not c then
        c=component(ctx,"ProceduralMeshComponent.ProceduralMeshComponent",vec(idx[3],idx[4],idx[5]))
        ctx.cache[wanted]=c
        c:SetCastShadow(not name:find("needle"))
        ctx.queue[#ctx.queue+1]={c=c,p=idx[1],left=idx[2],i=0,k=name,w=wanted}
    elseif ctx.done[wanted] then c:SetVisibility(true,false) end
    ctx.active[name]=wanted;ctx.mesh[name]=c
end
function X.fit(ctx,g)
    if not g then return end
    for name,i in pairs(slots) do
        local spec=g[i]
        local w=I[name] and name or name.."__"..style(spec)
        if spec=="-" then w=nil
        elseif i>=20 and i<=23 and spec and (tonumber(spec:match(":h([^:]+)")) or 1)<=0 then
            w=name.."_Flat"
        end
        local old=ctx.active[name]
        if old~=w then
            if old then ctx.cache[old]:SetVisibility(false,false) end
            ctx.mesh[name]=nil;ctx.active[name]=nil;ctx.pose[name]=nil
            if w then part(ctx,name,w) end
        end
    end
end
-- B01_road glass is at local X=23.45, tile 40 on the enamel atlas.
-- Leave the aged glass and the scanner geometry in place under each lit face.
local function headlampFaces(ctx,q)
    local c=q.c
    local left=q.k=="Light_L"
    local side,id=left and -1 or 1,left and "1" or "2"
    ctx.lenses=ctx.lenses or {}
    local normal,tint={},{}
    for i=1,4 do normal[i]=vec(1,0,0);tint[i]=col(1,1,1) end
    local function uv(u,v) return {X=u/2048,Y=v/2048} end
    local tex={uv(7,1529),uv(249,1529),uv(249,1287),uv(7,1287)}
    for j,key in ipairs({"lamp","high"}) do
        local slot=q.i+j-1
        local y=side*(j==1 and 9 or -14)
        local pts={vec(23.7,y+8.5,-6.5),vec(23.7,y-8.5,-6.5),
            vec(23.7,y-8.5,13.5),vec(23.7,y+8.5,13.5)}
        c:CreateMeshSection_LinearColor(slot,pts,{0,1,2,0,2,3},normal,tex,{},{},{},tint,{},false)
        c:SetMeshSectionVisible(slot,false)
        local m=luminous(ctx,c,slot,-j)
        m:SetVectorParameterValue(FName("TintColorAndOpacity"),j==1 and col(12,9.5,6.7) or col(18,15.5,12))
        c:SetMaterial(slot,m)
        ctx.lenses[key..id]={c=c,slot=slot,on=false}
    end
end
local function section(ctx,q)
    local typ,n,m,p=string.unpack("<BI2I2",binary,q.p)
    assert((typ<=11 or Panel.emits(typ) or Panel.base(typ)) and n<=3450 and m<=3450 and m%3==0)
    local points,normal,tex,tint,idx={},{},{},{},{}
    for k=1,n do
        local x,y,z,nx,ny,nz,u,v,r,g,b
        x,y,z,nx,ny,nz,u,v,r,g,b,p=string.unpack("<fffi1i1i1I2I2BBB",binary,p)
        if q.w:sub(-5)=="_Flat" and z< -21 and (x*x+z*z)>35*35 then
            local d=math.min(1,(-z-21)/26)
            y=y*(1+.19*d);z=math.max(-58,z-14*d)
        end
        points[k]=vec(x,y,z);normal[k]=vec(nx/127,ny/127,nz/127)
        tex[k]={X=u/65535,Y=v/65535};tint[k]=col((r/255)^2.2,(g/255)^2.2,(b/255)^2.2)
    end
    for k=1,m do idx[k],p=string.unpack("<I2",binary,p) end
    local c=q.c
    if not Panel.skip(ctx,typ) then
        Pick.section(ctx,q,slots[q.k],points,idx)
        c:CreateMeshSection_LinearColor(q.i,points,idx,normal,tex,{},{},{},tint,{},false)
        c:SetMaterial(q.i,material(ctx,c,q.i,Panel.base(typ) or typ))
        Panel.bind(ctx,c,q.i,typ)
    end
    q.p=p;q.i=q.i+1;q.left=q.left-1
    if q.left==0 then
        if q.k=="Light_L" or q.k=="Light_R" then
            local ok,err=pcall(headlampFaces,ctx,q)
            if not ok then C.log("PT|B01 glass %s %s",q.k,tostring(err)) end
        end
        ctx.done[q.w]=true
        if ctx.active[q.k]==q.w then c:SetVisibility(true,false) end
        ctx.next=ctx.next+1
    end
end
function X.pump(ctx)
    local start=os.clock()
    for i=1,3 do
        local q=ctx.queue[ctx.next]
        if not q then ctx.complete=true;return end
        section(ctx,q)
        if os.clock()-start>.003 then break end
    end
end
function X.start(ctx,g)
    data()
    Panel.begin(ctx)
    ctx.finishes={};ctx.textures={};ctx.parts={};ctx.queue={};ctx.mesh={};ctx.active={};ctx.cache={};ctx.pose={};ctx.done={};ctx.next=1
    ctx.paint=assert(asset("/Game/Env/SharedMI/MI_VertexColor.MI_VertexColor"),"B01 paint")
    for _,k in ipairs({"Frame","Cab_shell","Cockpit","Cluster","Steering_wheel","ARC_Housing","LIM_Panel"}) do part(ctx,k,k) end
    X.fit(ctx,g or {})
    for k in pairs(I) do
        if not slots[k] and not k:find("__") and not ctx.mesh[k] then part(ctx,k,k) end
    end
end
function X.pose(ctx,name,y,p,r,delta)
    local c=ctx.mesh[name]
    if not c then return end
    local a=ctx.pose[name]
    local z=delta or 0
    if a and math.abs(a[1]-y)+math.abs(a[2]-p)+math.abs(a[3]-r)+math.abs(a[4]-z)<.035 then return end
    local v=I[(ctx.active[name]:gsub("_Flat$",""))]
    c:K2_SetRelativeLocationAndRotation(vec(v[3],v[4],v[5]+z),rot(y,p,r),false,{},true)
    ctx.pose[name]={y,p,r,z}
end
function X.light(ctx,name,pos,orientation,range,rgb,level,cone)
    ctx.lights=ctx.lights or {}
    local l=ctx.lights[name]
    if not l and level>0 then
        local c=component(ctx,cone and "Engine.SpotLightComponent" or "Engine.PointLightComponent",pos,orientation)
        c:SetCastShadows(false);c:SetAttenuationRadius(range);c:SetLightColor(rgb,true)
        if cone then
            -- UE4 non-inverse falloff, like the adjustable light in hands.lua.
            -- Bound the throw by the configured radius and limit glare in fog.
            c.bUseInverseSquaredFalloff=false
            c.LightFalloffExponent=2
            c:SetOuterConeAngle(cone);c:SetInnerConeAngle(cone*.43)
            pcall(function() c:SetVolumetricScatteringIntensity(.06) end)
        end
        l={c=c};ctx.lights[name]=l
    end
    if l and l.level~=level then l.c:SetIntensity(level);l.c:SetVisibility(level>0,false);l.level=level end
    -- Faces can finish streaming several frames after a networked switch-on.
    local lens=ctx.lenses and ctx.lenses[name]
    if lens and lens.on~=(level>0) then
        local ok,err=pcall(function()lens.c:SetMeshSectionVisible(lens.slot,level>0)end)
        if ok then lens.on=level>0
        else ctx.lenses[name]=nil;C.log("PT|B01 lens %s %s",name,tostring(err)) end
    end
end
function X.destroy(ctx)
    for _,c in ipairs(ctx.parts or {}) do pcall(function() if valid(c) then c:DestroyComponent() end end) end
end
return X
