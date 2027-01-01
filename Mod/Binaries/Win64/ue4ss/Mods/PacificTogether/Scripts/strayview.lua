local U,C,G,Q=require("UEHelpers"),require("common"),require("straymesh"),require("straycore")
local Scan=require("strayscan")
local M={}
local function ok(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function V(x,y,z)return {X=x,Y=y,Z=z}end
local function where(p)return V(p.x,p.y,p.z)end
local function turn(y,p,r)return {Yaw=y,Pitch=p or 0,Roll=r or 0}end
local I={Rotation={X=0,Y=0,Z=0,W=1},Translation=V(0,0,0),Scale3D=V(1,1,1)}
local function asset(path)
    local obj=StaticFindObject(path)
    if not ok(obj) then pcall(LoadAsset,path);obj=StaticFindObject(path) end
    if ok(obj) then return obj end
end
local function sound(p,id)
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if ok(ak) then ak:PostEventAtLocationByName(id,where(p),turn(0),U.GetWorldContextObject()) end
end
local function material(c,idx,mat,base,glow)
    local rgb=G.palette[mat]
    local emit=rgb[4] and glow
    if not emit and not base then return end
    local m=c:CreateDynamicMaterialInstance(idx,emit or base,FName("Stray_"..mat))
    if ok(m) then
        m:SetVectorParameterValue(FName(emit and "Glow Color" or "Color"),{R=rgb[1],G=rgb[2],B=rgb[3],A=1})
        if emit then m:SetScalarParameterValue(FName("Glow Intensity"),rgb[4]) end
    end
end
local function delete(shell)
    if not shell then return end
    Scan.drop(shell)
    for _,l in ipairs(shell.puffs or {}) do
        local c=C.resolve(l)
        if ok(c) then pcall(function()c:Deactivate();c:DestroyComponent()end)end
    end
    local a=C.resolve(shell.actor)
    if ok(a) then pcall(function()a:K2_DestroyActor()end) end
end
local function mist(shell,p)
    local lib=StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary")
    local smoke=asset("/Game/VFX/Gameplay/Hazards/BouncePad/NS_GeyserMist.NS_GeyserMist")
    if not ok(lib) or not ok(smoke) then return end
    for _,a in ipairs({{0,0},{-620,270},{510,-405},{420,610},{-530,-650}}) do
        local q=Q.offset(p,a[1],a[2],15)
        local system=lib:SpawnSystemAtLocation(U.GetWorldContextObject(),smoke,where(q),turn(0),V(3,3,2),true,true,0,false)
        if ok(system) then shell.puffs[#shell.puffs+1]=C.lease(system) end
    end
end
local function build(k,p,flags,side,floor,id)
    local heights
    if k==0 or k==6 then
        heights={}
        for i=0,10 do
            local sample=floor(Q.offset(p,190*i,i*190*side*.36,0))
            heights[i+1]=sample and math.max(-340,math.min(340,sample.z-p.z)) or heights[i] or 0
        end
    end
    local groups=G.build(k,flags,side,heights)
    local a,lease=Scan.spawn(k,id,p,flags,side,heights)
    if not a then
        a=U.GetWorld():SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),where(p),turn(p.yaw))
    end
    assert(ok(a),"no local visual root")
    local shell={actor=lease or C.lease(a),rig={},puffs={},x=p.x,y=p.y,z=p.z,yaw=p.yaw}
    -- Keep rendering during a delayed mount. A fallback camera has no scan
    -- collision, so retry this encounter only, without replaying its effects.
    if k~=0 and not lease then shell.retryAt=os.clock()+1 end
    local success,err=pcall(function()
        local root=a:K2_GetRootComponent()
        root:SetMobility(2)
        local base=asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial")
        local glow=asset("/Game/Env/Town/Props/Exterior/Signs/MI_GasStation_Light_01.MI_GasStation_Light_01")
        local cls=StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
        assert(ok(cls),"no procedural component")
        for _,g in ipairs(groups) do
            local c=a:AddComponentByClass(cls,false,I,false)
            assert(ok(c),"no section")
            c:K2_AttachToComponent(root,FName("None"),2,2,2,false)
            c:SetCollisionEnabled(0);c:SetCastShadow(false)
            c:K2_SetRelativeLocationAndRotation(g.pivot,turn(0),false,{},true)
            local idx=0
            for mat,s in pairs(g.sections) do
                c:CreateMeshSection_LinearColor(idx,s.v,s.t,s.n,{},{},{},{},{},{},false)
                material(c,idx,mat,base,glow);idx=idx+1
            end
            if g.name=="spin" or g.name=="left" or g.name=="right" or g.name=="elbow" or g.name=="arm" then
                shell.rig[g.name]={c=C.lease(c),pivot=g.pivot}
            end
        end
        if k==7 then pcall(mist,shell,p) end
        if k==2 then
            local lc=StaticFindObject("/Script/Engine.SpotLightComponent")
            if ok(lc) then
                local spot=a:AddComponentByClass(lc,false,I,false)
                if ok(spot) then
                    spot:K2_AttachToComponent(root,FName("None"),2,2,2,false)
                    spot:K2_SetRelativeLocationAndRotation(V(48,28,134),turn(0,-9),false,{},true)
                    spot:SetIntensity(32000);spot:SetVisibility(false,false)
                    shell.light=C.lease(spot)
                end
            end
        end
    end)
    if not success then delete(shell);error(err) end
    return shell
end
local models={}
local function drop(name)
    local b=models[name];models[name]=nil
    if b then delete(b) end
end
function M.reset(travel)
    if not travel then drop("live");drop("road") end
    models={}
end
local function place(name,k,p,e,floor)
    local b=models[name]
    local key=table.concat({e.id,k,k==2 and e.flags&80 or 0,(k==0 or k==6) and e.road or 0},"/")
    if b and (key~=b.key or not C.resolve(b.actor)) then drop(name);b=nil end
    local retry=b and b.retryAt and os.clock()>=b.retryAt
    if not b or retry then
        local attempts=retry and (b.attempts or 0)+1 or 0
        if retry then drop(name) end
        b=build(k,p,e.flags,e.road,floor,e.id)
        b.key=key;b.kind=k;models[name]=b
        if retry then
            b.attempts=attempts
            if b.retryAt then
                if attempts>=3 then b.retryAt=nil
                else b.retryAt=os.clock()+2^attempts end
            end
        elseif k==8 or k==10 then pcall(sound,p,"sfx_car_antiGravityCore_engage")
        elseif k==6 or k==0 then pcall(sound,p,"sfx_gobblerScreen_link_gateway_appear") end
    end
    b.goal=p;b.flags=e.flags;b.phase=e.phase
end
function M.sync(e,floor)
    if not e then M.reset(false);return end
    if e.flags&128==0 and e.kind~=6 then place("live",e.kind,e.pos,e,floor) else drop("live") end
    if e.road~=0 then place("road",e.kind==6 and 6 or 0,e.anchor,e,floor) else drop("road") end
end
function M.animate(dt)
    local b=models.live
    if not b then return end
    local a=C.resolve(b.actor)
    if not ok(a) then return end
    local f=b.flags
    local w=1-math.exp(-dt*21)
    if Q.dist(b,b.goal)>700 or f&16~=0 then w=1 end
    if b.kind<=2 or b.kind==9 or b.kind==4 then
        for _,k in ipairs({"x","y","z"}) do b[k]=b[k]+w*(b.goal[k]-b[k]) end
        b.yaw=b.yaw+w*((b.goal.yaw-b.yaw+180)%360-180)
        a:K2_SetActorLocationAndRotation(where(b),turn(b.yaw),false,{},true)
    end
    b.clock=(b.clock or b.phase or 0)+dt
    local gait=f&8~=0 and 33*math.sin(b.clock*12) or 0
    for key,part in pairs(b.rig) do
        local c=C.resolve(part.c)
        if ok(c) then
            local pitch=key=="left" and gait or key=="right" and -gait or key=="elbow" and -gait*.44 or
                key=="arm" and ((f&34~=0 and 48 or 0)+gait*.4) or 0
            c:K2_SetRelativeLocationAndRotation(part.pivot,turn(key=="spin" and (b.clock*38)%360 or 0,pitch),false,{},true)
        end
    end
    local light=C.resolve(b.light)
    if ok(light) and b.shining~=(f&2~=0) then b.shining=f&2~=0;light:SetVisibility(b.shining,false)end
end
-- Only replace screen materials on the wagon. Release precisely the slots we own.
local changed,active,nextLook={},false,0
function M.jam(on,travel)
    if travel then changed,active,nextLook={},false,0;return end
    if not on then
        for _,item in ipairs(changed) do
            pcall(function()
                local c,m,noise=C.resolve(item.c),C.resolve(item.mat),C.resolve(item.noise)
                if c and m and noise and C.identity(c:GetMaterial(item.i))==item.noise.key then c:SetMaterial(item.i,m) end
            end)
        end
        changed,active,nextLook={},false,0
        return
    end
    if os.clock()<nextLook then return end
    nextLook=os.clock()+.75
    local noise=asset("/Game/VFX/Quests/Vault/GobblerScreen/M_gobblerScreenNoise.M_gobblerScreenNoise")
    if not ok(noise) then return end
    for _,o in ipairs(FindAllOf("BP_Carpart_Internal_GobblerScreen_C") or {}) do
        if ok(o) and o:GetWorld():GetFullName()==U.GetWorld():GetFullName() then
            if not active then pcall(sound,Q.point(o:K2_GetActorLocation().X,o:K2_GetActorLocation().Y,o:K2_GetActorLocation().Z),"sfx_gobblerScreen_warning_03");active=true end
            for _,cls in ipairs({"StaticMeshComponent","SkeletalMeshComponent"})do
                for _,ref in ipairs(o:K2_GetComponentsByClass(StaticFindObject("/Script/Engine."..cls))) do
                    local c=ref:get()
                    if ok(c) then
                        for i=0,c:GetNumMaterials()-1 do
                            local mat=c:GetMaterial(i)
                            if ok(mat) and C.identity(mat)~=C.identity(noise) and mat:GetFullName():lower():find("screen",1,true) and #changed<24 then
                                changed[#changed+1]={c=C.lease(c),mat=C.lease(mat),i=i,noise=C.lease(noise)}
                                c:SetMaterial(i,noise)
                            end
                        end
                    end
                end
            end
        end
    end
end
return M
