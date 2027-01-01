-- Portable driving and placement helpers. Distances are in Unreal centimetres.
local U,A=require("UEHelpers"),require("baystate")
local I={use="E",keys={},throttle={"W"},brake={"S"},left={"A"},right={"D"},hand={"SpaceBar"}}
local abs,rad,cos,sin=math.abs,math.rad,math.cos,math.sin
local function live(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function V(x,y,z)return {X=x,Y=y,Z=z}end
local function down(pc,k)return pc:IsInputKeyDown({KeyName=FName(k)})==true end
local function any(pc,keys)
    for _,k in ipairs(keys) do if down(pc,k) then return true end end
    return false
end
local actions={ToggleRadio="radio",ToggleWipers="wipers",ToggleHeadlights="lights",HonkHorn="horn",
    Radio_ChannelUp="next",Radio_ChannelDown="prev",Radio_VolumeUp="volup",Radio_VolumeDown="voldown"}
local presets={Z="lights",C="wipers",U="radio",X="horn",V="volup",MouseScrollUp="volup",MouseScrollDown="voldown"}
local function desktop(k)return k and k~="" and k~="None" and not k:find("Gamepad") and not k:find("Mouse[XY]$") end
function I.bind()
    local b,axes={},{}
    local settings=StaticFindObject("/Script/Engine.Default__InputSettings")
    settings.ActionMappings:ForEach(function(_,ref)
        local m=ref:get();local k=m.Key.KeyName:ToString()
        local name=m.ActionName:ToString();local action=actions[name]
        if not desktop(k) or m.bCtrl or m.bAlt or m.bShift or m.bCmd then return end
        if name=="Interact" then I.use=k end
        if action then
            local q=b[k] or {};b[k]=q
            if name:find("^Radio_") then q.radio=action else q.normal=action end
        elseif name=="Handbrake" or name=="HandBrake" or name=="CarHandbrake" then I.hand={k} end
    end)
    settings.AxisMappings:ForEach(function(_,ref)
        local m=ref:get();local k=m.Key.KeyName:ToString();local name=m.AxisName:ToString()
        if not desktop(k) then return end
        local a=name=="CarThrottle" and "throttle" or name=="CarBrake" and "brake" or
            ((name=="Left/Right" or name=="CarSteer") and (m.Scale<0 and "left" or "right"))
        if a then axes[a]=axes[a] or {};table.insert(axes[a],k) end
    end)
    for n,key in pairs(axes) do I[n]=key end
    I.keys=b
end
function I.refresh()
    pcall(I.bind)
    if not next(I.keys) then for key,name in pairs(presets) do I.keys[key]={normal=name} end end
    -- Physical radio duplicates X and C. Give the radio priority only when the driver looks at it.
    if I.keys.X and I.keys.X.normal=="horn" then I.keys.X.radio=I.keys.X.radio or "next" end
    if I.keys.C and I.keys.C.normal=="wipers" then I.keys.C.radio=I.keys.C.radio or "voldown" end
    for k,n in pairs({I="key",P="drive",J="lights",K="wipers"}) do
        if not I.keys[k] then I.keys[k]={normal=n} end
    end
    I.keys[I.use]=nil
end
I.refresh()
function I.controls(pc)
    if pc.bShowMouseCursor then return {gas=0,turn=0,brake=true} end
    return {gas=(any(pc,I.throttle) and 1 or 0)-(any(pc,I.brake) and 1 or 0),
        turn=(any(pc,I.right) and 1 or 0)-(any(pc,I.left) and 1 or 0),brake=any(pc,I.hand)}
end
function I.packed(pc)
    local k=I.controls(pc);return string.format("%d%d%d",1+k.gas,1+k.turn,k.brake and 1 or 0)
end
function I.pick(edge,target)
    local atRadio=target=="radio" or target=="next" or target=="prev" or target=="volup" or target=="voldown"
    local result
    for key,q in pairs(I.keys) do
        if edge(key) and not result then result=(atRadio and q.radio) or q.normal or q.radio end
    end
    return result
end
function I.usable(pc)
    return live(pc) and live(pc.Pawn) and not pc.bShowMouseCursor and not live(pc.Pawn:GetAttachParentActor())
end
function I.atDoor(pc,a)
    local p=pc.Pawn:K2_GetActorLocation()
    local f=rad(a.yaw);local dx,dy=p.X-a.x,p.Y-a.y
    local x,y=dx*cos(f)+dy*sin(f),-dx*sin(f)+dy*cos(f)
    if x<70 or x>350 or abs(y)<92 or abs(y)>339 or abs(p.Z-a.z-39)>151 then return end
    local side=y<0 and -1 or 1
    local door=side<0 and "left" or "right"
    local d=a.b01 or {}
    local cam=pc.PlayerCameraManager
    if not live(cam) then return end
    local o,r=cam:GetCameraLocation(),cam:GetCameraRotation()
    local h,v=rad(r.Yaw),rad(r.Pitch)
    local ux,uy,uz=cos(h)*cos(v),sin(h)*cos(v),sin(v)
    -- Accept the opening as well as the handle on a swung-out door.
    local function hits(tx,ty)
        local q=A.point(a,tx,ty,109)
        local bx,by,bz=q.X-o.X,q.Y-o.Y,q.Z-o.Z
        local along=ux*bx+uy*by+uz*bz
        local err=bx*bx+by*by+bz*bz-along*along
        return along>0 and along<245 and err<75^2
    end
    if hits(204,side*116) or (d[door] and hits(233,side*166)) then return door end
end
-- A press is resolved exactly once, either on release or at the hold threshold.
function I.press(g,t,key,target,tap,hold)
    if not key then
        local same=g.pending and g.pending==target and not g.consumed
        local elapsed=t-(g.start or t)
        g.pending=nil;g.consumed=false;g.down=false
        if same then return elapsed>=.35 and hold or tap end
        return
    end
    if g.down==false then g.pending=target;g.start=t;g.consumed=false end
    g.down=true
    if target~=g.pending then g.pending=nil end
    if g.pending and not g.consumed and t-g.start>=.35 then g.consumed=true;return hold end
end
function I.approach(g,pc,a,t,occupied,send,lid)
    if not I.usable(pc) then g.pending=nil;g.down=true;return end
    local target=not occupied and (lid or I.atDoor(pc,a))
    local held=down(pc,I.use)
    local cmd=I.press(g,t,held,target,lid or (target=="left" and "enter" or "doorR"),lid or (target=="left" and "doorL" or "doorR"))
    if cmd then send(cmd) end
    if lid or not target then return end
    local open=(a.b01 or {})[target]
    local effect=open and "закрыть дверь" or "открыть дверь"
    return "["..I.use.."] "..(target=="left" and ("Сесть в «Бастион»   •   Удерживать — "..effect) or effect)
end
local function levelOK(name)
    return name and name~="None" and name~="" and not name:find("Menu") and not name:find("Transition")
        and not name:find("Loading") and not name:find("Cinematic") and not name:find("Intro")
end
function I.scene()
    local w=U.GetWorld()
    if not live(w) then return end
    local u=U.GetGameplayStatics()
    if u:IsGamePaused(w) then return end
    local name=u:GetCurrentLevelName(w,true):ToString()
    if levelOK(name) then return name end
end
local function footprint(a,p)
    local f=rad(a.yaw);local x,y=p.X-a.x,p.Y-a.y
    return abs(x*cos(f)+y*sin(f))<486 and abs(-x*sin(f)+y*cos(f))<201 and abs(p.Z-a.z)<385
end
local function clear(a,pc,main,others,trace)
    if footprint(a,pc.Pawn:K2_GetActorLocation()) then return false end
    for _,p in ipairs(others) do if live(p.Pawn) and footprint(a,p.Pawn:K2_GetActorLocation()) then return false end end
    if live(main) then
        local p,r=main:K2_GetActorLocation(),rad(main:K2_GetActorRotation().Yaw)
        for _,x in ipairs({-265,0,290}) do for _,y in ipairs({-95,0,95}) do
            if footprint(a,V(p.X+x*cos(r)-y*sin(r),p.Y+x*sin(r)+y*cos(r),p.Z)) then return false end
        end end
    end
    local start=A.point(a,0,0,161)
    local ok,hit=pcall(function()
        return U.GetKismetSystemLibrary():BoxTraceSingle(U.GetWorldContextObject(),start,V(start.X,start.Y,start.Z+1),
            V(444,147,186),{Pitch=0,Yaw=a.yaw,Roll=0},0,false,{pc.Pawn},0,{},true,{},{},0)
    end)
    if ok and hit then return false end
    for _,x in ipairs({-415,-200,0,205,408}) do
        for _,y in ipairs({-124,0,124}) do
            if trace(A.point(a,x,y,-27),A.point(a,x,y,345),{pc.Pawn}) then return false end
        end
    end
    for _,y in ipairs({-127,0,127}) do
        for _,z in ipairs({-20,102,260}) do
            if trace(A.point(a,-435,y,z),A.point(a,435,y,z),{pc.Pawn}) then return false end
        end
    end
    local handle=A.point(a,198,-173,39)
    return not trace(handle,V(handle.X,handle.Y,handle.Z+115),{pc.Pawn})
end
function I.search(pc,main,others,trace)
    local p=pc.Pawn:K2_GetActorLocation()
    local facing=pc:GetControlRotation().Yaw
    -- Present the left door to the caller first. Also allow a lengthwise spawn on a narrow road.
    for _,range in ipairs({495,850,1220,1650}) do
        for _,delta in ipairs({0,45,-45,90,-90,135,-135,180}) do
            for _,side in ipairs({true,false}) do
                local angle=facing+delta;local yaw=angle-(side and 90 or 0)
                local d=side and range or range+330
                local x=p.X+d*cos(rad(angle))-(side and 202*cos(rad(yaw)) or 0)
                local y=p.Y+d*sin(rad(angle))-(side and 202*sin(rad(yaw)) or 0)
                local a={x=x,y=y,z=p.Z,yaw=yaw%360}
                local lo,hi,sum,n=1e9,-1e9,0,0
                for _,wheel in ipairs({{323,-108},{323,108},{-190,-108},{-190,108},{-314,-108},{-314,108}}) do
                    local q=A.point(a,wheel[1],wheel[2],0)
                    local hit=trace(V(q.X,q.Y,p.Z+47),V(q.X,q.Y,p.Z-258),{pc.Pawn})
                    if not hit or hit.Z>p.Z-28 then break end
                    lo=math.min(lo,hit.Z);hi=math.max(hi,hit.Z);sum=sum+hit.Z;n=n+1
                    if hi-lo>52 then break end
                end
                if n==6 and hi-lo<=52 then
                    a.z=sum/6+72
                    if clear(a,pc,main,others,trace) then return a end
                end
            end
        end
    end
end
return I
