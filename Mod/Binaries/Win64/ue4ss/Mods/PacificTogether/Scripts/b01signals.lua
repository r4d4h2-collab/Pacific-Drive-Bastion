-- B-01 instruments for the existing PT headset overlay. Values are Slate units.
local M={}
local cream={R=.883,G=.915,B=.646,A=1}
local shade={R=.009,G=.013,B=.01,A=.8}
local rule={R=.883,G=.915,B=.646,A=.84}
local function v(x,y)return {X=x,Y=y} end
function M.bearing(a,p,yaw)
    local x,y,z=a.x-p.X,a.y-p.Y,a.z-p.Z
    local meters=math.floor(math.sqrt(x*x+y*y+z*z)*.01+.5)
    -- T_Arrow points right. The stock widget uses the reverse vector (car to camera)
    -- plus 90 degrees. Camera to target requires -90: ahead=up, right=right.
    return (math.deg(math.atan(y,x))-yaw-90)%360,meters
end
function M.build(tree,canvas,pc,text,valid)
    local n,id={},0
    local function name()
        id=id+1;return "B01Signals"..id
    end
    local function make(class)
        local o=StaticConstructObject(StaticFindObject("/Script/UMG."..class),tree,FName(name()))
        assert(valid(o));return o
    end
    local function place(parent,o,x,y,w,h,center)
        local slot=parent:AddChildToCanvas(o)
        if center then slot:SetAnchors({Minimum=v(.5,.5),Maximum=v(.5,.5)}) end
        slot:SetPosition(v(x,y));slot:SetSize(v(w,h))
        return o,slot
    end
    local function rect(parent,x,y,w,h,col)
        local o=make("Border")
        o:SetBrushColor(col or cream)
        return place(parent,o,x,y,w,h)
    end
    local function label(parent,x,y,w,h,sz,str)
        local o=text(tree,name(),sz,"label","body",nil,0)
        o:SetText(FText(str));return place(parent,o,x,y,w,h)
    end
    local function sprite(parent,path,x,y,w,h)
        local p="/Game/UI/"..path.."."..path:match("([^/]+)$")
        local tx=StaticFindObject(p)
        if not valid(tx) then pcall(LoadAsset,p);tx=StaticFindObject(p) end
        if not valid(tx) then return end
        local o=make("Image")
        o:SetBrushFromTexture(tx,false);o:SetColorAndOpacity(cream)
        return place(parent,o,x,y,w,h or w)
    end
    -- Leave the native wagon warning in place, including the damage alert.
    local row,slot=place(canvas,make("CanvasPanel"),18,155,324,34)
    n.rowSlot=slot
    row:SetVisibility(1);n.row=row
    local _,dividerSlot=rect(row,0,31,324,3,cream)
    n.dividerSlot=dividerSlot
    -- Three axles, slotted cab and the LIM housing, drawn at HUD scale.
    local function block(x,y,w,h)rect(row,25+x,2+y,w,h)end
    block(0,12,64,7);block(2,9,13,3);block(13,3,3,9)
    block(13,1,14,2);block(24,3,3,9);block(14,10,12,2)
    block(29,2,34,11);block(35,0,19,2)
    for _,x in ipairs({10,43,55}) do
        local cut=rect(row,25+x-4.5,17,9,9,shade);cut:SetRenderTransformAngle(45)
        local wheel=rect(row,25+x-3.5,18,7,7,cream);wheel:SetRenderTransformAngle(45)
    end
    label(row,99,5,65,24,14,"Б-01")
    local function arrow(parent)
        local tx=sprite(parent,"Images/T_Arrow",174,8,16)
        if tx then return tx end
        local head=place(parent,make("CanvasPanel"),174,8,16,16)
        for i=0,5 do rect(head,3+i*2,2+i,2,12-i*2) end
        return head
    end
    n.arrow=arrow(row)
    n.distance=label(row,202,4,120,26,15,"")
    -- Only used when there is no working CarWarning widget (HUD rebuilding or hidden).
    local wagon,ws=place(canvas,make("CanvasPanel"),18,121,324,34)
    n.wagon,n.wagonSlot=wagon,ws
    wagon:SetVisibility(1)
    rect(wagon,0,31,324,3,rule)
    if not sprite(wagon,"Images/HUD/Wagon_Icon",25,2,64,26) then
        rect(wagon,26,12,62,8);rect(wagon,32,5,39,7)
        for _,x in ipairs({35,74}) do rect(wagon,x,17,8,8,cream):SetRenderTransformAngle(45) end
    end
    label(wagon,99,5,70,24,13,"АВТО")
    n.carArrow=arrow(wagon)
    n.carDistance=label(wagon,202,4,120,26,15,"")
    -- Stock HoldActionBar's TimerBar slot is 24 x 180 at (50,-60) from centre.
    -- Use a private instance: never change the wagon's timer or claim its input.
    local dial=place(canvas,make("CanvasPanel"),50,-60,24,180,true)
    dial:SetVisibility(1);n.dial=dial
    local ok,timer=pcall(function()
        local cls=StaticFindObject("/Game/UI/UXFeedback/UMG_Feedback_HoldActionTimerBar.UMG_Feedback_HoldActionTimerBar_C")
        if not valid(cls) then return end
        local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        local o=lib:Create(pc,cls,pc)
        if not valid(o) then return end
        -- The last cell inherited from ThrowTimer is a throw glyph.
        -- Reserve that space for the actual ignition icon.
        local root=o.WidgetTree.RootWidget
        if not valid(root) or root:GetChildrenCount()~=5 then return end
        local glyph=root:GetChildAt(4)
        if not valid(glyph) then return end
        glyph:SetVisibility(2)
        o:SetVisibility(1);return place(dial,o,0,0,24,180)
    end)
    if ok then n.timer=timer end
    n.off=sprite(dial,"Icons/HUD/HUD-Ignition_Off",0,156,24)
    n.on=sprite(dial,"Icons/HUD/HUD-Ignition_On",0,156,24)
    if not n.off then n.off=label(dial,5,156,19,24,14,"○") end
    if not n.on then n.on=label(dial,5,156,19,24,14,"●") end
    n.bar=place(dial,make("CanvasPanel"),0,0,24,154)
    label(n.bar,0,0,24,14,8,"MAX")
    rect(n.bar,0,15,24,2);rect(n.bar,0,150,24,2)
    n.segments={}
    for i=1,10 do
        local y=138-(i-1)*13
        rect(n.bar,2,y,20,10,shade)
        n.segments[i]=rect(n.bar,2,y,20,10)
    end
    n.bar:SetVisibility(1)
    return n
end
function M.ignition(n,data)
    if not data then
        if n.visible then n.dial:SetVisibility(1);n.visible=nil;n.step=nil end
        return
    end
    if not n.visible then n.dial:SetVisibility(3);n.visible=true end
    if n.lit~=data.on then
        n.lit=data.on;n.on:SetVisibility(data.on and 3 or 1);n.off:SetVisibility(data.on and 1 or 3)
    end
    local step=math.floor(math.min(1,math.max(0,data.value))*10)
    if n.step==step and n.steady==data.steady then return end
    n.step,n.steady=step,data.steady
    if n.timer then
        if data.steady then n.timer:SetVisibility(1)
        else
            n.timer:SetVisibility(3)
            if not pcall(function()n.timer:SetPercent(step/10)end) then
                n.timer:SetVisibility(1);n.timer=nil
            end
        end
    end
    if not n.timer then
        n.bar:SetVisibility(data.steady and 1 or 3)
        for i,box in ipairs(n.segments) do box:SetVisibility(i<=step and 3 or 1) end
    end
end
local function perspective(pc,valid)
    local cam=pc.PlayerCameraManager
    if valid(cam) then return cam:GetCameraLocation(),cam:GetCameraRotation().Yaw end
    return pc.Pawn:K2_GetActorLocation(),pc:GetControlRotation().Yaw
end

-- Read the bottom edge in viewport units, so a safe zone or DPI change moves both rows.
function M.bounds(widget,pc)
    local lib=StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
    local g=widget:GetCachedGeometry()
    local size=lib:GetLocalSize(g)
    if not size or size.X<90 or size.Y<10 then return end
    local pixels,origin,other,edge={},{},{},{}
    lib:LocalToViewport(pc,g,v(0,0),pixels,origin)
    lib:LocalToViewport(pc,g,v(0,size.Y),other,edge)
    if origin.X>=0 and origin.X<300 and origin.Y>45 and origin.Y<400 and edge.Y>origin.Y and edge.Y<480 then
        return math.floor(origin.X+.5),math.floor(origin.Y+.5),math.ceil(edge.Y)
    end
end

local function original(n,pc,valid,t)
    if t<(n.nextStock or 0) then return n.stock end
    n.nextStock=t+.5
    n.stock=false
    for _,w in ipairs(FindAllOf("UMG_PlayerStatus_CarWarning_C") or {}) do
        if valid(w) and valid(w:GetParent()) then
            local player=w:GetOwningPlayer()
            if valid(player) and player:GetAddress()==pc:GetAddress() then
                -- Same refresh as IsKindaFarFromCar. No global tuning or native widget edits.
                if t>=(n.nextPulse or 0) or not w.Unfurled then
                    w:NudgeActive()
                    n.nextPulse=t+1.5
                end
                local vis=w:GetVisibility()
                n.stock=w.Unfurled==true and vis~=1 and vis~=2
                if n.stock then
                    local ok,x,y,bottom=pcall(M.bounds,w,pc)
                    if ok and x then
                        n.rowSlot:SetPosition(v(x,bottom+1))
                        n.wagonSlot:SetPosition(v(x,y))
                        n.measured=true
                    end
                    return true
                end
            end
        end
    end
    return false
end

local function wagon(n,pc,valid,eye,yaw,driver)
    local car=require("car")
    local common=require("common")
    local host=common.netMode()~="client"
    local mgr=car.carManager()
    if not driver and valid(mgr) then
        local state=host and car.hs(mgr) or mgr.PlayerCarState
        if type(state)=="number" and state~=0 then return false end
    end
    local ok,shown=pcall(original,n,pc,valid,os.clock())
    if ok and shown then return false end
    local actor=car.theCar(host)
    if not valid(actor) then return false end
    local q=actor:K2_GetActorLocation()
    local angle,meters=M.bearing({x=q.X,y=q.Y,z=q.Z},eye,yaw)
    if n.carMeters~=meters then n.carDistance:SetText(FText(tostring(meters).." м"));n.carMeters=meters end
    if n.carAngle~=angle then n.carArrow:SetRenderTransformAngle(angle);n.carAngle=angle end
    return true
end

function M.update(n,a,pc,valid)
    local active=a and valid(pc) and not pc.bShowMouseCursor and valid(pc.Pawn)
    local show=active and not a.driver
    local fallback=false
    if active then
        local eye,yaw=perspective(pc,valid)
        if show then
            local angle,meters=M.bearing(a,eye,yaw)
            if n.meters~=meters then n.distance:SetText(FText(tostring(meters).." м"));n.meters=meters end
            if n.angle~=angle then n.arrow:SetRenderTransformAngle(angle);n.angle=angle end
        end
        local ok,result=pcall(wagon,n,pc,valid,eye,yaw,a.driver)
        fallback=ok and result
    else
        n.nextStock=nil;n.nextPulse=nil;n.stock=false
    end
    -- Only the bottom rule needs the stock HUD inset. Both measured rows
    -- and the backup wagon already share the same left edge.
    local inset=not fallback and not n.measured
    if n.dividerInset~=inset then
        n.dividerSlot:SetPosition(inset and v(22,30) or v(0,31))
        n.dividerInset=inset
    end
    local vis=show and 3 or 1
    if n.vis~=vis then n.row:SetVisibility(vis);n.vis=vis end
    local carVis=fallback and 3 or 1
    if n.carVis~=carVis then n.wagon:SetVisibility(carVis);n.carVis=carVis end
    M.ignition(n,a and a.driver and a.ignition or nil)
end
return M
