-- BP_HighlightManager.SetHighlightEffect sets ERSM_1 (2), value 1.
-- Only change components owned by this truck. The stock post-process draws the outline.
local X=require("b01mesh")
local H={}
local names={"Engine_V8","Hood","Wing_L","Wing_R","Mudguard_L","Mudguard_R","Roller_door","Door_L","Door_R",
    "TankCover_L_F","BatteryCover_R","Bumper_F","Bumper_R","Light_L","Light_R","Wheel_FL","Wheel_FR","Wheel_ML","Wheel_MR"}
-- A gas cap shares one surface with the tank. Restrict its stencil to the filler.
-- The small engine fittings have independent aim points on the same engine model.
local function proxy(ctx,x,y,z,cap)
    local k=cap and "neck" or "fitting"
    local c=ctx[k]
    if c then
        if not cap then c:K2_SetRelativeLocationAndRotation(X.vec(x,y,z),X.rot(),false,{},true) end
        return c
    end
    c=X.component(ctx,"ProceduralMeshComponent.ProceduralMeshComponent",X.vec(x,y,z))
    c:SetCastShadow(false)
    if not pcall(function() c:SetRenderInMainPass(false) end) then
        c.bRenderInMainPass=false
        assert(c.bRenderInMainPass==false,"custom depth setup")
    end
    if not pcall(function() c:SetRenderInDepthPass(false) end) then
        pcall(function() c.bRenderInDepthPass=false end)
    end
    local v,i,n,uv,rgb={},{},{},{},{}
    local function point(a,b,d)
        v[#v+1]=X.vec(a,b,d)
        n[#v]=X.vec(0,-1,0);uv[#v]={X=0,Y=0};rgb[#v]=X.col(1,1,1)
    end
    local function tri(a,b,d)
        for _,id in ipairs({a,b,d,d,b,a}) do i[#i+1]=id end
    end
    if cap then
        assert(ctx.capPoints and #ctx.capPoints>0,"filler geometry")
        for j,p in ipairs(ctx.capPoints) do
            point(p[1],p[2],p[3])
            if j%3==0 then tri(j-3,j-2,j-1) end
        end
    else
        local count=8
        for _,depth in ipairs({-1,1}) do
            for j=0,count-1 do
                local a=j*2*math.pi/count
                point(9*math.cos(a),9*math.sin(a),depth*6)
            end
        end
        for j=0,count-1 do
            local b=(j+1)%count
            tri(j,b,j+count);tri(j+count,b+count,b)
            if j>0 and b~=0 then tri(0,j,b);tri(count,j+count,b+count) end
        end
    end
    c:CreateMeshSection_LinearColor(0,v,i,n,uv,{},{},{},rgb,{},false)
    c:SetMaterial(0,ctx.paint);ctx[k]=c
    return c
end
local function choose(ctx,p)
    if not p or not p.slot or p.empty then return end
    local j=p.slot
    if j==41 then return proxy(ctx,47,-128.6,1,true) end
    if j>=42 and j<=45 then return ctx.mesh["Battery_R_0"..(j-41)] end
    if j==14 and p.hatch=="fuelR" then return ctx.mesh.TankCover_L_R end
    if p.axle==-314 and (j==22 or j==23) then return ctx.mesh[j==22 and "Wheel_RL" or "Wheel_RR"] end
    if j==26 then return ctx.mesh.Radiator end
    if p.pin then return proxy(ctx,p.pin[1],p.pin[2],p.pin[3],false) end
    return ctx.mesh[names[j-4]]
end
function H.clear(ctx)
    local old=ctx.outlined;ctx.outlined=nil;ctx.selection=nil
    if X.valid(old) then
        old:SetRenderCustomDepth(false)
        old:SetCustomDepthStencilValue(0)
        old:SetCustomDepthStencilWriteMask(0)
        if old==ctx.neck or old==ctx.fitting then old:SetVisibility(false,false) end
    end
end
function H.show(ctx,p)
    local key=p and p.slot and not p.empty and (p.hatch or p.slot)..":"..(p.axle or 0) or nil
    if not key then if ctx.outlined then H.clear(ctx) end;return end
    if key==ctx.selection then
        if p.pin and p.slot~=26 and ctx.outlined==ctx.fitting then return end
        if ctx.outlined==choose(ctx,p) then return end
    end
    H.clear(ctx)
    local c=choose(ctx,p)
    if not X.valid(c) then return end
    ctx.outlined=c;ctx.selection=key
    c:SetCustomDepthStencilWriteMask(2)
    c:SetCustomDepthStencilValue(1)
    c:SetRenderCustomDepth(true)
    if c==ctx.neck or c==ctx.fitting then c:SetVisibility(true,false) end
end
function H.tick(ctx,ov,t)
    if not ctx.complete or ctx.outlineError then return end
    local card=ov.bayCard
    local part=card and card.key==ov.bayHint and t-card.time<.22 and (card.part or card.outline) or nil
    local ok,err=pcall(H.show,ctx,part)
    if ov.trackTruck then pcall(ov.trackTruck,part,ok and ctx.outlined or nil) end
    if not ok then
        pcall(H.clear,ctx);ctx.outlineError=true
        require("common").log("PT|B01 outline %s",tostring(err))
    end
end
return H
