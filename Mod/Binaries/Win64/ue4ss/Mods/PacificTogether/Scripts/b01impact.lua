-- B-01 impact model. Vehicle space +X forward, +Y passenger side.
-- One budget per collision. A torn-off part cannot absorb another impact.
local G=require("baygear")
local M=require("b01parts")
local E=G.emitters
local Bank=require("b01bank")
local K={}
local abs,max,min=math.abs,math.max,math.min
local function plate(s,i)
    local spec=s.gear[i] or "-"
    local h=M.read(s,i) or 0
    if h<=0 then return 0 end
    local strength=spec:find("Absorb") and .86 or spec:find("Resist_Physical") and .78
        or spec:find("Titanium") and .72 or spec:find("Junk") and .36 or .56
    return strength*min(1,h/40)
end
local function harm(s,i,loss)
    if i>=40 then
        local old=M.fixed(s,i)
        if old<=0 then return end
        s.fixed=s.fixed or {}
        s.fixed[i]=max(0,math.floor((old-loss)*100+.5)*.01)
    else
        local spec=s.gear[i]
        if M.raw(spec)<=0 then return end
        s.gear[i]=M.set(spec,M.raw(spec)-loss)
    end
    s.damaged=true
end
-- The lighter, exposed leaf can be nicked at manoeuvring speed. Do not
-- change the chassis threshold or convert a hinge movement into a road hit.
function K.threshold(hit)return hit.kind=="door" and 100 or 320 end
function K.apply(s,hit,speed)
    if not s.gear or not hit then return end
    local x,y,z=hit.x,hit.y,hit.z
    local r=y>0 and 1 or 0
    local front=x>=0
    local middle=abs(y)<45
    local lateral=hit.kind=="side"
    local force=max(0,speed-K.threshold(hit))*.008
    if force<=0 then return end
    local function take(i,share)
        harm(s,i,force*share)
    end
    local function protect(i,share)
        local f=plate(s,i)
        take(i,share*(1.22-.48*f))
        return 1-f
    end
    local function runningGear(f)
        take((front and 20 or 22)+r,1.08*f)
        if s.m3==14 then
            local pad=(front and 1 or 3)+r
            if E.ensure(s)[pad]>0 then
                E.hit(s,pad,force*.59*f);s.damaged=true
            end
        else take(30,.52*f) end
        take(32,.34*f);take(33,.21*f)
    end
    if hit.kind=="door" then
        if M.raw(s.gear[hit.mounted])<=0 then return end
        protect(hit.mounted,1.95)
    elseif hit.mounted then
        take(hit.mounted,1.25)
    elseif z>=266 then
        take(40,1.45)
    elseif lateral then
        if x>277 then
            local f=protect(7+r,1.12)
            if z<=60 then runningGear(z<10 and 1 or f) end
            if x>369 then take(18+r,1.25) end
            if z>25 then take(r==0 and 35 or 29,.42*f);take(5,.37*f) end
        elseif x>=117 then
            protect(12+r,1.95)
        elseif x>=-115 and z<54 then
            local f=protect(14+r,1.58)
            -- Battery 1 is at the rear of the rack. A side hit reaches one cell only.
            local cell=max(0,min(3,math.floor((x+50)/36)))
            take(r==0 and 41 or 42+cell,1.53*f)
        elseif z>95 and x> -370 then
            take(40,1.14)
        elseif x< -377 then
            if z<56 then protect(17,1.42) else protect(11,1.63) end
        elseif x< -115 then
            local f=protect(9+r,1.10)
            if z<62 then runningGear(z<10 and 1 or f) end
        else
            protect(14+r,1.38)
        end
    elseif not front then
        if z<63 then
            local f=protect(17,1.65)
            if not middle then take(9+r,.88*f);runningGear(.45*f)
            else take(11,.86*f) end
        elseif z>=200 then take(40,.78)
        else
            local f=protect(11,1.58)
            if not middle then take(9+r,.83*f) end
        end
    else
        local f=1
        if z<63 then f=protect(16,1.75) end
        if z>=220 then
            take(40,.78)
        elseif z>=145 then
            if middle then take(6,1.05) else protect(12+r,1.27) end
        elseif middle then
            if z>=108 then f=f*protect(6,1.58) else take(6,.50*f) end
            take(26,1.35*f);take(27,1.02*f)
            local core=f*(1-.38*plate(s,26))
            take(5,1.06*core);take(24,.73*core);take(25,.46*core)
            take(28,.32*core);take(29,.22*core)
        else
            local exposed=f*protect(7+r,1.35*f)
            if z<108 then take(18+r,1.83*f) end
            if z<60 then runningGear(.9*exposed) end
            if z>=95 then take(6,.85*exposed) end
            take(r==0 and 26 or 27,1.12*exposed)
            take(5,.5*exposed)
            if r==0 then
                take(24,.7*exposed);take(34,.52*exposed);take(35,.42*exposed);take(36,.62*exposed)
                take(37,.36*exposed);take(38,.32*exposed);take(39,.41*exposed)
            else
                take(25,.52*exposed);take(28,.54*exposed);take(29,.58*exposed)
            end
        end
    end
    if s.damaged then
        Bank.sync(s)
        G.tune(s)
        return true
    end
end
-- Sweep the leading silhouette. Resolve a broad, flat obstacle to the centre
-- rather than arbitrarily returning whichever corner happened to be traced first.
local nose={{434,5,119},{409,71,95},{411,123,64},{279,177,106},{72,251,120},{-75,303,79}}
local tail={{-434,5,120},{-431,88,119},{-420,202,120},{-270,302,86}}
local flank={{326,125,1},{327,125,72},{201,119,99},{75,138,4},{35,138,4},{1,138,4},{-37,138,4},{-186,126,0},{-309,126,0},{-204,136,135},{-386,132,90}}
local spans={0,-1,1}
function K.sweep(a,target,travel,trace,point,ctx)
    local sign=travel>=0 and 1 or -1
    local cos,sin=math.cos(math.rad(a.yaw)),math.sin(math.rad(a.yaw))
    local best,fraction=nil,2
    local function sample(x,y,z,kind,dx,dy,out,mounted)
        local from,to=point(a,x-dx,y-dy,z),point(target,x,y,z)
        local hit=trace(from,to)
        if not hit then return end
        local vx,vy=to.X-from.X,to.Y-from.Y
        local len=vx*vx+vy*vy
        local at=len>0 and ((hit.X-from.X)*vx+(hit.Y-from.Y)*vy)/len or 0
        -- Correct for the inset used to start a trace just inside a panel.
        local inset=math.sqrt(dx*dx+dy*dy)
        local dist=math.sqrt(len)
        at=max(0,(at*dist-inset)/max(.001,dist-inset))
        if at<fraction-.002 then
            best={x=x,y=y,z=z,kind=kind,out=out,mounted=mounted}
            fraction=at
        end
    end
    if abs(travel)>.001 then
        for _,q in ipairs(sign==1 and nose or tail) do
            for _,side in ipairs(spans) do
                sample(q[1],side*q[3],q[2],"end",sign*12,0)
                if fraction==0 then return best end
            end
        end
    end
    local sideDelta=-(target.x-a.x)*sin+(target.y-a.y)*cos
    local turn=math.rad(target.yaw-a.yaw)
    if abs(sideDelta)+abs(math.sin(turn))*410>.04 then
        for _,q in ipairs(flank) do
            local dy=sideDelta+q[1]*math.sin(turn)
            local side=dy>=0 and 1 or -1
            local out=abs(dy)-q[2]*(1-math.cos(turn))
            if out>.04 then sample(q[1],side*q[2],q[3],"side",0,side*3,out) end
        end
    end
    if a.b01 and a.b01.travel and (abs(travel)+abs(sideDelta)+abs(turn)*410>.05) then
        local swing=require("b01swing")
        local v=a.b01.travel
        local doors=ctx and ((v.left or 0)>.005 or (v.right or 0)>.005)
        if doors then
            local hit=swing.roadDoors(ctx,a,target)
            if hit and hit.at<fraction-.002 then best,fraction=hit,hit.at end
        end
        swing.edges(a,function(x,y,z,slot)
            local side=sideDelta+x*math.sin(turn)
            local forward=travel-y*math.sin(turn)
            local len=math.sqrt(forward*forward+side*side)
            if len>.05 then sample(x,y,z,"moving",2*forward/len,2*side/len,0,slot) end
        end,doors)
    end
    return best
end
return K
