-- Rigid moving hulls in B-01 chassis coordinates (cm). Shapes follow the hinge,
-- never a mesh's world bounds. The actor is moved by bay2, not by rigid-body simulation.
local M={}
local rad,deg,cos,sin,abs,min,max=math.rad,math.deg,math.cos,math.sin,math.abs,math.min,math.max
local function V(x,y,z)return {X=x,Y=y,Z=z} end
local function R(h,p,r)return {Yaw=h,Pitch=p,Roll=r} end
local function curve(t)return t*t*(3-2*t) end
M.curve=curve
-- Boxes: relative centre, half extents. A single pivot also drives the mirror and latch.
local groups={
 {id="left",name="Door_L",axis=1,angle=61,x=261,y=-114,z=49,slot=12},
 {id="right",name="Door_R",axis=1,angle=-61,x=261,y=114,z=49,slot=13},
 {id="hood",name="Hood",axis=2,angle=70,x=283,y=0,z=132,slot=6,
   boxes={{36,0,-1,35.8,71,5},{104.5,0,-1,33.5,71,5},{133,0,-10,5,71,6.8}}},
 {id="fuelF",name="TankCover_L_F",axis=3,angle=111,x=52.525,y=-134.8,z=27,slot=14,
   boxes={{0,0,-29.4,35,3.8,29.4}}},
 {id="fuelR",name="TankCover_L_R",axis=3,angle=111,x=-20.475,y=-134.8,z=27,slot=14,
   boxes={{0,0,-29.4,35,3.8,29.4}}},
 {id="battery",name="BatteryCover_R",axis=3,angle=-110,x=22,y=138.6,z=34,slot=15,
   boxes={{0,0,-33.4,76.8,3.8,33.4}}},
 {id="ring",name="LIM_Ring",axis=2,angle=-90,x=-90,y=0,z=304,
   boxes={{-84,0,0,0,0,0}}},
 {id="shutter",name="Roller_door",axis=4,angle=0,x=-424,y=0,z=195,slot=11,
   boxes={{0,0,-66.5,6.4,104,61.5}}}
}
local ids={}
for i,q in ipairs(groups) do q.i=i;ids[q.id]=q end
for i=1,2 do
    local h=i==1 and 1 or -1
    groups[i].boxes={{-32,4*h,86,31,5.6,84},{-92,4*h,86,31.8,5.6,84},{2,-40*h,122,6,6,17}}
end
-- Stepped annulus with an open centre, two side conduits and a hinge beam.
local ring={{-1,0,0,9,81,10}}
for _,sign in ipairs({-1,1}) do
    ring[#ring+1]={-84+sign*80,0,0,19.5,36,11.8}
    ring[#ring+1]={-84,sign*80,0,36,19.5,11.8}
    for _,side in ipairs({-1,1}) do
        ring[#ring+1]={-84+side*56,sign*56,0,21,21,11.8}
    end
    ring[#ring+1]={-80,sign*126,0,32,6,5}
end
ids.ring.boxes=ring
-- Body extensions, with their actual attachment slots. No collider on a removed panel.
local extra={
 {350,0,124,59,53,4,5},{421,0,87,9,62,38},
 {423,0,31,11,127,37,16},{-423,0,18,11,127,26,17},
 {-180,0,282,153,110,10},
 {0,-114,2,91,16,35},{1,116,2,94,17,35}
}
for i,side in ipairs({-1,1}) do
    local function add(x,y,z,a,b,c,k)extra[#extra+1]={x,y*side,z,a,b,c,k}end
    add(406,94,72,19,29,25,17+i)
    add(326,118,66,87,16,11,6+i)
    add(-248,123,65,136,13,12,8+i)
    add(-180,129,150,141,10,60)
    add(174,118,14,55,16,8)
    add(41,115,308,15,15,33)
    add(-319,115,296,15,15,12)
end
M.list=groups;M.ids=ids
local function create(ctx,X,p,e)
    local c=X.component(ctx,"Engine.BoxComponent",p)
    c:SetBoxExtent(e,false);c:SetCollisionObjectType(1)
    c:SetCollisionResponseToAllChannels(0)
    -- Same channels as chassis. No occlusion of visibility traces / scan / suspension.
    for _,ch in ipairs({2,5,6}) do c:SetCollisionResponseToChannel(ch,2) end
    return c
end
function M.attach(ctx,X)
    local h={parts={},fixed={},stop={},frame={},enabled={},seen={}}
    ctx.swing=h
    for _,q in ipairs(groups) do
        local group={};h.parts[q.id]=group
        for i,b in ipairs(q.boxes) do
            group[i]=create(ctx,X,V(q.x+b[1],q.y+b[2],q.z+b[3]),V(b[4],b[5],b[6]))
        end
    end
    for i,b in ipairs(extra) do
        h.fixed[i]=create(ctx,X,V(b[1],b[2],b[3]),V(b[4],b[5],b[6]))
    end
    h.ready=true
end
local function loc(q,b,t)
    local x,y,z=b[1],b[2],b[3]
    local a=q.angle*curve(t)
    local c,s=cos(rad(a)),sin(rad(a))
    if q.axis==1 then x,y=c*x-s*y,s*x+c*y
    elseif q.axis==2 then x,z=c*x-s*z,s*x+c*z
    elseif q.axis==3 then y,z=c*y+s*z,c*z-s*y
    else z=z*(1-.86*curve(t)) end
    return V(x+q.x,y+q.y,z+q.z),a
end
local function angles(q,v)
    return R(q.axis==1 and v or 0,q.axis==2 and v or 0,q.axis==3 and v or 0)
end
local function put(ctx,q,t,on)
    local h=ctx.swing
    if not h or not h.ready then return end
    local k=q.id
    local changed=h.enabled[k]~=on
    if not changed and h.frame[k]==t then return end
    for i,b in ipairs(q.boxes) do
        local c=h.parts[k][i]
        if on then
            local p,a=loc(q,b,t)
            if q.axis==4 then c:SetBoxExtent(V(b[4],b[5],b[6]*(1-.86*curve(t))),false) end
            c:K2_SetRelativeLocationAndRotation(p,angles(q,a),false,{},true)
        end
        if changed then c:SetCollisionEnabled(on and 3 or 0) end
    end
    h.frame[k]=t;h.enabled[k]=on
end
-- Z-up UE rotation basis, including roll on sloping terrain.
local function basis(r)
    local h,p,w=rad(r.Yaw or 0),rad(r.Pitch or 0),rad(r.Roll or 0)
    local a,b,c,d,e,f=cos(h),sin(h),cos(p),sin(p),cos(w),sin(w)
    return function(x,y,z)
        local k=e*y+f*z
        local u=e*z-f*y
        local l=c*x-d*u
        return V(a*l-b*k,b*l+a*k,d*x+c*u)
    end
end
local function worldRot(A,r)
    local B=basis(r)
    local function axis(x,y,z)local v=B(x,y,z);return A(v.X,v.Y,v.Z) end
    local f,l,u=axis(1,0,0),axis(0,1,0),axis(0,0,1)
    local cp=math.sqrt(f.X*f.X+f.Y*f.Y)
    if cp<.000001 then return R(deg(math.atan(-l.X,l.Y)),f.Z>0 and 90 or -90,0) end
    return R(deg(math.atan(f.Y,f.X)),deg(math.atan(f.Z,cp)),deg(math.atan(-l.Z,u.Z)))
end
local function query(ctx)
    local h=ctx.swing
    if h.query then return h.query end
    local U=require("UEHelpers")
    local lib=U.GetKismetSystemLibrary()
    local o=ctx.actor:K2_GetActorLocation()
    local rot=ctx.actor:K2_GetActorRotation()
    local A=basis(rot)
    local function project(p)
        local a=A(p.X,p.Y,p.Z)
        return V(o.X+a.X,o.Y+a.Y,o.Z+a.Z)
    end
    local ignore={ctx.actor}
    local w=U.GetWorldContextObject()
    h.query=function(a,b,e,r)
        local hit={}
        local found=lib:BoxTraceSingle(w,project(a),project(b),e,worldRot(A,r),0,false,ignore,0,hit,true,{},{},0)
        if found and ctx.probe and (h.probed or 0)<6 then
            h.probed=(h.probed or 0)+1
            local pt=hit.ImpactPoint or {}
            local ok,desc=pcall(function()
                local c=hit.Component:get()
                return c and c:IsValid() and c:GetFullName() or "none"
            end)
            require("common").log("PT|B01 CHECK impact source %s",tostring(desc))
            require("common").log("PT|B01 CHECK impact x=%s y=%s z=%s start=%.1f %.1f %.1f",tostring(pt.X),tostring(pt.Y),tostring(pt.Z),a.X,a.Y,a.Z)
        end
        return found
    end
    return h.query
end
-- Trace the swept leaf in short arcs. At each chord the OBB is inflated by
-- corner travel about its centre plus the sagitta of the centre path.
local function touches(ctx,q,a,b)
    local trace=ctx.sweepTest or query(ctx)
    local alpha,beta=curve(a),curve(b)
    local turn=abs(rad(q.angle)*(beta-alpha))*.5
    local pad=sin(turn)
    local r=angles(q,(alpha+beta)*q.angle*.5)
    for _,box in ipairs(q.boxes) do
        local x,y,z=box[4],box[5],box[6]
        local from,to=loc(q,box,a),loc(q,box,b)
        if q.axis==4 then
            -- Only the leading bar can hit on closing. Retraction frees space.
            if b>=a then return false end
            from.Z=q.z-128*(1-.86*alpha)+2
            to.Z=q.z-128*(1-.86*beta)+2
            z=2
        else
            local arc=(abs(box[1])+abs(box[2])+abs(box[3]))*(1-cos(turn))
            if q.axis==1 then x,y=x+y*pad+arc,y+x*pad+arc
            elseif q.axis==2 then x,z=x+z*pad+arc,z+x*pad+arc
            else y,z=y+z*pad+arc,z+y*pad+arc end
        end
        if trace(from,to,V(x,y,z),r) then return true end
    end
    return false
end
local function sweep(ctx,q,a,b)
    local count=max(1,math.ceil(abs(b-a)*abs(q.angle)*1.5/11))
    local safe=a
    for i=1,count do
        local goal=a+(b-a)*i/count
        if touches(ctx,q,safe,goal) then
            -- Resolve only the colliding interval. A false positive from an inflated
            -- coarse chord is discarded once both halves have been tested.
            local function narrow(lo,hi,n)
                if not touches(ctx,q,lo,hi) then return hi,false end
                if n==0 then return lo,true end
                local mid=(lo+hi)*.5
                local v,hit=narrow(lo,mid,n-1)
                if hit then return v,true end
                return narrow(mid,hi,n-1)
            end
            local v,hit=narrow(safe,goal,5)
            if hit then return v,true end
        end
        safe=goal
    end
    return b,false
end
local function impact(ctx,q)
    if ctx.muteDoors then return end
    local U=require("UEHelpers")
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if ak and ak:IsValid() then
        local pos=ctx.mesh[q.name]:K2_GetComponentLocation()
        ak:PostEventAtLocationByName("sfx_item_impact_carPart_door",pos,R(0,0,0),U.GetWorldContextObject())
    end
end
function M.begin(ctx,s,d,t)
    local h=ctx.swing
    if not h or not h.ready then return end
    h.query=nil;h.clock=t;h.gear=s.gear
    d.travel=d.travel or {};d.jam=d.jam or {}
    for i,b in ipairs(extra) do
        local on=not b[7] or not s.gear or s.gear[b[7]]~="-"
        if h.enabled[i]~=on then h.fixed[i]:SetCollisionEnabled(on and 3 or 0);h.enabled[i]=on end
    end
end
function M.step(ctx,d,id,a,b,dt)
    local h,q=ctx.swing,ids[id]
    if not h or not h.ready then return b end
    local exists=ctx.mesh[q.name]~=nil and not (q.slot and h.gear and h.gear[q.slot]=="-")
    local st=h.stop[id]
    local jam=false
    if not exists then
        b=0;h.stop[id]=nil
    elseif d.received then
        local goal=d.received[q.i]
        b=a+max(-dt*5,min(dt*5,goal-a))
        jam=d.remoteStop[q.i]
        if jam and not h.seen[id] then pcall(impact,ctx,q) end
        h.seen[id]=jam
    elseif a~=b then
        local sign=b>a and 1 or -1
        if st and sign~=st.sign then st=nil;h.stop[id]=nil end
        if st and h.clock<st.retry then
            b=a;jam=true
        else
            local contact=false
            local wanted=b
            if st then wanted=sign>0 and max(b,st.edge) or min(b,st.edge) end
            local ok,v,collided=pcall(sweep,ctx,q,a,wanted)
            if not ok then
                if not h.warned then h.warned=true;require("common").log("PT|B01 swing trace %s",tostring(v)) end
                v=a;collided=true
            end
            if collided then
                contact=true
                if not st then
                    -- Small elastic kick back into the already checked part of the arc.
                    local recoil=min(.026,abs(v-a)+min(.014,sign>0 and a or 1-a))
                    b=max(0,min(1,v-sign*recoil))
                    h.stop[id]={sign=sign,retry=h.clock+.26,edge=max(0,min(1,v+sign*.012))}
                    pcall(impact,ctx,q)
                else
                    b=a;st.retry=h.clock+.26
                end
            else h.stop[id]=nil end
            jam=contact
        end
    else h.stop[id]=nil end
    put(ctx,q,b,exists)
    d.travel=d.travel or {};d.jam=d.jam or {}
    if d.travel[id]~=b or d.jam[id]~=jam then h.changed=true end
    d.travel[id]=b;d.jam[id]=jam
    return b,jam
end
function M.open(d,k)
    if not d or not d[k] then return false end
    local v=d.travel and d.travel[k] or d.received and d.received[ids[k].i]
    return v==nil or v>=.88
end
-- Moving the truck is a separate sweep from swinging a hinge. Only this one
-- contributes impact energy. Use the actual angle from the last drawn frame.
local function roadQuery(ctx)
    if ctx.roadTest then return ctx.roadTest end
    local U=require("UEHelpers")
    local lib,w=U.GetKismetSystemLibrary(),U.GetWorldContextObject()
    local ignore={ctx.actor}
    return function(a,b,extent,rot)
        local hit={}
        if lib:BoxTraceSingle(w,a,b,extent,rot,0,false,ignore,0,hit,true,{},{},0) then
            return hit.Time,hit.Normal
        end
    end
end
function M.roadDoors(ctx,s,dest)
    local travel=s.b01.travel
    local dx,dy,dz=dest.x-s.x,dest.y-s.y,dest.z-s.z
    local turn=(dest.yaw-s.yaw+180)%360-180
    local segments=max(1,math.ceil(abs(turn)/2))
    local function frame(t)return basis(R(s.yaw+turn*t,s.pitch,s.roll)) end
    local function at(F,t,p)
        local v=F(p.X,p.Y,p.Z)
        return V(s.x+dx*t+v.X,s.y+dy*t+v.Y,s.z+dz*t+v.Z)
    end
    local cast,best
    for i=1,2 do
        local q=groups[i]
        local v=travel[q.id] or 0
        if v>.005 and s.gear and s.gear[q.slot] and s.gear[q.slot]~="-" then
            cast=cast or roadQuery(ctx)
            local prev=frame(0)
            for j=1,segments do
                local start,finish=(j-1)/segments,j/segments
                if best and best.at<=start then break end
                local nextFrame=frame(finish)
                local rot=worldRot(frame((start+finish)*.5),angles(q,q.angle*curve(v)))
                -- Cover the corners as the chassis yaws, using the same two
                -- panels and mirror as the physical door, including on slopes.
                local pad=sin(rad(abs(turn)/segments*.5))
                local slope=min(1,abs(sin(rad(s.pitch or 0)))+abs(sin(rad(s.roll or 0))))
                for _,box in ipairs(q.boxes) do
                    local c=loc(q,box,v)
                    local a,b=at(prev,start,c),at(nextFrame,finish,c)
                    local x,y,z=b.X-a.X,b.Y-a.Y,b.Z-a.Z
                    local path=math.sqrt(x*x+y*y+z*z)
                    if path>.001 then
                        local margin=pad*(box[4]+box[5]+slope*box[6])+180*pad*pad
                        local e=V(box[4]+margin,box[5]+margin,box[6]+slope*margin)
                        local f,n=cast(a,b,e,rot)
                        if f and f>=0 and f<=1 then
                            -- A resting contact must not trap a reversing truck.
                            local closing=n and -(x*n.X+y*n.Y+z*n.Z) or path
                            local t=start+f/segments
                            if closing>.001 and (not best or t<best.at) then
                                best={kind="door",mounted=q.slot,x=c.X,y=c.Y,z=c.Z,
                                    at=t,path=segments*min(path,closing),span=segments*path}
                            end
                        end
                    end
                end
                prev=nextFrame
            end
        end
    end
    return best
end
function M.roadSound(ctx,slot)
    if ctx then pcall(impact,ctx,groups[slot==12 and 1 or 2]) end
end
-- Outboard edges for the existing driving solver. Static, closed shapes are
-- already covered by the chassis; emit only the exposed moving silhouette.
local edges={
    left={{-120,0,9},{-120,0,83},{-120,0,166}},
    right={{-120,0,9},{-120,0,83},{-120,0,166}},
    hood={{136,-68,2},{136,0,2},{136,68,2}},
    fuelF={{-34,0,-58},{34,0,-58}},fuelR={{-34,0,-58},{34,0,-58}},
    battery={{-74,0,-65},{0,0,-65},{74,0,-65}},
    ring={{-182,0,10},{-151,-68,10},{-151,68,10},{-84,98,10},{-84,-98,10}}
}
function M.edges(s,emit,doorsTraced)
    local v=s.b01 and s.b01.travel
    if not v then return end
    for i=doorsTraced and 3 or 1,7 do
        local q=groups[i]
        if (v[q.id] or 0)>.05 and (not q.slot or s.gear and s.gear[q.slot]~="-") then
            for _,p in ipairs(edges[q.id]) do
                local at=loc(q,p,v[q.id])
                emit(at.X,at.Y,at.Z,q.slot or 40)
            end
        end
    end
end
-- Ordered, negotiated extension of the existing world- and sequence-checked snapshot.
function M.wire(d)
    local row={}
    for i,q in ipairs(groups) do
        local v=d.travel and d.travel[q.id] or (q.id=="ring" and d.power or d[q.id] and 1 or 0)
        row[i]=math.floor(v*1000+.5)+(d.jam and d.jam[q.id] and 1001 or 0)
    end
    return ","..table.concat(row,",")
end
function M.receive(a)
    local d=a.b01
    d.received={};d.remoteStop={}
    for i,q in ipairs(groups) do
        local v=a["swing"..i]
        if not v or v%1~=0 or v<0 or v>2001 then return false end
        d.received[i]=(v%1001)/1000;d.remoteStop[i]=v>=1001
    end
    return true
end
return M
