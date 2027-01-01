-- The ray picks a component. The marker belongs to its geometric centre,
-- independent of the hit triangle, the reticle, and the hinge pivot.
local U=require("UEHelpers")
local P={}
local min,max,abs=math.min,math.max,math.abs
function P.center(component)
    local origin,extent={},{}
    U.GetKismetSystemLibrary():GetComponentBounds(component,origin,extent,{})
    if origin.X and origin.Y and origin.Z and extent.X and extent.Y and extent.Z
        and extent.X+extent.Y+extent.Z>.01 then
        return {X=origin.X,Y=origin.Y,Z=origin.Z}
    end
end
function P.project(pc,world)
    if not world then return end
    local v={}
    if not pc:ProjectWorldLocationToScreen(world,v,false) then return end
    local layout=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local size,scale=layout:GetViewportSize(pc),layout:GetViewportScale(pc)
    if not (scale>0 and size.X>0 and size.Y>0 and v.X>=0 and v.Y>=0 and v.X<size.X and v.Y<size.Y) then return end
    return v.X/scale,v.Y/scale,size.X/scale,size.Y/scale
end
local function key(part)
    if part and not part.empty and part.slot then
        return table.concat({part.slot,part.hatch or "",part.axle or 0,part.meter and 1 or 0},":")
    end
end
local function offset(slot,y,above)
    slot:SetAlignment({X=.5,Y=above and 1 or 0})
    slot:SetPosition({X=0,Y=y})
end
-- The widget owns three reusable, hit-test-invisible borders, never a reference
-- to the truck or a component. Store only scalar screen geometry between ticks.
function P.build(root,make,cream)
    local p={}
    local function piece()
        local o=make("Border")
        o:SetBrushColor(cream);o:SetVisibility(1)
        return {widget=o,slot=root:AddChildToCanvas(o)}
    end
    p.h=piece();p.v=piece();p.dot=piece()
    return p
end
local function place(q,x,y,w,h)
    if q.x~=x or q.y~=y then
        q.slot:SetPosition({X=x,Y=y});q.x,q.y=x,y
    end
    if q.w~=w or q.h~=h then
        q.slot:SetSize({X=w,Y=h});q.w,q.h=w,h
    end
    if not q.visible then q.widget:SetVisibility(3);q.visible=true end
end
local function conceal(q)
    if q.visible then q.widget:SetVisibility(1);q.visible=false end
end
function P.hide(p)
    conceal(p.dot);conceal(p.h);conceal(p.v)
    if p.anchor and p.above then offset(p.anchor,p.gap,false) end
    p.above=false
end
function P.bind(p,part,anchor,gap,tail)
    local k=key(part)
    if p.key~=k or p.anchor~=anchor or p.tail~=tail then
        P.hide(p)
        p.key,p.anchor,p.gap,p.tail=k,anchor,gap,tail
    end
end
function P.draw(p,x,y,w,h)
    if not x or not p.key then P.hide(p);return false end
    local cx,cy=w*.5,h*.5
    -- Flip the card only if its top would swallow the dot. Hysteresis keeps
    -- it on one side while looking along the boundary of a large panel.
    local above=y>=cy+p.gap-(p.above and 38 or 12)
    if above~=p.above then
        offset(p.anchor,above and -p.gap+p.tail or p.gap,above)
        p.above=above
    end
    local edge=cy+(above and -p.gap or p.gap)
    place(p.dot,x-7,y-7,14,14)
    if abs(cx-x)>1 then place(p.h,min(cx,x)-1,y-1,abs(cx-x)+2,2) else conceal(p.h) end
    place(p.v,cx-1,min(y,edge),2,max(1,abs(edge-y)))
    return true
end
function P.follow(p,part,c,pc)
    if not c or not p.key or p.key~=key(part) then P.hide(p);return false end
    return P.draw(p,P.project(pc,P.center(c)))
end
return P
