-- B-01 local pivots (cm), matched to all seven variants in b01index.
-- The two fuel leaves have separate hinges but one inventory/service slot.
local Swing=require("b01swing")
local L={list={
    {id="hood",bit=16384,slot=6,mesh="Hood",x=283,y=0,z=132,length=138,wide=73,angle=70,time=.54,label="Капот"},
    {id="fuelF",bit=32768,slot=14,mesh="TankCover_L_F",x=52.525,y=-134.8,z=27,length=59,wide=35.5,angle=111,time=.37,label="Бак • передняя створка"},
    {id="fuelR",bit=65536,slot=14,mesh="TankCover_L_R",x=-20.475,y=-134.8,z=27,length=59,wide=35.5,angle=111,time=.37,label="Бак • задняя створка"},
    {id="battery",bit=131072,slot=15,mesh="BatteryCover_R",x=22,y=138.6,z=34,length=67,wide=77,angle=-110,time=.42,label="Крышка АКБ"}
},byId={}}
for _,q in ipairs(L.list) do L.byId[q.id]=q end
function L.reset(s,slot)
    if not s.b01 then return end
    for _,q in ipairs(L.list) do
        if not slot or q.slot==slot then s.b01[q.id]=false end
    end
    s.b01.lidAt=nil
end
function L.engineAccess(s)
    return s.gear[6]=="-" or Swing.open(s.b01,"hood")
end
function L.command(s,cmd,p,t)
    local id,val=cmd:match("^lid:(%a+):([01])$")
    local q=L.byId[id]
    local d=s.b01
    if not q or not d or not s.gear or not s.gear[q.slot] or s.gear[q.slot]=="-" or
        math.abs(s.v or 0)>1 or (s.lim and s.lim.on) then return false end
    local yaw=math.rad(s.yaw)
    local x=q.x+(q.slot==6 and 69 or 0)
    local dx=p.X-s.x-x*math.cos(yaw)+q.y*math.sin(yaw)
    local dy=p.Y-s.y-x*math.sin(yaw)-q.y*math.cos(yaw)
    local dz=p.Z-s.z-q.z
    if dx*dx+dy*dy+dz*dz>272^2 then return false end
    local side=-(p.X-s.x)*math.sin(yaw)+(p.Y-s.y)*math.cos(yaw)
    if q.slot~=6 and side*q.y<=0 then return false end
    local open=val=="1"
    if (not not d[id])==open or (d.lidAt and t<(d.lidAt[id] or 0)) then return false end
    d.lidAt=d.lidAt or {};d.lidAt[id]=t+.22
    d[id]=open
    return true
end
local sin,cos,rad=math.sin,math.cos,math.rad
-- Ray against a thin box in the leaf's own frame. Handles both sides of
-- an open panel, grazing angles, and a camera right up against the hinge.
local function slab(lo,hi,x,v,mn,mx)
    if math.abs(v)<.00001 then
        if x<mn or x>mx then return 1,0 end
        return lo,hi
    end
    local u,w=(mn-x)/v,(mx-x)/v
    return math.max(lo,math.min(u,w)),math.min(hi,math.max(u,w))
end
local function ray(s,o,dx,dy,dz)
    local h,p,r=rad(s.yaw),rad(s.pitch or 0),rad(s.roll or 0)
    local ch,sh,cp,sp,cr,sr=cos(h),sin(h),cos(p),sin(p),cos(r),sin(r)
    local function localize(x,y,z)
        local f,b=ch*x+sh*y,-sh*x+ch*y
        local a=cp*z-sp*f
        return cp*f+sp*z,cr*b-sr*a,sr*b+cr*a
    end
    local x,y,z=localize(o.X-s.x,o.Y-s.y,o.Z-s.z)
    local u,v,w=localize(dx,dy,dz)
    return x,y,z,u,v,w
end
L.localRay=ray
-- Actual filler centre on Aux_tank_L and the four battery faces.
function L.port(s,o,dx,dy,dz)
    if not s.gear then return end
    local x,y,z,u,v,w=ray(s,o,dx,dy,dz)
    local d=s.b01 or {}
    if y< -125 and v>.05 then
        local t=(-128-y)/v
        if t>=0 and t<=238 and (x+t*u-47)^2+(z+t*w-1)^2<=18^2 then
            return 41,s.gear[14]=="-" or Swing.open(d,"fuelF"),t
        end
    elseif y>123 and v< -.05 then
        local a,b=2,238
        a,b=slab(a,b,y,v,88,133)
        a,b=slab(a,b,z,w,-29,27)
        local best,dist
        for j=0,3 do
            local q=-32+j*36
            local lo,hi=slab(a,b,x,u,q-16,q+16)
            if lo<=hi and (not dist or lo<dist) then best,dist=42+j,lo end
        end
        if best then return best,s.gear[15]=="-" or Swing.open(d,"battery"),dist end
    end
end
function L.hit(s,o,dx,dy,dz)
    local x,y,z,u,v,w=ray(s,o,dx,dy,dz)
    local best,dist
    for _,q in ipairs(L.list) do
        local hood=q.slot==6
        if hood and x>210 or not hood and y*q.y>0 then
            local open=s.gear[q.slot]~="-" and s.b01 and s.b01[q.id]
            local fraction=s.b01 and s.b01.travel and s.b01.travel[q.id]
            local angle=rad(fraction and q.angle*Swing.curve(fraction) or open and q.angle or 0)
            local ca,sa=cos(angle),sin(angle)
            local a,b,c=x-q.x,y-q.y,z-q.z
            local lo,hi=2,238
            if hood then
                lo,hi=slab(lo,hi,b,v,-q.wide-2,q.wide+2)
                lo,hi=slab(lo,hi,a*ca+c*sa,u*ca+w*sa,-4,q.length+4)
                lo,hi=slab(lo,hi,c*ca-a*sa,w*ca-u*sa,-17,6)
                if lo>hi and not open and x>410 then
                    -- Front latch is reachable from ground level.
                    lo,hi=slab(2,238,a,u,126,140)
                    lo,hi=slab(lo,hi,b,v,-54,54)
                    lo,hi=slab(lo,hi,c,w,-39,3)
                end
            else
                lo,hi=slab(lo,hi,a,u,-q.wide-1.5,q.wide+1.5)
                lo,hi=slab(lo,hi,-b*sa-c*ca,-v*sa-w*ca,-4,q.length+4)
                lo,hi=slab(lo,hi,b*ca-c*sa,v*ca-w*sa,-6,6)
            end
            if lo<=hi and (not dist or lo<dist) then best=q;dist=lo end
        end
    end
    if best then return best,dist end
end
function L.move(ctx,d,dt,X,sound)
    for _,q in ipairs(L.list) do
        local prev=ctx.angles[q.mesh] or 0
        local goal=d[q.id] and 1 or 0
        local step=math.max(0,dt)/q.time
        local v=ctx.mesh[q.mesh] and math.max(0,math.min(1,prev+(goal==1 and step or -step))) or 0
        v=Swing.step(ctx,d,q.id,prev,v,dt)
        ctx.angles[q.mesh]=v
        local angle=q.angle*v*v*(3-2*v)
        X.pose(ctx,q.mesh,0,q.slot==6 and angle or 0,q.slot~=6 and angle or 0)
        if ctx.complete and ctx.mesh[q.mesh] and not ctx.muteDoors then
            if prev<1 and v==1 then pcall(sound,ctx,"sfx_car_door_trunk_opened_fully")
            elseif prev==1 and v<1 then pcall(sound,ctx,"sfx_car_door_trunk_close_start") end
        end
    end
end
return L
